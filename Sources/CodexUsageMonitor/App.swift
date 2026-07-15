import Charts
import SwiftUI

@main
struct CodexUsageMonitorApp: App {
    @StateObject private var model = MonitorViewModel()

    var body: some Scene {
        WindowGroup("Codex Usage Monitor") {
            ContentView(model: model)
                .frame(minWidth: 560, minHeight: 480)
                .preferredColorScheme(.light)
        }
        .defaultSize(width: 1_180, height: 780)
    }
}

struct ContentView: View {
    @ObservedObject var model: MonitorViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 480, maximum: 680), spacing: 22, alignment: .top)
    ]

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if let startupIssue = model.startupIssue {
                    StartupIssueBanner(message: startupIssue)
                        .padding(.horizontal, 28)
                        .padding(.top, 18)
                }

                if model.profiles.isEmpty {
                    EmptyAccountsView(addAccount: model.addAccount)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            accountSummary

                            LazyVGrid(columns: columns, alignment: .center, spacing: 22) {
                                ForEach(Array(model.profiles.enumerated()), id: \.element.id) { index, profile in
                                    AccountCard(
                                        profile: profile,
                                        snapshot: model.snapshots[profile.id],
                                        state: model.states[profile.id] ?? .idle,
                                        isBusy: model.isBusy(profile),
                                        accent: accountAccent(index: index, snapshot: model.snapshots[profile.id]),
                                        refresh: { Task { await model.refresh(profile) } },
                                        signIn: { Task { await model.signIn(profile) } },
                                        remove: { model.remove(profile) },
                                        rename: { model.rename(profile, to: $0) }
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: 1_380)
                        .padding(.horizontal, 28)
                        .padding(.top, 24)
                        .padding(.bottom, 32)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.refreshAll()
                } label: {
                    Label("Refresh All", systemImage: "arrow.clockwise")
                }
                .disabled(model.profiles.isEmpty)

                Button {
                    model.addAccount()
                } label: {
                    Label("Add Account", systemImage: "plus")
                }
                .disabled(!model.canAddAccount)
            }
        }
        .alert("Sign in to Codex", isPresented: Binding(
            get: { model.loginChallenge != nil },
            set: { if !$0 { model.loginChallenge = nil } }
        )) {
            Button("Open sign-in page") {
                if let url = model.loginChallenge?.verificationURL { NSWorkspace.shared.open(url) }
            }
        } message: {
            Text("Complete authorization in the browser. This window will update automatically after sign-in succeeds.")
        }
        .alert("Codex Usage Monitor", isPresented: Binding(
            get: { model.lastError != nil },
            set: { if !$0 { model.lastError = nil } }
        )) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "Unknown error")
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                model.evaluateFreshness()
            }
        }
    }

    private var accountSummary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(model.profiles.count) \(model.profiles.count == 1 ? "Account" : "Accounts")")
                .font(.title3.weight(.medium))

            if let updatedAt = model.snapshots.values.map(\.fetchedAt).max() {
                Label {
                    Text("Updated: \(updatedDateFormatter.string(from: updatedAt))")
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else {
                Text("Waiting for the first usage update")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func accountAccent(index: Int, snapshot: UsageSnapshot?) -> Color {
        let remaining = snapshot.flatMap { primaryWindow(in: displayBuckets(for: $0))?.window.remainingPercent }
        if let remaining, remaining >= 90 { return .green }
        return index.isMultiple(of: 2) ? .blue : .green
    }
}

private struct StartupIssueBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Account services unavailable").font(.headline)
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct EmptyAccountsView: View {
    let addAccount: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.secondary)
            Text("No Accounts").font(.title3.weight(.semibold))
            Text("Add a Codex account to see its remaining usage and reset time.")
                .foregroundStyle(.secondary)
            Button("Add Account", action: addAccount)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AccountCard: View {
    let profile: AccountProfile
    let snapshot: UsageSnapshot?
    let state: AccountRuntimeState
    let isBusy: Bool
    let accent: Color
    let refresh: () -> Void
    let signIn: () -> Void
    let remove: () -> Void
    let rename: (String) -> Void

    @State private var editingName = ""
    @State private var statisticsExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            accountHeader
                .padding(.bottom, 22)

            if case .signInRequired = state {
                SignInRequiredView(signIn: signIn)
            } else if let snapshot {
                snapshotContent(snapshot)
            } else if case .refreshing = state {
                ProgressView("Reading usage…")
                    .frame(maxWidth: .infinity, minHeight: 360)
            } else if case .failed(let message) = state {
                ContentUnavailableView(message: message, retry: refresh)
            } else {
                ContentUnavailableView(message: "Usage has not been read yet.", retry: refresh)
            }
        }
        .padding(22)
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.48), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.055), radius: 12, y: 5)
        .contextMenu {
            Button("Refresh", action: refresh)
            Button("Sign in again", action: signIn)
            Divider()
            Button("Remove account", role: .destructive, action: remove)
        }
        .onAppear { editingName = profile.displayName }
        .onChange(of: profile.displayName) { _, newName in editingName = newName }
    }

    private var accountHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(accent.opacity(0.12))
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(accent)
            }
            .frame(width: 46, height: 46)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    TextField("Account name", text: $editingName)
                        .textFieldStyle(.plain)
                        .font(.headline)
                        .lineLimit(1)
                        .onSubmit { rename(editingName) }
                    if let plan = profile.planType {
                        Text(plan.uppercased())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
                    }
                }

                if profile.visibleName != profile.email, let email = profile.email {
                    Text(email)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)
            StatusIndicator(state: state)
            if isBusy {
                ProgressView().controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func snapshotContent(_ snapshot: UsageSnapshot) -> some View {
        let buckets = displayBuckets(for: snapshot)
        if let primary = primaryWindow(in: buckets) {
            HStack(spacing: 28) {
                QuotaRing(window: primary.window, accent: accent)
                    .frame(width: 210, height: 210)

                VStack(alignment: .leading, spacing: 14) {
                    Text(windowTitle(primary.window.label))
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)

                    Label(resetText(primary.window.resetsAt), systemImage: "clock")
                        .font(.body)
                        .foregroundStyle(.secondary)

                    Divider()

                    CreditLine(status: firstCredits(in: buckets))
                    ResetCreditsLine(summary: snapshot.resetCredits)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 222)
        } else {
            Text("No active quota window reported")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 222)
        }

        Divider().padding(.vertical, 16)

        RecentDailyTokensView(usage: snapshot.accountUsage, accent: accent)

        Divider().padding(.top, 16)

        UsageStatisticsDisclosure(
            isExpanded: $statisticsExpanded,
            usage: snapshot.accountUsage,
            buckets: buckets,
            supplementalFailure: snapshot.supplementalFailureMessage,
            failure: snapshot.failureMessage,
            accent: accent
        )
        .padding(.top, 12)
    }

    private func resetText(_ date: Date?) -> String {
        guard let date else { return "Reset time unavailable" }
        return "Resets \(resetDateFormatter.string(from: date))"
    }

    private func windowTitle(_ label: String) -> String {
        label.localizedCaseInsensitiveContains("week") ? "Weekly Usage" : label
    }
}

private struct SignInRequiredView: View {
    let signIn: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.badge.key")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text("Sign in required").font(.headline)
            Button("Sign In", action: signIn).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}

private struct ContentUnavailableView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Try Again", action: retry)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }
}

private struct QuotaRing: View {
    let window: UsageWindow
    let accent: Color

    private var progress: Double {
        min(max(Double(window.remainingPercent) / 100, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.12), style: StrokeStyle(lineWidth: 13, lineCap: .round))
            Circle()
                .trim(from: 0, to: progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .rotationEffect(.degrees(-90))

            VStack(spacing: 2) {
                Text("\(window.remainingPercent)%")
                    .font(.system(size: 43, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                Text("Remaining")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.label)
        .accessibilityValue("\(window.remainingPercent) percent remaining")
    }
}

private struct CreditLine: View {
    let status: CreditStatus?

    var body: some View {
        Label(text, systemImage: "info.circle.fill")
            .font(.body)
            .foregroundStyle(.secondary)
    }

    private var text: String {
        guard let status else { return "Credits not reported" }
        if status.unlimited { return "Unlimited credits" }
        if !status.hasCredits { return "No credits available" }
        if let balance = status.balance { return "Credits balance: \(balance)" }
        return "Credits available"
    }
}

private struct ResetCreditsLine: View {
    let summary: RateLimitResetCreditsSummary?

    var body: some View {
        Label(text, systemImage: "arrow.counterclockwise.circle.fill")
            .font(.body)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Rate-limit reset availability")
            .accessibilityValue(text)
    }

    private var text: String {
        guard let summary else { return "Reset availability unavailable" }
        switch summary.availableCount {
        case 0: return "No resets available"
        case 1: return "1 reset available"
        default: return "\(summary.availableCount) resets available"
        }
    }
}

private struct RecentDailyTokensView: View {
    let usage: AccountUsageDetails?
    let accent: Color

    private var points: [DailyUsagePoint] {
        chartPoints(from: usage?.dailyBuckets ?? [], limit: 7)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Daily Tokens").font(.headline)
                Spacer()
                Text("Last 7 Days")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if points.isEmpty {
                Text("No recent token activity reported")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 126)
            } else {
                Chart(points) { point in
                    AreaMark(
                        x: .value("Date", point.date),
                        y: .value("Tokens", point.tokens)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [accent.opacity(0.16), accent.opacity(0.015)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Tokens", point.tokens)
                    )
                    .foregroundStyle(accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("Tokens", point.tokens)
                    )
                    .foregroundStyle(accent)
                    .symbolSize(24)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 7)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine().foregroundStyle(.quaternary)
                        AxisValueLabel {
                            if let tokens = value.as(Int64.self) {
                                Text(compactNumber(tokens))
                            }
                        }
                    }
                }
                .frame(height: 145)
                .accessibilityLabel("Recent daily token usage")
                .accessibilityValue("\(points.count) reported days")
            }
        }
    }
}

private struct UsageStatisticsDisclosure: View {
    @Binding var isExpanded: Bool
    let usage: AccountUsageDetails?
    let buckets: [UsageBucket]
    let supplementalFailure: String?
    let failure: String?
    let accent: Color

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 16) {
                if let usage {
                    MetricsGrid(summary: usage.summary)
                }
                LimitsDetailView(buckets: buckets)

                if let supplementalFailure {
                    Label(supplementalFailure, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let failure {
                    Label("Latest refresh failed: \(failure)", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.top, 16)
        } label: {
            Label("Usage Statistics", systemImage: "chart.xyaxis.line")
                .font(.headline)
                .foregroundStyle(accent)
        }
        .tint(.secondary)
    }
}

private struct MetricsGrid: View {
    let summary: AccountUsageSummary

    private let columns = [GridItem(.adaptive(minimum: 130), spacing: 14, alignment: .leading)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            if let value = summary.lifetimeTokens { metric("Lifetime tokens", value.formatted()) }
            if let value = summary.peakDailyTokens { metric("Peak daily tokens", value.formatted()) }
            if let value = summary.currentStreakDays { metric("Current streak", "\(value) days") }
            if let value = summary.longestStreakDays { metric("Longest streak", "\(value) days") }
            if let value = summary.longestRunningTurnSeconds { metric("Longest turn", durationText(value)) }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body.monospacedDigit())
        }
    }

    private func durationText(_ seconds: Int64) -> String {
        if seconds >= 3_600 { return "\(seconds / 3_600)h \((seconds % 3_600) / 60)m" }
        if seconds >= 60 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds)s"
    }
}

private struct LimitsDetailView: View {
    let buckets: [UsageBucket]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(buckets) { bucket in
                VStack(alignment: .leading, spacing: 8) {
                    Text(bucket.visibleName).font(.subheadline.weight(.semibold))
                    ForEach(Array(bucket.windows.enumerated()), id: \.offset) { _, window in
                        HStack {
                            Text(window.label).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(window.remainingPercent)% remaining").monospacedDigit()
                            Text(resetText(window.resetsAt)).foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                    if let limit = bucket.individualLimit {
                        Label(
                            "Spending: \(limit.used) of \(limit.limit) · \(limit.remainingPercent)% remaining",
                            systemImage: "gauge.with.dots.needle.33percent"
                        )
                        .font(.caption)
                    }
                    if let reason = bucket.reachedReason {
                        Label(reachedText(reason), systemImage: "exclamationmark.octagon")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
    }

    private func resetText(_ date: Date?) -> String {
        guard let date else { return "Reset unavailable" }
        return "· \(resetDateFormatter.string(from: date))"
    }

    private func reachedText(_ reason: String) -> String {
        switch reason {
        case "rate_limit_reached": return "Codex usage limit reached"
        case "workspace_owner_credits_depleted": return "Workspace credits depleted"
        case "workspace_member_credits_depleted": return "Your workspace credits are depleted"
        case "workspace_owner_usage_limit_reached": return "Workspace usage limit reached"
        case "workspace_member_usage_limit_reached": return "Your workspace usage limit was reached"
        default: return "Usage is currently limited"
        }
    }
}

struct StatusIndicator: View {
    let state: AccountRuntimeState

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var label: String {
        switch state {
        case .idle: return "Not refreshed"
        case .refreshing: return "Updating"
        case .current: return "Current"
        case .stale: return "Stale"
        case .signInRequired: return "Sign in required"
        case .failed: return "Failed"
        }
    }

    private var color: Color {
        switch state {
        case .current: return .green
        case .refreshing: return .blue
        case .stale: return .orange
        case .signInRequired, .failed: return .red
        case .idle: return .secondary
        }
    }
}

private struct PrimaryQuota {
    let bucket: UsageBucket
    let window: UsageWindow
}

private struct DailyUsagePoint: Identifiable {
    let date: Date
    let tokens: Int64
    var id: Date { date }
}

private func displayBuckets(for snapshot: UsageSnapshot) -> [UsageBucket] {
    if let buckets = snapshot.buckets, !buckets.isEmpty { return buckets }
    return [UsageBucket(
        limitID: nil,
        limitName: nil,
        planType: snapshot.planType,
        windows: snapshot.windows,
        credits: nil,
        individualLimit: nil,
        reachedReason: nil
    )]
}

private func primaryWindow(in buckets: [UsageBucket]) -> PrimaryQuota? {
    let all = buckets.flatMap { bucket in bucket.windows.map { PrimaryQuota(bucket: bucket, window: $0) } }
    return all.first { $0.window.label.localizedCaseInsensitiveContains("week") } ?? all.first
}

private func firstCredits(in buckets: [UsageBucket]) -> CreditStatus? {
    buckets.compactMap(\.credits).first
}

private func chartPoints(from days: [DailyTokenUsage], limit: Int) -> [DailyUsagePoint] {
    days.suffix(limit).compactMap { day in
        guard let date = dayFormatter.date(from: day.startDate) else { return nil }
        return DailyUsagePoint(date: date, tokens: day.tokens)
    }
}

private func compactNumber(_ value: Int64) -> String {
    let magnitude = Double(value)
    if magnitude >= 1_000_000_000 { return String(format: "%.1fB", magnitude / 1_000_000_000) }
    if magnitude >= 1_000_000 { return String(format: "%.1fM", magnitude / 1_000_000) }
    if magnitude >= 1_000 { return String(format: "%.1fK", magnitude / 1_000) }
    return value.formatted()
}

private let dayFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
}()

private let resetDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d, HH:mm"
    return formatter
}()

private let updatedDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "MMM d, yyyy 'at' h:mm a"
    return formatter
}()
