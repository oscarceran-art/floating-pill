import Foundation

struct RecordedUsage: Codable {
    let date: Date
    let source: ConnectionMode
    let counts: ReplyUsage
}

struct UsageWeek {
    struct Day: Identifiable {
        let id: Date
        var tokens = 0
        var cost: Decimal = 0
    }

    let days: [Day]
    let currency: String
    let isEstimate: Bool
    let costsAvailable: Bool
    let projectTokens: Bool
    let note: String?
    let changeFromLastWeek: Double?

    var tokens: Int { days.reduce(0) { $0 + $1.tokens } }
    var cost: Decimal { days.reduce(Decimal(0)) { $0 + $1.cost } }

    static func local(_ records: [RecordedUsage], source: ConnectionMode, now: Date = Date(),
                      note: String? = nil) -> UsageWeek {
        let calendar = calendar(utc: false)
        var days = dates(in: calendar, now: now)
        for event in records where event.source == source {
            guard let index = days.firstIndex(where: { $0.id == calendar.startOfDay(for: event.date) }) else { continue }
            days[index].tokens += event.counts.total
            days[index].cost += event.counts.lunaEstimate
        }
        let estimate = source == .subscription
        let today = calendar.startOfDay(for: now)
        let first = days[0].id
        let lastWeekStart = calendar.date(byAdding: .day, value: -7, to: first)!
        let lastWeekEnd = calendar.date(byAdding: .day, value: -7, to: today)!
        let then = records.filter { $0.source == source && $0.date >= lastWeekStart && $0.date < lastWeekEnd }
            .reduce(Decimal(0)) { $0 + $1.counts.lunaEstimate }
        let current = days.filter { $0.id < today }.reduce(Decimal(0)) { $0 + $1.cost }
        return UsageWeek(days: days, currency: "USD", isEstimate: estimate, costsAvailable: estimate,
                         projectTokens: false, note: note, changeFromLastWeek: estimate ? change(current, then) : nil)
    }

    static func project(history: [RecordedUsage], project: String) async throws -> UsageWeek {
        guard let admin = ConnectionKeychain.text("costsKey"), !project.isEmpty else { throw ConnectionError.billingSetup }
        let now = Date()
        let calendar = calendar(utc: true)
        let days = dates(in: calendar, now: now)
        let parameters = [
            URLQueryItem(name: "start_time", value: String(Int(days[0].id.timeIntervalSince1970))),
            URLQueryItem(name: "end_time", value: String(Int(now.timeIntervalSince1970) + 1)),
            URLQueryItem(name: "bucket_width", value: "1d"),
            URLQueryItem(name: "project_ids", value: project)
        ]

        let priorStart = calendar.date(byAdding: .day, value: -7, to: days[0].id)!
        let costParameters = [URLQueryItem(name: "start_time", value: String(Int(priorStart.timeIntervalSince1970)))]
            + parameters.dropFirst()
        async let costs = fetch("organization/costs", admin: admin, query: costParameters, type: Cost.self)
        async let usage = fetch("organization/usage/completions", admin: admin, query: parameters, type: TokenCount.self)
        let charged = try await costs
        let used = try? await usage
        var results = days
        let reportedCurrencies = Set(charged.flatMap(\.results).map { $0.amount.currency.uppercased() })
        guard reportedCurrencies.count <= 1 else {
            throw ConnectionError.failed("The billing report includes multiple currencies.")
        }
        for bucket in charged {
            if let index = results.firstIndex(where: { $0.id == calendar.startOfDay(for: bucket.date) }) {
                results[index].cost += bucket.results.reduce(Decimal(0)) { $0 + $1.amount.value }
            }
        }
        if let used {
            for bucket in used {
                if let index = results.firstIndex(where: { $0.id == calendar.startOfDay(for: bucket.date) }) {
                    results[index].tokens += bucket.results.reduce(0) { $0 + $1.inputTokens + $1.outputTokens }
                }
            }
        } else {
            for event in history where event.source == .apiKey {
                if let index = results.firstIndex(where: { $0.id == calendar.startOfDay(for: event.date) }) {
                    results[index].tokens += event.counts.total
                }
            }
        }
        let today = calendar.startOfDay(for: now)
        let priorEnd = calendar.date(byAdding: .day, value: -7, to: today)!
        let then = charged.filter { $0.date >= priorStart && $0.date < priorEnd }
            .flatMap(\.results).reduce(Decimal(0)) { $0 + $1.amount.value }
        let current = results.filter { $0.id < today }.reduce(Decimal(0)) { $0 + $1.cost }
        return UsageWeek(days: results, currency: reportedCurrencies.first ?? "USD", isEstimate: false,
                         costsAvailable: true, projectTokens: used != nil, note: nil,
                         changeFromLastWeek: change(current, then))
    }

    private static func change(_ current: Decimal, _ previous: Decimal) -> Double? {
        guard previous > 0 else { return nil }
        return NSDecimalNumber(decimal: (current - previous) / previous).doubleValue
    }

    private static func calendar(utc: Bool) -> Calendar {
        var value = Calendar(identifier: .iso8601)
        value.timeZone = utc ? TimeZone(secondsFromGMT: 0)! : .current
        return value
    }

    private static func dates(in calendar: Calendar, now: Date) -> [Day] {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        return (0..<7).map { Day(id: calendar.date(byAdding: .day, value: $0, to: start)!) }
    }

    private struct Cost: Decodable {
        struct Amount: Decodable { let value: Decimal; let currency: String }
        let amount: Amount
    }

    private struct TokenCount: Decodable {
        let inputTokens: Int
        let outputTokens: Int
    }

    private struct Bucket<Result: Decodable>: Decodable {
        let startTime: Double
        let results: [Result]
        var date: Date { Date(timeIntervalSince1970: startTime) }
    }

    private struct Page<Result: Decodable>: Decodable {
        let data: [Bucket<Result>]
        let nextPage: String?
        let hasMore: Bool
    }

    private static func fetch<Result: Decodable>(_ path: String, admin: String, query: [URLQueryItem],
                                                 type: Result.Type) async throws -> [Bucket<Result>] {
        var buckets: [Bucket<Result>] = []
        var cursor: String?
        var visited = Set<String>()
        repeat {
            try Task.checkCancellation()
            let pageQuery = cursor.map { [URLQueryItem(name: "page", value: $0)] } ?? []
            let request = OpenAIClient.request(path, bearer: admin, query: query + pageQuery)
            let (data, response) = try await OpenAIClient.session.data(for: request)
            try OpenAIClient.check(response, data: data)
            let page = try OpenAIClient.decoder.decode(Page<Result>.self, from: data)
            buckets += page.data
            cursor = page.hasMore ? page.nextPage : nil
            if page.hasMore, cursor.map({ !visited.insert($0).inserted }) ?? true {
                throw ConnectionError.invalidResponse
            }
        } while cursor != nil
        return buckets
    }
}
