import Foundation

actor ProfileStore {
    private let profilesFile: URL
    private let profilesDirectory: URL
    private let snapshotsDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(root: URL? = nil) throws {
        let base = try root ?? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("CodexUsageMonitor", isDirectory: true)

        let normalizedBase = base.standardizedFileURL
        self.profilesFile = normalizedBase.appendingPathComponent("accounts.json")
        self.profilesDirectory = normalizedBase.appendingPathComponent("Profiles", isDirectory: true)
        self.snapshotsDirectory = normalizedBase.appendingPathComponent("Snapshots", isDirectory: true)
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        decoder.dateDecodingStrategy = .iso8601

        try Self.createPrivateDirectory(normalizedBase)
        try Self.createPrivateDirectory(profilesDirectory)
        try Self.createPrivateDirectory(snapshotsDirectory)
    }

    func loadProfiles() throws -> [AccountProfile] {
        guard FileManager.default.fileExists(atPath: profilesFile.path) else { return [] }
        let storedProfiles = try decoder.decode(
            [AccountProfile].self,
            from: Data(contentsOf: profilesFile)
        )
        let normalizedProfiles = storedProfiles.map(normalizedProfile)
        if normalizedProfiles != storedProfiles {
            try saveProfiles(normalizedProfiles)
        }
        return normalizedProfiles
    }

    func createProfile(displayName: String = "New Codex account") throws -> AccountProfile {
        let id = UUID()
        let directory = profileDirectory(for: id)
        try Self.createPrivateDirectory(directory)

        let profile = AccountProfile(
            id: id,
            displayName: displayName,
            email: nil,
            planType: nil,
            profileDirectory: directory.path,
            createdAt: Date()
        )
        var profiles = try loadProfiles()
        profiles.append(profile)
        try saveProfiles(profiles)
        return profile
    }

    func update(_ profile: AccountProfile) throws {
        var profiles = try loadProfiles()
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else {
            throw MonitorError.storage("The account profile no longer exists.")
        }
        profiles[index] = profile
        try saveProfiles(profiles)
    }

    func remove(_ profile: AccountProfile) throws {
        var profiles = try loadProfiles()
        profiles.removeAll { $0.id == profile.id }
        try saveProfiles(profiles)

        let profileURL = profileDirectory(for: profile.id)
        if FileManager.default.fileExists(atPath: profileURL.path) {
            try FileManager.default.removeItem(at: profileURL)
        }
        let snapshot = snapshotURL(for: profile.id)
        if FileManager.default.fileExists(atPath: snapshot.path) {
            try FileManager.default.removeItem(at: snapshot)
        }
    }

    func saveSnapshot(_ snapshot: UsageSnapshot) throws {
        try writePrivate(encoder.encode(snapshot), to: snapshotURL(for: snapshot.accountID))
    }

    func loadSnapshot(for accountID: UUID) throws -> UsageSnapshot? {
        let url = snapshotURL(for: accountID)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try decoder.decode(UsageSnapshot.self, from: Data(contentsOf: url))
    }

    private func saveProfiles(_ profiles: [AccountProfile]) throws {
        try writePrivate(encoder.encode(profiles.map(normalizedProfile)), to: profilesFile)
    }

    private func profileDirectory(for id: UUID) -> URL {
        profilesDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func normalizedProfile(_ profile: AccountProfile) -> AccountProfile {
        AccountProfile(
            id: profile.id,
            displayName: profile.displayName,
            email: profile.email,
            planType: profile.planType,
            profileDirectory: profileDirectory(for: profile.id).path,
            createdAt: profile.createdAt
        )
    }

    private func snapshotURL(for id: UUID) -> URL {
        snapshotsDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            throw MonitorError.storage(error.localizedDescription)
        }
    }

    private static func createPrivateDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }
}
