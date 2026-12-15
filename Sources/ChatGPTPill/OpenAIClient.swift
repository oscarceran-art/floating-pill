import Foundation

enum ConnectionMode: String, Codable, CaseIterable {
    case subscription, apiKey

    var title: String {
        switch self {
        case .subscription: return "ChatGPT Subscription"
        case .apiKey: return "OpenAI API Key"
        }
    }
}

enum ConnectionError: LocalizedError {
    case signIn, apiKey, modelUnavailable, invalidResponse, noReply, interrupted, billingSetup
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .signIn: return "Connect your ChatGPT account in Settings."
        case .apiKey: return "Add your OpenAI API key in Settings."
        case .modelUnavailable: return "GPT-6 Luna is unavailable for this connection. Check your account access in Settings."
        case .invalidResponse: return "OpenAI returned an unexpected response."
        case .noReply: return "The request finished without a text reply."
        case .interrupted: return "The reply was interrupted. Your draft is ready to retry."
        case .billingSetup: return "Add an organization admin key and project ID for billed costs."
        case .failed(let message): return message
        }
    }
}

struct ReplyRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct Effort: Encodable {
        let effort: String
    }

    static let luna = "gpt-6-luna"
    let model = Self.luna
    let instructions: String
    let input: [Message]
    let reasoning: Effort
    let store = false
    let stream = true

    init(prompt: String, history: [ChatExchange], instructions: String, reasoning: Reasoning) {
        self.instructions = instructions
        self.reasoning = Effort(effort: reasoning.rawValue.lowercased())
        input = history.flatMap { [Message(role: "user", content: $0.prompt),
                                   Message(role: "assistant", content: $0.reply)] }
            + [Message(role: "user", content: prompt)]
    }
}

struct ReplyUsage: Codable {
    struct InputDetails: Codable {
        let cachedTokens: Int?
        let cacheWriteTokens: Int?
    }

    let inputTokens: Int
    let outputTokens: Int
    let inputTokensDetails: InputDetails?

    var total: Int { inputTokens + outputTokens }
    var lunaEstimate: Decimal {
        let cached = inputTokensDetails?.cachedTokens ?? 0
        let written = inputTokensDetails?.cacheWriteTokens ?? 0
        let ordinary = max(0, inputTokens - cached - written)
        let long = inputTokens > 272_000
        let inputCost = Decimal(ordinary) * Decimal(10) + Decimal(cached) + Decimal(written) * Decimal(125) / 10
        let outputCost = Decimal(outputTokens) * Decimal(50)
        return ((long ? inputCost * 2 : inputCost) + (long ? outputCost * 3 / 2 : outputCost)) / 100_000_000
    }
}

struct CompletedReply {
    let text: String
    let usage: ReplyUsage?
}

struct ResponseEvent: Decodable {
    struct Response: Decodable {
        struct Item: Decodable {
            struct Part: Decodable {
                let type: String
                let text: String?
                let refusal: String?
            }
            let type: String
            let content: [Part]?
        }
        let output: [Item]?
        let usage: ReplyUsage?
        let error: APIIssue?
    }

    let type: String
    let response: Response?
    let code: String?
    let message: String?

    func completedReply() throws -> CompletedReply? {
        switch type {
        case "response.completed":
            let parts = response?.output?.filter { $0.type == "message" }.flatMap { $0.content ?? [] } ?? []
            let text = parts.compactMap { part in
                part.type == "output_text" ? part.text : part.refusal
            }.joined(separator: "\n\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ConnectionError.noReply }
            return CompletedReply(text: text, usage: response?.usage)
        case "response.failed", "response.incomplete", "error":
            throw (response?.error ?? APIIssue(code: code, message: message)).displayError
        default:
            return nil
        }
    }
}

struct APIIssue: Decodable {
    let code: String?
    let message: String?

    var displayError: ConnectionError {
        switch code {
        case "subscription_sharing_usage_limit_exceeded":
            return .failed("Your ChatGPT app limit has been reached. Check ChatGPT Settings → Usage.")
        case "subscription_sharing_usage_unavailable":
            return .failed("ChatGPT plan usage is unavailable for this account. Check your connection in Settings.")
        case "model_not_found":
            return .modelUnavailable
        case "insufficient_quota":
            return .failed("This API project has no available quota. Check your OpenAI billing and limits.")
        default:
            return .failed(message.map { String($0.prefix(240)) } ?? "OpenAI couldn’t finish the reply. Try again.")
        }
    }
}

struct OpenAIClient {
    static let base = URL(string: "https://api.openai.com/v1")!
    static let session = URLSession(configuration: .ephemeral)
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    static func request(_ path: String, bearer: String,
                        query: [URLQueryItem] = []) -> URLRequest {
        var url = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        url.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: url.url!)
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func availableModels(bearer: String) async throws -> [String] {
        struct ModelList: Decodable {
            struct Model: Decodable {
                let slug: String
                let visibility: String?
            }
            let models: [Model]
        }
        let (data, response) = try await session.data(for: request("models", bearer: bearer))
        try check(response, data: data)
        return try decoder.decode(ModelList.self, from: data).models
            .filter { $0.visibility == "list" }.map(\.slug)
    }

    static func reply(to input: ReplyRequest, bearer: String, using transport: URLSession = session) async throws -> CompletedReply {
        var request = request("responses", bearer: bearer)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(input)

        let (bytes, response) = try await transport.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ConnectionError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count == 65_536 { break }
            }
            try check(response, data: data)
            throw ConnectionError.invalidResponse
        }
        for try await line in bytes.lines {
            try Task.checkCancellation()
            // Each OpenAI SSE event carries a single JSON data line.
            guard line.hasPrefix("data:") else { continue }
            let body = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty, body != "[DONE]" else { continue }
            let event = try decoder.decode(ResponseEvent.self, from: Data(body.utf8))
            if let reply = try event.completedReply() { return reply }
        }
        throw ConnectionError.interrupted
    }

    static func check(_ response: URLResponse, data: Data) throws {
        struct Envelope: Decodable { let error: APIIssue }
        guard let http = response as? HTTPURLResponse else { throw ConnectionError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw ConnectionError.failed("OpenAI rejected this connection. Reconnect in Settings.") }
            if let issue = try? decoder.decode(Envelope.self, from: data).error { throw issue.displayError }
            throw ConnectionError.failed("OpenAI returned HTTP \(http.statusCode).")
        }
    }
}
