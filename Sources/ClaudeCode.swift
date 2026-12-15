import AppKit

/// Claude through the real Claude Code program on this Mac, so chats count toward the user's Claude plan
/// instead of paid API tokens. Claude Code does its own sign-in; Kaya never sees or stores it.
/// Chat only: every tool is off, and no settings, plugins, MCP servers or CLAUDE.md files are loaded.
enum ClaudeCodeBrain {
    enum Failure: LocalizedError, Equatable {
        case notInstalled, notSignedIn, notAPlan, timedOut, failed(String)
        var errorDescription: String? {
            switch self {
            case .notInstalled: return "I can't find Claude Code on this Mac."
            case .notSignedIn: return "Claude Code isn't signed in to your Claude plan yet."
            case .notAPlan: return "Claude Code isn't using a Claude subscription, so I stopped before it could cost you API tokens. Sign in with your Claude plan instead."
            case .timedOut: return "Claude Code took too long to answer."
            case .failed(let why): return why.isEmpty ? "Claude Code couldn't answer that." : "Claude Code: \(why)"
            }
        }
    }

    /// Claude Code's own names for the newest model of each kind, cheapest first.
    static let models = [BrainModel(id: "haiku", label: "Haiku (lightest on your limits)"),
                         BrainModel(id: "sonnet", label: "Sonnet"),
                         BrainModel(id: "opus", label: "Opus (uses the most)")]

    static var executable: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let custom = UserDefaults.standard.string(forKey: "claudeCodePath"), !custom.isEmpty {
            candidates.append((custom as NSString).expandingTildeInPath)
        }
        candidates += ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
                       "\(home)/.claude/local/claude"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Throws unless Claude Code is signed in with a Claude plan (not an API key, Console account or cloud provider).
    static func checkSignIn() async throws {
        let r = try await run(["auth", "status", "--json"], input: "", timeout: 20)
        guard let obj = object(r.out) else { throw Failure.failed("I couldn't check its sign-in.") }
        guard obj["loggedIn"] as? Bool == true else { throw Failure.notSignedIn }
        guard obj["authMethod"] as? String == "claude.ai", obj["apiProvider"] as? String == "firstParty",
              let plan = obj["subscriptionType"] as? String, !plan.isEmpty else { throw Failure.notAPlan }
    }

    static func ask(system: String, history: [BrainTurn], user: String) async throws -> String {
        try await checkSignIn()
        let past = history.map { "\($0.role == "user" ? "User" : "You"): \($0.text)" }.joined(separator: "\n")
        let prompt = past.isEmpty ? user : "Recent conversation:\n\(past)\n\nThe user's new message:\n\(user)"
        let r = try await run(["-p", "--output-format", "json", "--model", BrainKind.claudeCode.model,
                               "--tools", "", "--safe-mode", "--restricted", "--strict-mcp-config",
                               "--disable-slash-commands", "--no-session-persistence"],
                              system: system, input: prompt, timeout: 120)
        guard let obj = object(r.out) else { throw Failure.failed(String(r.err.prefix(160))) }
        if obj["stop_reason"] as? String == "refusal" { throw CloudBrain.Failure.refused(.claudeCode) }
        let text = (obj["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if r.status != 0 || obj["is_error"] as? Bool == true {
            if text.lowercased().contains("not logged in") || text.contains("/login") { throw Failure.notSignedIn }
            throw Failure.failed(String(text.prefix(200)))
        }
        if text.isEmpty { throw CloudBrain.Failure.empty(.claudeCode) }
        return text
    }

    // MARK: Signing in

    /// Starts Claude Code's own sign-in for a Claude subscription. It opens the browser and waits for the answer;
    /// `ended` says whether it finished well. What it prints is thrown away.
    static func startLogin(ended: @escaping @Sendable (Bool) -> Void) throws -> Process {
        guard let exe = executable else { throw Failure.notInstalled }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = ["auth", "login", "--claudeai"]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.environment = environment
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { ended($0.terminationStatus == 0) }
        try p.run()
        return p
    }

    /// Opens Terminal with the same sign-in already running.
    static func openLoginInTerminal() -> Bool {
        loginScript().map { NSWorkspace.shared.open($0) } ?? false
    }

    static func loginScript() -> URL? {
        guard let exe = executable else { return nil }
        let quoted = "'" + exe.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Sign in to Claude Code.command")
        let script = "#!/bin/bash\nclear\n\(quoted) auth login --claudeai\necho\necho 'You can close this window and go back to Kaya.'\n"
        try? FileManager.default.removeItem(at: file)
        guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8),
                                             attributes: [.posixPermissions: 0o700]) else { return nil }
        return file
    }

    // MARK: Running it

    /// Only what it needs: an API key or other provider set on this Mac must not replace the plan sign-in.
    private static var environment: [String: String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var env = ["HOME": home, "NO_COLOR": "1",
                   "PATH": "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        for k in ["USER", "LOGNAME", "TMPDIR", "LANG", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY"] {
            env[k] = ProcessInfo.processInfo.environment[k]
        }
        return env
    }

    private static func object(_ s: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
    }

    /// The text goes through private temporary files, deleted afterwards: that keeps notes about the user out of
    /// the process list, and no pipe can fill up and stall.
    private static func run(_ args: [String], system: String? = nil, input: String,
                            timeout: TimeInterval) async throws -> (status: Int32, out: String, err: String) {
        guard let exe = executable else { throw Failure.notInstalled }
        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(with: Result { try runNow(exe, args, system: system, input: input, timeout: timeout) })
            }
        }
    }

    private static func runNow(_ exe: String, _ args: [String], system: String?, input: String,
                               timeout: TimeInterval) throws -> (status: Int32, out: String, err: String) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("kaya-claude-\(UUID().uuidString)", isDirectory: true)
        // An empty folder to run in, so Claude Code has no project around it.
        let work = dir.appendingPathComponent("empty", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        func file(_ name: String, _ text: String = "") throws -> URL {
            let url = dir.appendingPathComponent(name)
            guard fm.createFile(atPath: url.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
                throw Failure.failed("I couldn't write a temporary file.")
            }
            return url
        }
        let inURL = try file("in", input), outURL = try file("out"), errURL = try file("err")

        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = try args + (system.map { ["--system-prompt-file", try file("system", $0).path] } ?? [])
        p.currentDirectoryURL = work
        p.environment = environment
        p.standardInput = try FileHandle(forReadingFrom: inURL)
        p.standardOutput = try FileHandle(forWritingTo: outURL)
        p.standardError = try FileHandle(forWritingTo: errURL)

        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in done.signal() }
        do { try p.run() } catch { throw Failure.failed(error.localizedDescription) }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            throw Failure.timedOut
        }
        let out = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        let err = (try? String(contentsOf: errURL, encoding: .utf8)) ?? ""
        return (p.terminationStatus, out, err.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
