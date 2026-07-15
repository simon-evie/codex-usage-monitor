import Foundation

struct AccountProfile: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var displayName: String
    var email: String?
    var planType: String?
    let profileDirectory: String
    let createdAt: Date

    var visibleName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (email ?? "Unidentified account") : trimmed
    }
}

struct UsageWindow: Codable, Equatable, Sendable {
    let label: String
    let durationMinutes: Int?
    let usedPercent: Int
    let remainingPercent: Int
    let resetsAt: Date?
}

struct CreditStatus: Codable, Equatable, Sendable {
    let hasCredits: Bool
    let unlimited: Bool
    let balance: String?
}

struct RateLimitResetCreditsSummary: Codable, Equatable, Sendable {
    let availableCount: Int64
}

struct SpendControlStatus: Codable, Equatable, Sendable {
    let limit: String
    let used: String
    let remainingPercent: Int
    let resetsAt: Date
}

struct UsageBucket: Codable, Equatable, Identifiable, Sendable {
    let limitID: String?
    let limitName: String?
    let planType: String?
    let windows: [UsageWindow]
    let credits: CreditStatus?
    let individualLimit: SpendControlStatus?
    let reachedReason: String?

    var id: String { limitID ?? limitName ?? "default" }

    var visibleName: String {
        if let limitName, !limitName.isEmpty { return limitName }
        if limitID == "codex" { return "Codex" }
        if let limitID, !limitID.isEmpty { return limitID }
        return "Codex usage"
    }
}

struct AccountUsageSummary: Codable, Equatable, Sendable {
    let lifetimeTokens: Int64?
    let peakDailyTokens: Int64?
    let currentStreakDays: Int64?
    let longestStreakDays: Int64?
    let longestRunningTurnSeconds: Int64?
}

struct DailyTokenUsage: Codable, Equatable, Sendable {
    let startDate: String
    let tokens: Int64
}

struct AccountUsageDetails: Codable, Equatable, Sendable {
    let summary: AccountUsageSummary
    let dailyBuckets: [DailyTokenUsage]?
}

enum SnapshotStatus: String, Codable, Sendable {
    case current
    case stale
    case signInRequired
    case failed
}

struct UsageSnapshot: Codable, Identifiable, Equatable, Sendable {
    var id: UUID { accountID }
    let accountID: UUID
    let accountEmail: String?
    let planType: String?
    let windows: [UsageWindow]
    let buckets: [UsageBucket]?
    let resetCredits: RateLimitResetCreditsSummary?
    let accountUsage: AccountUsageDetails?
    let supplementalFailureMessage: String?
    let fetchedAt: Date
    let source: String
    var status: SnapshotStatus
    var failureMessage: String?

    func evaluated(at date: Date, staleAfter: TimeInterval) -> UsageSnapshot {
        guard status == .current, date.timeIntervalSince(fetchedAt) > staleAfter else { return self }
        var copy = self
        copy.status = .stale
        return copy
    }
}

enum AccountRuntimeState: Equatable, Sendable {
    case idle
    case refreshing
    case current
    case stale
    case signInRequired
    case failed(String)
}

struct AccountOperationRegistry: Sendable {
    private(set) var activeAccountIDs: Set<UUID> = []

    mutating func begin(for accountID: UUID) -> Bool {
        activeAccountIDs.insert(accountID).inserted
    }

    mutating func end(for accountID: UUID) {
        activeAccountIDs.remove(accountID)
    }

    func isActive(for accountID: UUID) -> Bool {
        activeAccountIDs.contains(accountID)
    }
}

struct LoginChallenge: Equatable, Sendable {
    let loginID: String
    let verificationURL: URL
}

enum MonitorError: LocalizedError, Equatable {
    case codexNotFound
    case processLaunch(String)
    case timedOut(String)
    case malformedResponse(String)
    case rpc(String)
    case signInRequired
    case loginFailed(String)
    case storage(String)

    var errorDescription: String? {
        switch self {
        case .codexNotFound:
            return "Codex could not be found. Install Codex or the ChatGPT app and try again."
        case .processLaunch(let detail): return "Codex could not start: \(detail)"
        case .timedOut(let operation): return "Timed out while \(operation)."
        case .malformedResponse(let detail): return "Codex returned an unreadable response: \(detail)"
        case .rpc(let message): return "Codex reported an error: \(message)"
        case .signInRequired: return "This account needs to sign in again."
        case .loginFailed(let message): return "Sign-in failed: \(message)"
        case .storage(let message): return "Local account storage failed: \(message)"
        }
    }
}
