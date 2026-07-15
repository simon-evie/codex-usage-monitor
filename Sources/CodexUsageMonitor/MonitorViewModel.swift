import AppKit
import Foundation
import WidgetKit

@MainActor
final class MonitorViewModel: ObservableObject {
    @Published private(set) var profiles: [AccountProfile] = []
    @Published private(set) var snapshots: [UUID: UsageSnapshot] = [:]
    @Published private(set) var states: [UUID: AccountRuntimeState] = [:]
    @Published private(set) var startupIssue: String?
    @Published var loginChallenge: LoginChallenge?
    @Published var lastError: String?

    private var store: ProfileStore?
    private var client: CodexAppServerClient?
    private var operations = AccountOperationRegistry()
    private var liveSessions: [UUID: CodexRPCSession] = [:]
    private var liveSessionsStarting: Set<UUID> = []
    private let staleAfter: TimeInterval = 15 * 60
    private let widgetStore = WidgetSnapshotStore()

    init() {
        do {
            store = try ProfileStore()
        } catch {
            startupIssue = error.localizedDescription
        }
        do {
            client = try CodexAppServerClient.locate()
        } catch {
            startupIssue = [startupIssue, error.localizedDescription]
                .compactMap { $0 }
                .joined(separator: " ")
        }
        Task { await load() }
    }

    deinit {
        for session in liveSessions.values { session.stop() }
    }

    var canAddAccount: Bool { store != nil && client != nil }

    func isBusy(_ profile: AccountProfile) -> Bool {
        operations.isActive(for: profile.id)
    }

    func load() async {
        guard let store else { return }
        do {
            profiles = try await store.loadProfiles()
            for profile in profiles {
                if let stored = try await store.loadSnapshot(for: profile.id) {
                    let snapshot = stored.evaluated(at: Date(), staleAfter: staleAfter)
                    snapshots[profile.id] = snapshot
                    states[profile.id] = state(for: snapshot)
                } else {
                    states[profile.id] = profile.email == nil ? .signInRequired : .idle
                }
            }
            for profile in profiles where profile.email != nil {
                ensureLiveUpdates(for: profile)
            }
            publishWidgetSnapshots()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addAccount() {
        guard let store, client != nil else {
            lastError = startupIssue ?? "Account services are unavailable."
            return
        }
        Task {
            do {
                let profile = try await store.createProfile()
                profiles.append(profile)
                states[profile.id] = .signInRequired
                await signIn(profile)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func signIn(_ profile: AccountProfile) async {
        guard operations.begin(for: profile.id) else { return }
        defer { operations.end(for: profile.id) }
        stopLiveUpdates(for: profile.id)
        guard let client, let store else {
            states[profile.id] = .failed(startupIssue ?? "Account services are unavailable.")
            return
        }
        states[profile.id] = .refreshing
        do {
            let updated = try await Task.detached(priority: .userInitiated) {
                try client.login(profile: profile) { challenge in
                    Task { @MainActor in
                        self.loginChallenge = challenge
                        NSWorkspace.shared.open(challenge.verificationURL)
                    }
                }
            }.value
            try await store.update(updated)
            replaceProfile(updated)
            loginChallenge = nil
            await refreshInternal(updated, client: client, store: store)
        } catch {
            states[profile.id] = .failed(error.localizedDescription)
            lastError = error.localizedDescription
        }
    }

    func refreshAll() {
        Task {
            await withTaskGroup(of: Void.self) { group in
                for profile in profiles {
                    group.addTask { await self.refresh(profile) }
                }
            }
        }
    }

    func evaluateFreshness() {
        for (accountID, snapshot) in snapshots {
            let evaluated = snapshot.evaluated(at: Date(), staleAfter: staleAfter)
            guard evaluated.status != snapshot.status else { continue }
            snapshots[accountID] = evaluated
            states[accountID] = state(for: evaluated)
        }
    }

    func refresh(_ profile: AccountProfile) async {
        guard operations.begin(for: profile.id) else { return }
        defer { operations.end(for: profile.id) }
        guard let client, let store else {
            states[profile.id] = .failed(startupIssue ?? "Account services are unavailable.")
            return
        }
        await refreshInternal(profile, client: client, store: store)
    }

    private func refreshInternal(
        _ profile: AccountProfile,
        client: CodexAppServerClient,
        store: ProfileStore
    ) async {
        states[profile.id] = .refreshing
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try client.fetchUsage(for: profile)
            }.value
            try await store.update(result.0)
            try await store.saveSnapshot(result.1)
            replaceProfile(result.0)
            snapshots[profile.id] = result.1
            states[profile.id] = .current
            publishWidgetSnapshots()
            ensureLiveUpdates(for: result.0)
        } catch MonitorError.signInRequired {
            states[profile.id] = .signInRequired
        } catch {
            if let previous = snapshots[profile.id] {
                var stale = previous
                stale.status = .stale
                stale.failureMessage = error.localizedDescription
                snapshots[profile.id] = stale
                states[profile.id] = .stale
            } else {
                states[profile.id] = .failed(error.localizedDescription)
            }
        }
    }

    func remove(_ profile: AccountProfile) {
        guard operations.begin(for: profile.id) else {
            lastError = "Wait for the current account operation to finish before removing it."
            return
        }
        guard let store else {
            operations.end(for: profile.id)
            lastError = startupIssue ?? "Account storage is unavailable."
            return
        }
        states[profile.id] = .refreshing
        stopLiveUpdates(for: profile.id)
        Task {
            defer { operations.end(for: profile.id) }
            do {
                try await store.remove(profile)
                profiles.removeAll { $0.id == profile.id }
                snapshots.removeValue(forKey: profile.id)
                states.removeValue(forKey: profile.id)
                publishWidgetSnapshots()
            } catch {
                states[profile.id] = .failed(error.localizedDescription)
                lastError = error.localizedDescription
            }
        }
    }

    func rename(_ profile: AccountProfile, to value: String) {
        guard operations.begin(for: profile.id) else { return }
        guard let store else {
            operations.end(for: profile.id)
            lastError = startupIssue ?? "Account storage is unavailable."
            return
        }
        let previousState = states[profile.id] ?? .idle
        states[profile.id] = .refreshing
        Task {
            defer { operations.end(for: profile.id) }
            do {
                var updated = profile
                updated.displayName = value
                try await store.update(updated)
                replaceProfile(updated)
                states[profile.id] = previousState
                publishWidgetSnapshots()
            } catch {
                states[profile.id] = .failed(error.localizedDescription)
                lastError = error.localizedDescription
            }
        }
    }

    private func replaceProfile(_ profile: AccountProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
    }

    private func ensureLiveUpdates(for profile: AccountProfile) {
        guard liveSessions[profile.id] == nil,
              !liveSessionsStarting.contains(profile.id),
              let client else { return }
        liveSessionsStarting.insert(profile.id)
        let accountID = profile.id
        let handler: @Sendable ([String: Any]) -> Void = { [weak self] params in
            Task { @MainActor [weak self] in
                self?.applyLiveUpdate(params, accountID: accountID)
            }
        }
        Task {
            do {
                let session = try await Task.detached(priority: .utility) {
                    try client.openRateLimitStream(for: profile, onUpdate: handler)
                }.value
                guard liveSessionsStarting.remove(accountID) != nil else {
                    session.stop()
                    return
                }
                guard profiles.contains(where: { $0.id == accountID }) else {
                    session.stop()
                    return
                }
                liveSessions[accountID] = session
            } catch {
                liveSessionsStarting.remove(accountID)
            }
        }
    }

    private func stopLiveUpdates(for accountID: UUID) {
        liveSessionsStarting.remove(accountID)
        liveSessions.removeValue(forKey: accountID)?.stop()
    }

    private func applyLiveUpdate(_ params: [String: Any], accountID: UUID) {
        guard let existing = snapshots[accountID] else { return }
        do {
            let updated = try CodexProtocolParser.mergingRateLimitUpdate(params, into: existing)
            snapshots[accountID] = updated
            states[accountID] = .current
            publishWidgetSnapshots()
            if let store {
                Task { try? await store.saveSnapshot(updated) }
            }
        } catch {
            // Sparse rolling updates are best-effort; the last complete snapshot remains authoritative.
        }
    }

    private func state(for snapshot: UsageSnapshot) -> AccountRuntimeState {
        switch snapshot.status {
        case .current: return .current
        case .stale: return .stale
        case .signInRequired: return .signInRequired
        case .failed: return .failed(snapshot.failureMessage ?? "Unknown error")
        }
    }

    private func publishWidgetSnapshots() {
        guard let widgetStore else { return }
        let accounts = profiles.map { profile in
            let snapshot = snapshots[profile.id]
            let primary = snapshot.flatMap(primaryWidgetWindow)
            return WidgetAccountSnapshot(
                id: profile.id,
                displayName: profile.visibleName,
                email: profile.email,
                planType: profile.planType,
                quotaWindowLabel: primary?.label,
                remainingPercent: primary?.remainingPercent,
                resetsAt: primary?.resetsAt,
                resetCreditsAvailable: snapshot?.resetCredits?.availableCount,
                fetchedAt: snapshot?.fetchedAt,
                status: widgetStatus(snapshot?.status, profile: profile),
                recentDailyTokens: (snapshot?.accountUsage?.dailyBuckets ?? []).suffix(7).map {
                    WidgetDailyTokenPoint(startDate: $0.startDate, tokens: $0.tokens)
                }
            )
        }
        do {
            try widgetStore.save(WidgetSnapshotEnvelope(generatedAt: Date(), accounts: accounts))
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedConfiguration.mediumWidgetKind)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedConfiguration.largeWidgetKind)
        } catch {
            // Widget publication is best-effort and must never block the host app's account workflow.
        }
    }

    private func primaryWidgetWindow(in snapshot: UsageSnapshot) -> UsageWindow? {
        let windows = (snapshot.buckets ?? []).flatMap(\.windows)
        let available = windows.isEmpty ? snapshot.windows : windows
        return available.first { $0.label.localizedCaseInsensitiveContains("week") } ?? available.first
    }

    private func widgetStatus(_ status: SnapshotStatus?, profile: AccountProfile) -> WidgetSnapshotStatus {
        switch status {
        case .current: return .current
        case .stale: return .stale
        case .signInRequired: return .signInRequired
        case .failed: return .failed
        case nil: return profile.email == nil ? .signInRequired : .failed
        }
    }
}
