import SwiftUI

struct UsageCard: View {
    @ObservedObject var model: PillModel
    @ObservedObject var connection: OpenAIConnection
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.metalSampleTime) private var sampleTime
    @Environment(\.openURL) private var openURL
    @State private var report: UsageWeek?
    @State private var revealed = false

    init(model: PillModel) {
        self.model = model
        connection = model.connection
    }

    private var expanded: Bool { revealed || reduced || sampleTime != nil }
    private var week: UsageWeek { report ?? .local(model.usage, source: connection.mode) }
    private var refreshID: String { "\(connection.mode.rawValue):\(connection.billingProject):\(model.usage.count)" }

    var body: some View {
        MetalCard(isUsage: true) {
            HStack(spacing: 4) {
                VStack(spacing: 4) {
                    Text("Weekly Spending Statistics")
                        .font(.inter(18.5, bold: true))
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background { tile(opacity: 0.63) }
                    spending
                    summary
                }
                .frame(width: 283)
                chart
            }
            .padding(PillMetrics.usageTileInset)
        }
        .onAppear { revealed = true }
        .task(id: refreshID) {
            report = nil
            guard connection.mode == .apiKey, sampleTime == nil else { return }
            do { report = try await .project(history: model.usage, project: connection.billingProject) }
            catch {
                guard !Task.isCancelled else { return }
                report = .local(model.usage, source: .apiKey, note: error.localizedDescription)
            }
        }
    }

    private func tile(opacity: Double = 0.76) -> some View {
        TintedGlass(shape: RoundedRectangle(cornerRadius: PillMetrics.nestedRadius(PillMetrics.usageTileInset), style: .circular),
                    tint: .graphite.opacity(opacity * 0.88))
    }

    private var spending: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(week.isEstimate ? "Estimated API equivalent" : "Project billed costs")
                .font(.inter(12, bold: true))
            if week.costsAvailable {
                Text(week.cost.formatted(.currency(code: week.currency).precision(.fractionLength(2...5))))
                    .font(.inter(40, bold: true)).minimumScaleFactor(0.55).lineLimit(1)
                if let change = week.changeFromLastWeek {
                    Text("\(change.formatted(.percent.precision(.fractionLength(0)))) vs. the same days last week")
                        .font(.inter(12)).lineLimit(1).minimumScaleFactor(0.75)
                } else {
                    Text(week.isEstimate ? "This week’s pill usage" : "This week · UTC")
                        .font(.inter(12))
                }
            } else {
                Text(week.note ?? "Loading billed costs…")
                    .font(.inter(13)).lineLimit(3)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { tile() }
    }

    private var summary: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(week.projectTokens ? "Project tokens" : "Tokens from this pill").font(.inter(12, bold: true))
                Text(week.tokens.formatted()).font(.inter(21, bold: true))
            }
            Spacer()
            if connection.mode == .subscription {
                Button("Manage Usage") { openURL(URL(string: "https://chatgpt.com/settings/usage")!) }
                    .buttonStyle(GlassPress()).font(.inter(11, bold: true))
            } else if !week.costsAvailable {
                Button("Settings") { model.toggleOverlay(.settings) }
                    .buttonStyle(GlassPress()).font(.inter(11, bold: true))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 62)
        .background { tile(opacity: 0.65) }
    }

    private var chart: some View {
        let scale = max(week.days.map(\.tokens).max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Daily Tokens").font(.inter(15, bold: true))
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(Array(week.days.enumerated()), id: \.element.id) { index, day in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.pillInk.opacity(day.tokens > 0 ? 1 : 0.28))
                            .frame(height: expanded ? max(2, 144 * CGFloat(day.tokens) / CGFloat(scale)) : 2)
                        Text(["M", "T", "W", "T", "F", "S", "S"][index])
                            .font(.inter(11, bold: true))
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(day.tokens.formatted()) tokens")
                    .accessibilityLabel("\(day.id.formatted(date: .abbreviated, time: .omitted)), \(day.tokens) tokens")
                    .animation(reduced ? nil : .spring(duration: 0.5).delay(0.04 * Double(index)), value: expanded)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { tile(opacity: 0.89) }
    }
}
