import Foundation

final class JSONLineReader {
    private let condition = NSCondition()
    private var objects: [[String: Any]] = []
    private var buffer = Data()
    private var closed = false

    init(handle: FileHandle) {
        handle.readabilityHandler = { [weak self] file in
            let data = file.availableData
            guard let self else { return }
            self.condition.lock()
            defer { self.condition.unlock() }
            if data.isEmpty {
                self.closed = true
                self.condition.broadcast()
                return
            }
            self.buffer.append(data)
            self.consumeLines()
            self.condition.broadcast()
        }
    }

    func next(until deadline: Date) -> [String: Any]? {
        condition.lock()
        defer { condition.unlock() }
        while objects.isEmpty && !closed {
            guard condition.wait(until: deadline) else { return nil }
        }
        return objects.isEmpty ? nil : objects.removeFirst()
    }

    private func consumeLines() {
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[..<newline]
            buffer.removeSubrange(...newline)
            guard !line.isEmpty,
                  let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else {
                continue
            }
            objects.append(object)
        }
    }
}

final class CodexRPCSession {
    static let fallbackClientVersion = "0.2.0"

    private let process = Process()
    private let stdinPipe = Pipe()
    private let stdoutPipe = Pipe()
    private let stderrPipe = Pipe()
    private var reader: JSONLineReader?
    private var nextID = 1
    private let lifecycleLock = NSLock()
    private var stopped = false

    init(codexURL: URL, profileDirectory: URL) {
        process.executableURL = codexURL
        process.arguments = ["app-server", "--stdio"]
        var environment = ProcessInfo.processInfo.environment
        environment["CODEX_HOME"] = profileDirectory.path
        environment["RUST_LOG"] = "error"
        process.environment = environment
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        stderrPipe.fileHandleForReading.readabilityHandler = { file in
            _ = file.availableData
        }
    }

    func start() throws {
        do {
            try process.run()
        } catch {
            throw MonitorError.processLaunch(error.localizedDescription)
        }
        reader = JSONLineReader(handle: stdoutPipe.fileHandleForReading)
        _ = try request(
            method: "initialize",
            params: [
                "clientInfo": [
                    "name": "codex-usage-monitor",
                    "title": "Codex Usage Monitor",
                    "version": Self.clientVersion()
                ]
            ],
            timeout: 15
        )
        try send(["method": "initialized"])
    }

    func request(method: String, params: Any? = nil, timeout: TimeInterval = 15) throws -> [String: Any] {
        let id = nextID
        nextID += 1
        var message: [String: Any] = ["id": id, "method": method]
        if let params { message["params"] = params }
        try send(message)
        return try waitForResponse(id: id, operation: method, timeout: timeout)
    }

    func waitForNotification(
        method: String,
        matching: (([String: Any]) -> Bool)? = nil,
        timeout: TimeInterval
    ) throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(timeout)
        while let object = reader?.next(until: deadline) {
            guard object["method"] as? String == method,
                  let params = object["params"] as? [String: Any] else { continue }
            if matching?(params) ?? true { return params }
        }
        throw MonitorError.timedOut("waiting for \(method)")
    }

    func streamNotifications(
        method: String,
        handler: @escaping @Sendable ([String: Any]) -> Void
    ) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            while let self, !self.isStopped {
                do {
                    let params = try self.waitForNotification(method: method, timeout: 5)
                    handler(params)
                } catch MonitorError.timedOut {
                    continue
                } catch {
                    return
                }
            }
        }
    }

    func stop() {
        lifecycleLock.lock()
        guard !stopped else {
            lifecycleLock.unlock()
            return
        }
        stopped = true
        lifecycleLock.unlock()
        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        try? stdinPipe.fileHandleForWriting.close()
        try? stdoutPipe.fileHandleForReading.close()
        try? stderrPipe.fileHandleForReading.close()
    }

    deinit { stop() }

    static func clientVersion(from bundle: Bundle = .main) -> String {
        normalizedClientVersion(
            bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        )
    }

    static func normalizedClientVersion(_ version: String?) -> String {
        let trimmed = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallbackClientVersion : trimmed
    }

    private var isStopped: Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        return stopped
    }

    private func send(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(0x0A)
        do {
            try stdinPipe.fileHandleForWriting.write(contentsOf: data)
        } catch {
            throw MonitorError.processLaunch("Could not write to Codex app-server.")
        }
    }

    private func waitForResponse(id: Int, operation: String, timeout: TimeInterval) throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(timeout)
        while let object = reader?.next(until: deadline) {
            guard (object["id"] as? NSNumber)?.intValue == id else { continue }
            if let error = object["error"] as? [String: Any] {
                let message = error["message"] as? String ?? "Unknown RPC error"
                if message.localizedCaseInsensitiveContains("sign in") || message.contains("401") {
                    throw MonitorError.signInRequired
                }
                throw MonitorError.rpc(message)
            }
            guard let result = object["result"] as? [String: Any] else {
                throw MonitorError.malformedResponse("\(operation) did not return a result object.")
            }
            return result
        }
        throw MonitorError.timedOut(operation)
    }
}

struct CodexAppServerClient: Sendable {
    let codexURL: URL

    static func locate(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fixedCandidates: [String] = [
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex"
        ]
    ) throws -> CodexAppServerClient {
        var candidates = fixedCandidates
        if let path = environment["PATH"] {
            candidates.append(contentsOf: path
                .split(separator: ":")
                .map { URL(fileURLWithPath: String($0), isDirectory: true).appendingPathComponent("codex").path })
        }
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return CodexAppServerClient(codexURL: URL(fileURLWithPath: path))
        }
        throw MonitorError.codexNotFound
    }

    func fetchUsage(for profile: AccountProfile) throws -> (AccountProfile, UsageSnapshot) {
        let session = CodexRPCSession(
            codexURL: codexURL,
            profileDirectory: URL(fileURLWithPath: profile.profileDirectory, isDirectory: true)
        )
        defer { session.stop() }
        try session.start()
        let accountResult = try session.request(method: "account/read", params: ["refreshToken": false])
        let account = try CodexProtocolParser.account(from: accountResult)
        let limits = try session.request(method: "account/rateLimits/read")
        let accountUsage: AccountUsageDetails?
        let supplementalFailureMessage: String?
        do {
            accountUsage = try CodexProtocolParser.accountUsage(
                from: session.request(method: "account/usage/read", params: NSNull())
            )
            supplementalFailureMessage = nil
        } catch {
            accountUsage = nil
            supplementalFailureMessage = "Detailed usage statistics are unavailable: \(error.localizedDescription)"
        }

        var updated = profile
        updated.email = account.email
        updated.planType = account.planType
        if profile.displayName == "New Codex account", let email = account.email {
            updated.displayName = email
        }
        let snapshot = try CodexProtocolParser.snapshot(
            from: limits,
            accountID: profile.id,
            email: account.email,
            planType: account.planType,
            accountUsage: accountUsage,
            supplementalFailureMessage: supplementalFailureMessage
        )
        return (updated, snapshot)
    }

    func openRateLimitStream(
        for profile: AccountProfile,
        onUpdate: @escaping @Sendable ([String: Any]) -> Void
    ) throws -> CodexRPCSession {
        let session = CodexRPCSession(
            codexURL: codexURL,
            profileDirectory: URL(fileURLWithPath: profile.profileDirectory, isDirectory: true)
        )
        do {
            try session.start()
            _ = try session.request(method: "account/read", params: ["refreshToken": false])
            _ = try session.request(method: "account/rateLimits/read")
            session.streamNotifications(method: "account/rateLimits/updated", handler: onUpdate)
            return session
        } catch {
            session.stop()
            throw error
        }
    }

    func login(
        profile: AccountProfile,
        challenge: @escaping @Sendable (LoginChallenge) -> Void
    ) throws -> AccountProfile {
        let session = CodexRPCSession(
            codexURL: codexURL,
            profileDirectory: URL(fileURLWithPath: profile.profileDirectory, isDirectory: true)
        )
        defer { session.stop() }
        try session.start()
        let result = try session.request(
            method: "account/login/start",
            params: [
                "type": "chatgpt",
                "appBrand": "codex",
                "codexStreamlinedLogin": true,
                "useHostedLoginSuccessPage": true
            ],
            timeout: 30
        )
        let loginChallenge = try Self.loginChallenge(from: result)
        let loginID = loginChallenge.loginID
        challenge(loginChallenge)
        let completion = try session.waitForNotification(
            method: "account/login/completed",
            matching: { $0["loginId"] as? String == loginID },
            timeout: 600
        )
        guard completion["success"] as? Bool == true else {
            throw MonitorError.loginFailed(completion["error"] as? String ?? "Unknown sign-in error")
        }
        try secureAuthenticationFile(in: profile.profileDirectory)

        let account = try CodexProtocolParser.account(
            from: try session.request(method: "account/read", params: ["refreshToken": false])
        )
        var updated = profile
        updated.email = account.email
        updated.planType = account.planType
        if let email = account.email { updated.displayName = email }
        return updated
    }

    static func loginChallenge(from result: [String: Any]) throws -> LoginChallenge {
        guard let loginID = result["loginId"] as? String,
              !loginID.isEmpty,
              let urlString = result["authUrl"] as? String,
              let url = URL(string: urlString),
              url.scheme?.lowercased() == "https",
              let host = url.host,
              !host.isEmpty else {
            throw MonitorError.malformedResponse("Codex sign-in did not provide a secure authorization URL.")
        }
        return LoginChallenge(loginID: loginID, verificationURL: url)
    }

    private func secureAuthenticationFile(in profileDirectory: String) throws {
        let authPath = URL(fileURLWithPath: profileDirectory, isDirectory: true)
            .appendingPathComponent("auth.json").path
        guard FileManager.default.fileExists(atPath: authPath) else {
            throw MonitorError.storage("Codex completed sign-in without creating an authentication file.")
        }
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: authPath)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: profileDirectory)
        } catch {
            throw MonitorError.storage("Could not restrict the authentication file permissions.")
        }
    }
}
