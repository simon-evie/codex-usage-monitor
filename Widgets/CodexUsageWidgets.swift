import AppIntents
import Charts
import SwiftUI
import WidgetKit

struct CodexAccountOptionsProvider: DynamicOptionsProvider {
    func results() async throws -> [String] {
        widgetAccountOptions()
    }

    func defaultResult() async -> String? {
        widgetAccountOptions().first
    }
}

struct CodexUsageWidgetConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Codex Account"
    static var description = IntentDescription("Choose the Codex account shown in the medium widget.")

    @Parameter(title: "Account", optionsProvider: CodexAccountOptionsProvider())
    var accountID: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$accountID)")
    }

}

struct CodexUsageWidgetEntry: TimelineEntry {
    let date: Date
    let accounts: [WidgetAccountSnapshot]
    let selectedAccountID: UUID?
}

struct CodexUsageTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CodexUsageWidgetEntry {
        CodexUsageWidgetEntry(date: Date(), accounts: Self.previewAccounts, selectedAccountID: Self.previewAccounts.first?.id)
    }

    func snapshot(
        for configuration: CodexUsageWidgetConfiguration,
        in context: Context
    ) async -> CodexUsageWidgetEntry {
        if context.isPreview {
            return CodexUsageWidgetEntry(
                date: Date(),
                accounts: Self.previewAccounts,
                selectedAccountID: widgetAccountID(
                    matching: configuration.accountID,
                    in: Self.previewAccounts
                )
            )
        }
        return currentEntry(configuration: configuration)
    }

    func timeline(
        for configuration: CodexUsageWidgetConfiguration,
        in context: Context
    ) async -> Timeline<CodexUsageWidgetEntry> {
        let entry = currentEntry(configuration: configuration)
        return Timeline(
            entries: [entry],
            policy: .after(Date().addingTimeInterval(widgetRefreshInterval(for: entry)))
        )
    }

    private func currentEntry(configuration: CodexUsageWidgetConfiguration) -> CodexUsageWidgetEntry {
        let accounts = loadWidgetAccounts()
        return CodexUsageWidgetEntry(
            date: Date(),
            accounts: accounts,
            selectedAccountID: widgetAccountID(matching: configuration.accountID, in: accounts)
        )
    }

    static let previewAccounts: [WidgetAccountSnapshot] = [
        WidgetAccountSnapshot(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            displayName: "alex@example.com",
            email: "alex@example.com",
            planType: "plus",
            quotaWindowLabel: "1 week",
            remainingPercent: 77,
            resetsAt: Date().addingTimeInterval(6 * 24 * 60 * 60),
            resetCreditsAvailable: 1,
            fetchedAt: Date().addingTimeInterval(-8 * 60),
            status: .current,
            recentDailyTokens: Self.previewTokens
        ),
        WidgetAccountSnapshot(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            displayName: "sam@example.com",
            email: "sam@example.com",
            planType: "plus",
            quotaWindowLabel: "1 week",
            remainingPercent: 100,
            resetsAt: Date().addingTimeInterval(6 * 24 * 60 * 60),
            resetCreditsAvailable: 0,
            fetchedAt: Date().addingTimeInterval(-8 * 60),
            status: .current,
            recentDailyTokens: Array(Self.previewTokens.reversed())
        )
    ]

    private static let previewTokens = (0..<7).map { index in
        WidgetDailyTokenPoint(
            startDate: Self.dayFormatter.string(from: Date().addingTimeInterval(Double(index - 6) * 86_400)),
            tokens: Int64([18, 9, 17, 23, 13, 8, 11][index]) * 1_000_000
        )
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

struct CodexUsageOverviewTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> CodexUsageWidgetEntry {
        previewEntry()
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (CodexUsageWidgetEntry) -> Void
    ) {
        completion(context.isPreview ? previewEntry() : currentEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<CodexUsageWidgetEntry>) -> Void
    ) {
        let entry = currentEntry()
        completion(
            Timeline(
                entries: [entry],
                policy: .after(Date().addingTimeInterval(widgetRefreshInterval(for: entry)))
            )
        )
    }

    private func previewEntry() -> CodexUsageWidgetEntry {
        CodexUsageWidgetEntry(
            date: Date(),
            accounts: CodexUsageTimelineProvider.previewAccounts,
            selectedAccountID: nil
        )
    }

    private func currentEntry() -> CodexUsageWidgetEntry {
        let accounts = loadWidgetAccounts()
        return CodexUsageWidgetEntry(date: Date(), accounts: accounts, selectedAccountID: nil)
    }
}

private func widgetAccountOptions() -> [String] {
    selectableWidgetAccountLabels(in: loadWidgetAccounts())
}

private func loadWidgetAccounts() -> [WidgetAccountSnapshot] {
    guard let store = WidgetSnapshotStore() else { return [] }
    do {
        return try store.load().accounts
    } catch {
        return []
    }
}

private func widgetRefreshInterval(for entry: CodexUsageWidgetEntry) -> TimeInterval {
    entry.accounts.isEmpty ? 60 : 30 * 60
}

struct CodexUsageWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CodexUsageWidgetEntry

    var body: some View {
        Group {
            switch family {
            case .systemLarge:
                LargeAccountsWidget(accounts: entry.accounts)
            default:
                MediumAccountWidget(account: selectedAccount)
            }
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
    }

    private var selectedAccount: WidgetAccountSnapshot? {
        if let id = entry.selectedAccountID,
           let selected = entry.accounts.first(where: { $0.id == id }) {
            return selected
        }
        return entry.accounts.first
    }
}

private struct MediumAccountWidget: View {
    let account: WidgetAccountSnapshot?

    var body: some View {
        if let account {
            HStack(spacing: 16) {
                WidgetQuotaRing(account: account, diameter: 104)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Image(systemName: "person.crop.circle.fill")
                            .foregroundStyle(.tint)
                        Text(account.email ?? account.displayName)
                            .font(.headline)
                            .lineLimit(1)
                        if let plan = account.planType {
                            Text(plan.uppercased())
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.green)
                        }
                    }

                    Label(resetText(account.resetsAt), systemImage: "clock")
                    Label(resetCreditText(account.resetCreditsAvailable), systemImage: "arrow.counterclockwise.circle")
                    WidgetSparkline(points: account.recentDailyTokens, tint: accountTint(for: account))
                        .frame(height: 34)
                    UpdatedStatus(account: account)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            WidgetEmptyState()
        }
    }
}

private struct LargeAccountsWidget: View {
    let accounts: [WidgetAccountSnapshot]

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    private var overviewAccounts: [WidgetAccountSnapshot] {
        widgetOverviewAccounts(in: accounts)
    }

    private var visibleAccounts: [WidgetAccountSnapshot] {
        Array(overviewAccounts.prefix(4))
    }

    private var showsAddAccountPrompt: Bool {
        widgetShowsAddAccountPrompt(in: accounts)
    }

    var body: some View {
        if overviewAccounts.isEmpty && !showsAddAccountPrompt {
            WidgetEmptyState()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Codex Usage", systemImage: "gauge.with.dots.needle.50percent")
                        .font(.headline)
                    Spacer()
                    Text("\(overviewAccounts.count) \(overviewAccounts.count == 1 ? "Account" : "Accounts")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !visibleAccounts.isEmpty {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(visibleAccounts) { account in
                            LargeAccountTile(account: account)
                        }
                    }
                }

                if showsAddAccountPrompt {
                    Label("Add Account", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("Add account in Codex Usage Monitor")
                }

                if overviewAccounts.count > visibleAccounts.count {
                    Text("+\(overviewAccounts.count - visibleAccounts.count) more in Codex Usage Monitor")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }
}

private struct LargeAccountTile: View {
    let account: WidgetAccountSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                WidgetQuotaRing(account: account, diameter: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.email ?? account.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(resetCreditText(account.resetCreditsAvailable))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Label(resetText(account.resetsAt), systemImage: "clock")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            WidgetSparkline(points: account.recentDailyTokens, tint: accountTint(for: account))
                .frame(height: 30)
            UpdatedStatus(account: account)
        }
        .padding(10)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct WidgetQuotaRing: View {
    let account: WidgetAccountSnapshot
    let diameter: CGFloat

    private var progress: Double {
        min(max(Double(account.remainingPercent ?? 0) / 100, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.16), lineWidth: diameter > 60 ? 9 : 5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(accountTint(for: account), style: StrokeStyle(lineWidth: diameter > 60 ? 9 : 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            VStack(spacing: 0) {
                Text(account.remainingPercent.map { "\($0)%" } ?? "—")
                    .font(diameter > 60 ? .title.weight(.semibold) : .caption.weight(.bold))
                    .monospacedDigit()
                if diameter > 60 {
                    Text("Remaining").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(account.quotaWindowLabel ?? "Codex usage")
        .accessibilityValue(account.remainingPercent.map { "\($0) percent remaining" } ?? "Unavailable")
    }
}

private struct WidgetSparkline: View {
    let points: [WidgetDailyTokenPoint]
    let tint: Color

    var body: some View {
        if chartPoints.isEmpty {
            Rectangle().fill(.clear)
        } else {
            Chart(chartPoints) { point in
                AreaMark(x: .value("Date", point.date), y: .value("Tokens", point.tokens))
                    .foregroundStyle(tint.opacity(0.1))
                LineMark(x: .value("Date", point.date), y: .value("Tokens", point.tokens))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .accessibilityLabel("Recent daily token usage")
        }
    }

    private var chartPoints: [WidgetChartPoint] {
        points.compactMap { point in
            guard let date = widgetDayFormatter.date(from: point.startDate) else { return nil }
            return WidgetChartPoint(date: date, tokens: point.tokens)
        }
    }
}

private struct UpdatedStatus: View {
    let account: WidgetAccountSnapshot

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(statusColor).frame(width: 6, height: 6)
            Text(statusText)
            if let fetchedAt = account.fetchedAt {
                Text("· \(fetchedAt, style: .relative)")
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var statusText: String {
        isStale ? "Stale" : "Updated"
    }

    private var statusColor: Color {
        isStale ? .orange : .green
    }

    private var isStale: Bool {
        guard account.status == .current,
              let fetchedAt = account.fetchedAt else { return true }
        return Date().timeIntervalSince(fetchedAt) > 15 * 60
    }
}

private struct WidgetEmptyState: View {
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.title)
                .foregroundStyle(.secondary)
            Text("Open Codex Usage Monitor")
                .font(.headline)
            Text("Add an account and refresh usage to populate this widget.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WidgetChartPoint: Identifiable {
    let date: Date
    let tokens: Int64
    var id: Date { date }
}

private func accountTint(for account: WidgetAccountSnapshot) -> Color {
    guard let remaining = account.remainingPercent else { return .secondary }
    if remaining >= 90 { return .green }
    if remaining <= 20 { return .orange }
    return .blue
}

private func resetText(_ date: Date?) -> String {
    guard let date else { return "Reset unavailable" }
    return "Resets \(date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
}

private func resetCreditText(_ count: Int64?) -> String {
    guard let count else { return "Reset availability unavailable" }
    switch count {
    case 0: return "No resets available"
    case 1: return "1 reset available"
    default: return "\(count) resets available"
    }
}

private let widgetDayFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
}()

struct CodexUsageAccountWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetSharedConfiguration.mediumWidgetKind,
            intent: CodexUsageWidgetConfiguration.self,
            provider: CodexUsageTimelineProvider()
        ) { entry in
            CodexUsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Codex Account")
        .description("Shows remaining Codex usage for one selected account.")
        .supportedFamilies([.systemMedium])
    }
}

struct CodexUsageAccountsOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: WidgetSharedConfiguration.largeWidgetKind,
            provider: CodexUsageOverviewTimelineProvider()
        ) { entry in
            CodexUsageWidgetView(entry: entry)
        }
        .configurationDisplayName("Codex Accounts")
        .description("Shows remaining Codex usage for multiple accounts.")
        .supportedFamilies([.systemLarge])
    }
}

@main
struct CodexUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        CodexUsageAccountWidget()
        CodexUsageAccountsOverviewWidget()
    }
}

#if DEBUG
#Preview(as: .systemMedium) {
    CodexUsageAccountWidget()
} timeline: {
    CodexUsageWidgetEntry(date: Date(), accounts: [], selectedAccountID: nil)
}

#Preview(as: .systemLarge) {
    CodexUsageAccountsOverviewWidget()
} timeline: {
    CodexUsageWidgetEntry(date: Date(), accounts: [], selectedAccountID: nil)
}
#endif
