import Foundation
import OSLog

enum WidgetSharedConfiguration {
    static let defaultAppGroupIdentifier = "group.local.projectos.codex-usage-monitor"
    static let mediumWidgetKind = "local.projectos.codex-usage-monitor.account"
    static let largeWidgetKind = "local.projectos.codex-usage-monitor.accounts-overview"

    static var appGroupIdentifier: String {
        Bundle.main.object(forInfoDictionaryKey: "WidgetAppGroupIdentifier") as? String
            ?? defaultAppGroupIdentifier
    }
}

struct WidgetDailyTokenPoint: Codable, Equatable, Sendable {
    let startDate: String
    let tokens: Int64
}

enum WidgetSnapshotStatus: String, Codable, Equatable, Sendable {
    case current
    case stale
    case signInRequired
    case failed
}

struct WidgetAccountSnapshot: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let displayName: String
    let email: String?
    let planType: String?
    let quotaWindowLabel: String?
    let remainingPercent: Int?
    let resetsAt: Date?
    let resetCreditsAvailable: Int64?
    let fetchedAt: Date?
    let status: WidgetSnapshotStatus
    let recentDailyTokens: [WidgetDailyTokenPoint]
}

struct WidgetSnapshotEnvelope: Codable, Equatable, Sendable {
    let generatedAt: Date
    let accounts: [WidgetAccountSnapshot]

    static let empty = WidgetSnapshotEnvelope(generatedAt: .distantPast, accounts: [])
}

struct WidgetSnapshotStore {
    private static let logger = Logger(
        subsystem: "local.projectos.codex-usage-monitor",
        category: "WidgetSnapshotStore"
    )

    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init?(appGroupIdentifier: String = WidgetSharedConfiguration.appGroupIdentifier) {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) else {
            Self.logger.error(
                "App Group container is unavailable for \(appGroupIdentifier, privacy: .public)"
            )
            return nil
        }
        Self.logger.debug(
            "Resolved App Group container for \(appGroupIdentifier, privacy: .public)"
        )
        self.init(root: container)
    }

    init(root: URL) {
        fileURL = root.appendingPathComponent("widget-snapshots.json")
        encoder = JSONEncoder()
        decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        decoder.dateDecodingStrategy = .iso8601
    }

    func save(_ envelope: WidgetSnapshotEnvelope) throws {
        do {
            let data = try encoder.encode(envelope)
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            Self.logger.info(
                "Published widget snapshot with \(envelope.accounts.count, privacy: .public) accounts"
            )
        } catch {
            Self.logger.error(
                "Unable to publish widget snapshot: \(error.localizedDescription, privacy: .private)"
            )
            throw error
        }
    }

    func load() throws -> WidgetSnapshotEnvelope {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            Self.logger.notice("Widget snapshot file does not exist")
            return .empty
        }
        do {
            let envelope = try decoder.decode(
                WidgetSnapshotEnvelope.self,
                from: Data(contentsOf: fileURL)
            )
            Self.logger.info(
                "Loaded widget snapshot with \(envelope.accounts.count, privacy: .public) accounts"
            )
            return envelope
        } catch {
            Self.logger.error(
                "Unable to load widget snapshot: \(error.localizedDescription, privacy: .private)"
            )
            throw error
        }
    }
}

func selectableWidgetAccountLabels(in accounts: [WidgetAccountSnapshot]) -> [String] {
    var seen = Set<String>()
    return accounts.compactMap { account in
        let label = (account.email ?? account.displayName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty,
              account.email != nil || account.status != .signInRequired,
              seen.insert(label).inserted else {
            return nil
        }
        return label
    }
}

func widgetOverviewAccounts(in accounts: [WidgetAccountSnapshot]) -> [WidgetAccountSnapshot] {
    accounts.filter { !isWidgetAddAccountPlaceholder($0) }
}

func widgetShowsAddAccountPrompt(in accounts: [WidgetAccountSnapshot]) -> Bool {
    accounts.contains(where: isWidgetAddAccountPlaceholder)
}

private func isWidgetAddAccountPlaceholder(_ account: WidgetAccountSnapshot) -> Bool {
    let email = account.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return account.status == .signInRequired && email.isEmpty
}

func widgetAccountID(
    matching option: String?,
    in accounts: [WidgetAccountSnapshot]
) -> UUID? {
    guard let option else { return accounts.first?.id }
    return accounts.first {
        ($0.email ?? $0.displayName).trimmingCharacters(in: .whitespacesAndNewlines) == option
    }?.id ?? accounts.first?.id
}
