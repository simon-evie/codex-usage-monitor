import Foundation
import Testing
@testable import CodexUsageMonitor

@Test func parsesCodexBucketAndConvertsUsedToRemaining() throws {
    let accountID = UUID()
    let response: [String: Any] = [
        "rateLimitResetCredits": ["availableCount": 1],
        "rateLimits": ["primary": NSNull()],
        "rateLimitsByLimitId": [
            "codex": [
                "primary": [
                    "usedPercent": 4,
                    "windowDurationMins": 300,
                    "resetsAt": 1_800_000_000
                ],
                "secondary": [
                    "usedPercent": 35,
                    "windowDurationMins": 10_080,
                    "resetsAt": 1_800_604_800
                ]
            ]
        ]
    ]

    let snapshot = try CodexProtocolParser.snapshot(
        from: response,
        accountID: accountID,
        email: "owner@example.com",
        planType: "plus",
        fetchedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    #expect(snapshot.accountID == accountID)
    #expect(snapshot.windows.map(\.remainingPercent) == [96, 65])
    #expect(snapshot.windows.map(\.label) == ["5 hours", "1 week"])
    #expect(snapshot.buckets?.count == 1)
    #expect(snapshot.buckets?.first?.limitID == "codex")
    #expect(snapshot.resetCredits?.availableCount == 1)
    #expect(snapshot.source == "Codex app-server")
}

@Test func parsesCompleteOfficialAccountDetails() throws {
    let usage = try CodexProtocolParser.accountUsage(from: [
        "summary": [
            "lifetimeTokens": 1_234_567,
            "peakDailyTokens": 45_000,
            "currentStreakDays": 3,
            "longestStreakDays": 9,
            "longestRunningTurnSec": 321
        ],
        "dailyUsageBuckets": [
            ["startDate": "2026-07-12", "tokens": 12_345]
        ]
    ])
    let response: [String: Any] = [
        "rateLimitResetCredits": ["availableCount": 0, "credits": []],
        "rateLimitsByLimitId": [
            "codex": [
                "limitId": "codex",
                "limitName": "Codex",
                "planType": "plus",
                "primary": ["usedPercent": 12, "windowDurationMins": 300],
                "credits": ["hasCredits": true, "unlimited": false, "balance": "8.50"],
                "individualLimit": [
                    "limit": "25.00",
                    "used": "5.00",
                    "remainingPercent": 80,
                    "resetsAt": 1_800_000_000
                ],
                "rateLimitReachedType": "workspace_member_usage_limit_reached"
            ],
            "other": [
                "limitId": "other",
                "limitName": "Other workload",
                "secondary": ["usedPercent": 50, "windowDurationMins": 1_440]
            ]
        ]
    ]

    let snapshot = try CodexProtocolParser.snapshot(
        from: response,
        accountID: UUID(),
        email: "owner@example.com",
        planType: "plus",
        accountUsage: usage
    )

    #expect(snapshot.buckets?.map(\.visibleName) == ["Codex", "Other workload"])
    #expect(snapshot.windows.map(\.remainingPercent) == [88, 50])
    #expect(snapshot.buckets?.first?.credits?.balance == "8.50")
    #expect(snapshot.buckets?.first?.individualLimit?.remainingPercent == 80)
    #expect(snapshot.buckets?.first?.reachedReason == "workspace_member_usage_limit_reached")
    #expect(snapshot.resetCredits?.availableCount == 0)
    #expect(snapshot.accountUsage?.summary.lifetimeTokens == 1_234_567)
    #expect(snapshot.accountUsage?.dailyBuckets?.first?.tokens == 12_345)
}

@Test func rollingUpdateMergesOnlyMatchingBucketAndPreservesUsageDetails() throws {
    let usage = AccountUsageDetails(
        summary: AccountUsageSummary(
            lifetimeTokens: 100,
            peakDailyTokens: nil,
            currentStreakDays: nil,
            longestStreakDays: nil,
            longestRunningTurnSeconds: nil
        ),
        dailyBuckets: nil
    )
    let initial = try CodexProtocolParser.snapshot(
        from: [
            "rateLimitsByLimitId": [
                "codex": [
                    "limitId": "codex",
                    "limitName": "Codex",
                    "primary": ["usedPercent": 10, "windowDurationMins": 300],
                    "secondary": ["usedPercent": 20, "windowDurationMins": 10_080],
                    "credits": ["hasCredits": true, "unlimited": false, "balance": "7"]
                ],
                "other": [
                    "limitId": "other",
                    "primary": ["usedPercent": 40, "windowDurationMins": 60]
                ]
            ]
        ],
        accountID: UUID(),
        email: nil,
        planType: "plus",
        accountUsage: usage
    )

    let merged = try CodexProtocolParser.mergingRateLimitUpdate(
        ["rateLimits": [
            "limitId": "codex",
            "primary": ["usedPercent": 25, "windowDurationMins": 300]
        ]],
        into: initial,
        fetchedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )

    #expect(merged.buckets?.first?.windows.map(\.remainingPercent) == [75, 80])
    #expect(merged.buckets?.first?.credits?.balance == "7")
    #expect(merged.buckets?.last?.windows.first?.remainingPercent == 60)
    #expect(merged.accountUsage?.summary.lifetimeTokens == 100)
    #expect(merged.resetCredits == initial.resetCredits)
    #expect(merged.source == "Codex app-server live update")
}

@Test func ignoresMissingOrInvalidResetCreditCounts() throws {
    let base: [String: Any] = [
        "rateLimits": ["primary": ["usedPercent": 0, "windowDurationMins": 300]]
    ]
    let missing = try CodexProtocolParser.snapshot(
        from: base,
        accountID: UUID(),
        email: nil,
        planType: "plus"
    )
    #expect(missing.resetCredits == nil)

    var invalid = base
    invalid["rateLimitResetCredits"] = ["availableCount": -1]
    let parsedInvalid = try CodexProtocolParser.snapshot(
        from: invalid,
        accountID: UUID(),
        email: nil,
        planType: "plus"
    )
    #expect(parsedInvalid.resetCredits == nil)
}

@Test func widgetSnapshotStoreRoundTripsSanitizedData() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CodexUsageWidgetStore-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = WidgetSnapshotStore(root: root)
    let account = WidgetAccountSnapshot(
        id: UUID(),
        displayName: "Owner",
        email: "owner@example.com",
        planType: "plus",
        quotaWindowLabel: "1 week",
        remainingPercent: 77,
        resetsAt: Date(timeIntervalSince1970: 1_800_000_000),
        resetCreditsAvailable: 1,
        fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
        status: .current,
        recentDailyTokens: [WidgetDailyTokenPoint(startDate: "2026-07-14", tokens: 123)]
    )
    let envelope = WidgetSnapshotEnvelope(generatedAt: Date(), accounts: [account])

    try store.save(envelope)
    let decoded = try store.load()

    #expect(decoded.accounts == [account])
    #expect(decoded.accounts.first?.resetCreditsAvailable == 1)
}

@Test func widgetAccountOptionsExposeVisibleAccountsAndRestoreSelection() {
    let firstID = UUID()
    let secondID = UUID()
    let accounts = [
        WidgetAccountSnapshot(
            id: firstID,
            displayName: "First",
            email: " first@example.com ",
            planType: "plus",
            quotaWindowLabel: nil,
            remainingPercent: nil,
            resetsAt: nil,
            resetCreditsAvailable: nil,
            fetchedAt: nil,
            status: .current,
            recentDailyTokens: []
        ),
        WidgetAccountSnapshot(
            id: secondID,
            displayName: "Second",
            email: "second@example.com",
            planType: "plus",
            quotaWindowLabel: nil,
            remainingPercent: nil,
            resetsAt: nil,
            resetCreditsAvailable: nil,
            fetchedAt: nil,
            status: .stale,
            recentDailyTokens: []
        ),
        WidgetAccountSnapshot(
            id: UUID(),
            displayName: "New Codex account",
            email: nil,
            planType: nil,
            quotaWindowLabel: nil,
            remainingPercent: nil,
            resetsAt: nil,
            resetCreditsAvailable: nil,
            fetchedAt: nil,
            status: .signInRequired,
            recentDailyTokens: []
        )
    ]

    #expect(selectableWidgetAccountLabels(in: accounts) == [
        "first@example.com",
        "second@example.com"
    ])
    #expect(widgetOverviewAccounts(in: accounts).map(\.id) == [firstID, secondID])
    #expect(widgetShowsAddAccountPrompt(in: accounts))
    #expect(widgetAccountID(matching: "second@example.com", in: accounts) == secondID)
    #expect(widgetAccountID(matching: nil, in: accounts) == firstID)
}

@Test func widgetOverviewKeepsKnownAccountThatNeedsSignIn() {
    let accountID = UUID()
    let account = WidgetAccountSnapshot(
        id: accountID,
        displayName: "Known account",
        email: "known@example.com",
        planType: "plus",
        quotaWindowLabel: nil,
        remainingPercent: nil,
        resetsAt: nil,
        resetCreditsAvailable: nil,
        fetchedAt: nil,
        status: .signInRequired,
        recentDailyTokens: []
    )

    #expect(widgetOverviewAccounts(in: [account]).map(\.id) == [accountID])
    #expect(!widgetShowsAddAccountPrompt(in: [account]))
}

@Test func rejectsInvalidUsagePercent() {
    let response: [String: Any] = [
        "rateLimits": ["primary": ["usedPercent": 101]]
    ]
    #expect(throws: MonitorError.self) {
        _ = try CodexProtocolParser.snapshot(
            from: response,
            accountID: UUID(),
            email: nil,
            planType: nil
        )
    }
}

@Test func marksOnlyCurrentSnapshotsAsStale() {
    let old = Date(timeIntervalSince1970: 1_000)
    let snapshot = UsageSnapshot(
        accountID: UUID(),
        accountEmail: nil,
        planType: nil,
        windows: [],
        buckets: nil,
        resetCredits: nil,
        accountUsage: nil,
        supplementalFailureMessage: nil,
        fetchedAt: old,
        source: "test",
        status: .current,
        failureMessage: nil
    )
    let evaluated = snapshot.evaluated(at: old.addingTimeInterval(901), staleAfter: 900)
    #expect(evaluated.status == .stale)
}

@Test func decodesSprintOneSnapshotWithoutNewOptionalFields() throws {
    let accountID = UUID()
    let json = """
    {
      "accountID": "\(accountID.uuidString)",
      "windows": [],
      "fetchedAt": "2026-07-13T05:00:00Z",
      "source": "Codex app-server",
      "status": "current"
    }
    """
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let snapshot = try decoder.decode(UsageSnapshot.self, from: Data(json.utf8))
    #expect(snapshot.buckets == nil)
    #expect(snapshot.resetCredits == nil)
    #expect(snapshot.accountUsage == nil)
    #expect(snapshot.supplementalFailureMessage == nil)
}

@Test func profileStoreIsolatesAndRemovesAccounts() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CodexUsageMonitorTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = try ProfileStore(root: root)
    let first = try await store.createProfile(displayName: "First")
    let second = try await store.createProfile(displayName: "Second")

    #expect(first.profileDirectory != second.profileDirectory)
    #expect(FileManager.default.fileExists(atPath: first.profileDirectory))
    #expect(FileManager.default.fileExists(atPath: second.profileDirectory))

    try await store.remove(first)
    let remaining = try await store.loadProfiles()
    #expect(remaining.map(\.id) == [second.id])
    #expect(remaining.first?.profileDirectory == second.profileDirectory)
    #expect(!FileManager.default.fileExists(atPath: first.profileDirectory))
    #expect(FileManager.default.fileExists(atPath: second.profileDirectory))
}

@Test func profileStoreIgnoresPersistedAndCallerSuppliedProfilePaths() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("CodexUsageMonitorPathSafety-\(UUID().uuidString)", isDirectory: true)
    let outside = FileManager.default.temporaryDirectory
        .appendingPathComponent("CodexUsageMonitorOutside-\(UUID().uuidString)", isDirectory: true)
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    let marker = outside.appendingPathComponent("keep.txt")
    try Data("keep".utf8).write(to: marker)

    let store = try ProfileStore(root: root)
    let created = try await store.createProfile(displayName: "Original")
    let untrusted = AccountProfile(
        id: created.id,
        displayName: "Updated",
        email: "owner@example.com",
        planType: "plus",
        profileDirectory: outside.path,
        createdAt: created.createdAt
    )
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode([untrusted]).write(to: root.appendingPathComponent("accounts.json"))

    let loaded = try await store.loadProfiles()
    let expectedDirectory = root
        .appendingPathComponent("Profiles", isDirectory: true)
        .appendingPathComponent(created.id.uuidString, isDirectory: true)
        .path
    #expect(loaded.first?.profileDirectory == expectedDirectory)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let persisted = try decoder.decode(
        [AccountProfile].self,
        from: Data(contentsOf: root.appendingPathComponent("accounts.json"))
    )
    #expect(persisted.first?.profileDirectory == expectedDirectory)

    try await store.update(untrusted)
    #expect(try await store.loadProfiles().first?.profileDirectory == expectedDirectory)

    try await store.remove(untrusted)
    #expect(!FileManager.default.fileExists(atPath: expectedDirectory))
    #expect(FileManager.default.fileExists(atPath: marker.path))
}

@Test func appServerClientVersionUsesBundleValueOrCurrentFallback() {
    #expect(CodexRPCSession.normalizedClientVersion(" 1.2.3 ") == "1.2.3")
    #expect(CodexRPCSession.normalizedClientVersion(nil) == "0.2.0")
    #expect(CodexRPCSession.normalizedClientVersion("  ") == "0.2.0")
}

@Test func loginChallengeRequiresSecureHostedAuthorizationURL() throws {
    let challenge = try CodexAppServerClient.loginChallenge(from: [
        "loginId": "login-1",
        "authUrl": "https://auth.example.com/device"
    ])
    #expect(challenge.loginID == "login-1")
    #expect(challenge.verificationURL.host == "auth.example.com")

    for invalidURL in [
        "http://auth.example.com/device",
        "file:///tmp/device",
        "https:///device",
        "not a URL"
    ] {
        #expect(throws: MonitorError.self) {
            _ = try CodexAppServerClient.loginChallenge(from: [
                "loginId": "login-1",
                "authUrl": invalidURL
            ])
        }
    }
}

@Test func emptyProfileUsesAppServerAndRequiresSignIn() throws {
    guard ProcessInfo.processInfo.environment["RUN_CODEX_INTEGRATION_TESTS"] == "1" else {
        return
    }
    let client = try CodexAppServerClient.locate()
    let profileDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("CodexUsageMonitorEmptyProfile-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: profileDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: profileDirectory) }

    let session = CodexRPCSession(codexURL: client.codexURL, profileDirectory: profileDirectory)
    defer { session.stop() }
    try session.start()
    let result = try session.request(method: "account/read", params: ["refreshToken": false])

    #expect(throws: MonitorError.signInRequired) {
        _ = try CodexProtocolParser.account(from: result)
    }
}

@Test func accountOperationsAreSerializedPerAccount() {
    let accountID = UUID()
    let otherID = UUID()
    var registry = AccountOperationRegistry()

    let firstBegin = registry.begin(for: accountID)
    let duplicateBegin = registry.begin(for: accountID)
    let otherBegin = registry.begin(for: otherID)
    #expect(firstBegin)
    #expect(!duplicateBegin)
    #expect(otherBegin)
    registry.end(for: accountID)
    let beginAfterEnd = registry.begin(for: accountID)
    #expect(beginAfterEnd)
}

@Test func codexLocatorUsesPathAndReportsMissingBinary() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("CodexUsageMonitorPath-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let executable = directory.appendingPathComponent("codex")
    try Data("test".utf8).write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)

    let located = try CodexAppServerClient.locate(
        environment: ["PATH": directory.path],
        fixedCandidates: []
    )
    #expect(located.codexURL.path == executable.path)

    #expect(throws: MonitorError.codexNotFound) {
        _ = try CodexAppServerClient.locate(environment: ["PATH": ""], fixedCandidates: [])
    }
}
