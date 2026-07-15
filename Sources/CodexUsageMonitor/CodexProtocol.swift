import Foundation

enum CodexProtocolParser {
    static func account(from result: [String: Any]) throws -> (email: String?, planType: String?) {
        guard let accountValue = result["account"] else { throw MonitorError.signInRequired }
        guard !(accountValue is NSNull), let account = accountValue as? [String: Any] else {
            throw MonitorError.signInRequired
        }
        guard account["type"] as? String == "chatgpt" else { throw MonitorError.signInRequired }
        return (account["email"] as? String, account["planType"] as? String)
    }

    static func snapshot(
        from result: [String: Any],
        accountID: UUID,
        email: String?,
        planType: String?,
        accountUsage: AccountUsageDetails? = nil,
        supplementalFailureMessage: String? = nil,
        fetchedAt: Date = Date()
    ) throws -> UsageSnapshot {
        let namedBuckets: [(String?, [String: Any])]? = (result["rateLimitsByLimitId"] as? [String: Any])?.compactMap { key, value in
                guard let object = value as? [String: Any] else { return nil }
                return (Optional(key), object)
            }.sorted { lhs, rhs in
                if lhs.0 == "codex" { return true }
                if rhs.0 == "codex" { return false }
                return (lhs.0 ?? "") < (rhs.0 ?? "")
            }
        let rawBuckets: [(String?, [String: Any])]
        if let namedBuckets, !namedBuckets.isEmpty {
            rawBuckets = namedBuckets
        } else if let fallback = result["rateLimits"] as? [String: Any] {
            rawBuckets = [(nil, fallback)]
        } else {
            throw MonitorError.malformedResponse("No rate-limit bucket was present.")
        }

        let parsedBuckets = try rawBuckets.map { key, object in
            try bucket(from: object, fallbackID: key)
        }
        guard !parsedBuckets.isEmpty else {
            throw MonitorError.malformedResponse("No readable rate-limit bucket was present.")
        }
        let windows = parsedBuckets.flatMap(\.windows)

        return UsageSnapshot(
            accountID: accountID,
            accountEmail: email,
            planType: planType,
            windows: windows,
            buckets: parsedBuckets,
            resetCredits: resetCreditsSummary(from: result["rateLimitResetCredits"]),
            accountUsage: accountUsage,
            supplementalFailureMessage: supplementalFailureMessage,
            fetchedAt: fetchedAt,
            source: "Codex app-server",
            status: .current,
            failureMessage: nil
        )
    }

    static func accountUsage(from result: [String: Any]) throws -> AccountUsageDetails {
        guard let summary = result["summary"] as? [String: Any] else {
            throw MonitorError.malformedResponse("Account usage did not include a summary.")
        }
        let parsedSummary = AccountUsageSummary(
            lifetimeTokens: integer64(summary["lifetimeTokens"]),
            peakDailyTokens: integer64(summary["peakDailyTokens"]),
            currentStreakDays: integer64(summary["currentStreakDays"]),
            longestStreakDays: integer64(summary["longestStreakDays"]),
            longestRunningTurnSeconds: integer64(summary["longestRunningTurnSec"])
        )
        let dailyBuckets: [DailyTokenUsage]? = (result["dailyUsageBuckets"] as? [[String: Any]])?.compactMap { object in
            guard let startDate = object["startDate"] as? String,
                  let tokens = integer64(object["tokens"]) else { return nil }
            return DailyTokenUsage(startDate: startDate, tokens: tokens)
        }.sorted { $0.startDate < $1.startDate }
        return AccountUsageDetails(summary: parsedSummary, dailyBuckets: dailyBuckets)
    }

    static func mergingRateLimitUpdate(
        _ params: [String: Any],
        into snapshot: UsageSnapshot,
        fetchedAt: Date = Date()
    ) throws -> UsageSnapshot {
        guard let update = params["rateLimits"] as? [String: Any] else {
            throw MonitorError.malformedResponse("A rolling update did not include rate limits.")
        }
        var buckets = snapshot.buckets ?? [UsageBucket(
            limitID: nil,
            limitName: nil,
            planType: snapshot.planType,
            windows: snapshot.windows,
            credits: nil,
            individualLimit: nil,
            reachedReason: nil
        )]
        let updateID = update["limitId"] as? String
        let matchIndex = buckets.firstIndex { bucket in
            if let updateID { return bucket.limitID == updateID }
            return buckets.count == 1
        }

        if let matchIndex {
            buckets[matchIndex] = try mergedBucket(update, existing: buckets[matchIndex])
        } else {
            buckets.append(try bucket(from: update, fallbackID: updateID))
        }

        return UsageSnapshot(
            accountID: snapshot.accountID,
            accountEmail: snapshot.accountEmail,
            planType: snapshot.planType,
            windows: buckets.flatMap(\.windows),
            buckets: buckets,
            resetCredits: snapshot.resetCredits,
            accountUsage: snapshot.accountUsage,
            supplementalFailureMessage: snapshot.supplementalFailureMessage,
            fetchedAt: fetchedAt,
            source: "Codex app-server live update",
            status: .current,
            failureMessage: nil
        )
    }

    private static func bucket(from object: [String: Any], fallbackID: String?) throws -> UsageBucket {
        var windows: [UsageWindow] = []
        if let primary = object["primary"] as? [String: Any] {
            windows.append(try window(from: primary, fallbackLabel: "Primary window"))
        }
        if let secondary = object["secondary"] as? [String: Any] {
            windows.append(try window(from: secondary, fallbackLabel: "Secondary window"))
        }

        return UsageBucket(
            limitID: object["limitId"] as? String ?? fallbackID,
            limitName: object["limitName"] as? String,
            planType: object["planType"] as? String,
            windows: windows,
            credits: creditStatus(from: object["credits"]),
            individualLimit: spendControl(from: object["individualLimit"]),
            reachedReason: object["rateLimitReachedType"] as? String
        )
    }

    private static func mergedBucket(
        _ update: [String: Any],
        existing: UsageBucket
    ) throws -> UsageBucket {
        var windows: [UsageWindow] = []
        if let primary = update["primary"] as? [String: Any] {
            windows.append(try window(from: primary, fallbackLabel: "Primary window"))
        } else if let existingPrimary = existing.windows.first {
            windows.append(existingPrimary)
        }
        if let secondary = update["secondary"] as? [String: Any] {
            windows.append(try window(from: secondary, fallbackLabel: "Secondary window"))
        } else if existing.windows.count > 1 {
            windows.append(existing.windows[1])
        }

        return UsageBucket(
            limitID: update["limitId"] as? String ?? existing.limitID,
            limitName: update["limitName"] as? String ?? existing.limitName,
            planType: update["planType"] as? String ?? existing.planType,
            windows: windows,
            credits: creditStatus(from: update["credits"]) ?? existing.credits,
            individualLimit: spendControl(from: update["individualLimit"]) ?? existing.individualLimit,
            reachedReason: update["rateLimitReachedType"] as? String ?? existing.reachedReason
        )
    }

    private static func creditStatus(from value: Any?) -> CreditStatus? {
        guard let object = value as? [String: Any],
              let hasCredits = object["hasCredits"] as? Bool,
              let unlimited = object["unlimited"] as? Bool else { return nil }
        return CreditStatus(
            hasCredits: hasCredits,
            unlimited: unlimited,
            balance: object["balance"] as? String
        )
    }

    private static func resetCreditsSummary(from value: Any?) -> RateLimitResetCreditsSummary? {
        guard let object = value as? [String: Any],
              let availableCount = integer64(object["availableCount"]),
              availableCount >= 0 else { return nil }
        return RateLimitResetCreditsSummary(availableCount: availableCount)
    }

    private static func spendControl(from value: Any?) -> SpendControlStatus? {
        guard let object = value as? [String: Any],
              let limit = object["limit"] as? String,
              let used = object["used"] as? String,
              let remaining = integer(object["remainingPercent"]),
              (0...100).contains(remaining),
              let resetsAt = integer64(object["resetsAt"]) else { return nil }
        return SpendControlStatus(
            limit: limit,
            used: used,
            remainingPercent: remaining,
            resetsAt: Date(timeIntervalSince1970: TimeInterval(resetsAt))
        )
    }

    private static func window(from object: [String: Any], fallbackLabel: String) throws -> UsageWindow {
        guard let used = integer(object["usedPercent"]), (0...100).contains(used) else {
            throw MonitorError.malformedResponse("A usage window had an invalid usedPercent value.")
        }
        let duration = integer(object["windowDurationMins"])
        let resetSeconds = integer(object["resetsAt"])
        return UsageWindow(
            label: label(for: duration, fallback: fallbackLabel),
            durationMinutes: duration,
            usedPercent: used,
            remainingPercent: 100 - used,
            resetsAt: resetSeconds.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let integer = value as? Int { return integer }
        return nil
    }

    private static func integer64(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let integer = value as? Int64 { return integer }
        if let integer = value as? Int { return Int64(integer) }
        return nil
    }

    private static func label(for minutes: Int?, fallback: String) -> String {
        guard let minutes else { return fallback }
        if minutes % 10_080 == 0 { return "\(minutes / 10_080) week" + (minutes == 10_080 ? "" : "s") }
        if minutes % 1_440 == 0 { return "\(minutes / 1_440) day" + (minutes == 1_440 ? "" : "s") }
        if minutes % 60 == 0 { return "\(minutes / 60) hour" + (minutes == 60 ? "" : "s") }
        return "\(minutes) minutes"
    }
}
