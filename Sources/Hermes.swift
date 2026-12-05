import Foundation

/// Talks to the local Hermes agent through its CLI, in one named session so it remembers the conversation.
///   hermes chat -c <session> --create-if-missing -Q --query-file -
/// The prompt goes in on stdin (safe for any text); quiet mode prints only the reply on stdout.
enum Hermes {
    enum Failure: LocalizedError {
        case notInstalled, timedOut, failed(String)
        var errorDescription: String? {
            switch self {
            case .notInstalled: return "I can't find Hermes on this Mac. Set its path in Settings."
            case .timedOut: return "Hermes took too long to answer."
            case .failed(let why): return why.isEmpty ? "Hermes couldn't answer that." : why
            }
        }
    }

    static var session: String {
        let s = UserDefaults.standard.string(forKey: "hermesSession")?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? "Kaya" : s
    }

    static var executable: String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let custom = UserDefaults.standard.string(forKey: "hermesPath"), !custom.isEmpty {
            candidates.append((custom as NSString).expandingTildeInPath)
        }
        candidates += ["\(home)/.local/bin/hermes", "/opt/homebrew/bin/hermes", "/usr/local/bin/hermes",
                       "\(home)/.hermes/hermes-agent/.hermes/bin/hermes"]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    static var isAvailable: Bool { executable != nil }

    /// Sends one turn to Hermes and returns its reply text.
    static func ask(_ text: String, timeout: TimeInterval = 180) async throws -> String {
        guard let exe = executable else { throw Failure.notInstalled }
        // Uses Hermes's own default model. (Model flags can't be passed when resuming a named session.)
        let args = ["chat", "-c", session, "--create-if-missing", "-Q", "--query-file", "-"]

        return try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
                var env = ProcessInfo.processInfo.environment
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
                env["NO_COLOR"] = "1"
                p.environment = env

                let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
                p.standardInput = stdin
                p.standardOutput = stdout
                p.standardError = stderr

                // Drain both pipes as we go so a long reply can't fill the buffer and stall Hermes.
                let outBuf = LockedData(), errBuf = LockedData()
                stdout.fileHandleForReading.readabilityHandler = { outBuf.append($0.availableData) }
                stderr.fileHandleForReading.readabilityHandler = { errBuf.append($0.availableData) }

                do { try p.run() } catch {
                    cont.resume(throwing: Failure.failed(error.localizedDescription)); return
                }
                stdin.fileHandleForWriting.write(text.data(using: .utf8) ?? Data())
                try? stdin.fileHandleForWriting.close()

                let deadline = DispatchTime.now() + timeout
                let done = DispatchSemaphore(value: 0)
                p.terminationHandler = { _ in done.signal() }
                if done.wait(timeout: deadline) == .timedOut {
                    p.terminate()
                    stdout.fileHandleForReading.readabilityHandler = nil
                    stderr.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: Failure.timedOut); return
                }
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                outBuf.append(stdout.fileHandleForReading.readDataToEndOfFile())
                errBuf.append(stderr.fileHandleForReading.readDataToEndOfFile())

                let out = clean(String(decoding: outBuf.data, as: UTF8.self))
                if p.terminationStatus == 0, !out.isEmpty {
                    cont.resume(returning: out)
                } else {
                    let err = String(decoding: errBuf.data, as: UTF8.self)
                        .split(separator: "\n").map(String.init)
                        .last { $0.lowercased().contains("error") } ?? ""
                    cont.resume(throwing: Failure.failed(err.trimmingCharacters(in: .whitespaces)))
                }
            }
        }
    }

    /// Drops any session bookkeeping lines and ANSI codes that might reach stdout.
    static func clean(_ s: String) -> String {
        let noAnsi = s.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        return noAnsi.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix("session_id:") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Strips markdown so the reply reads and sounds natural.
    static func plain(_ s: String) -> String {
        var t = s
        for (pattern, repl) in [("```[\\s\\S]*?```", ""), ("`([^`]*)`", "$1"), ("\\*\\*([^*]+)\\*\\*", "$1"),
                                ("(?<![\\w*])\\*([^*\\n]+)\\*(?!\\w)", "$1"), ("(?m)^#{1,6}\\s*", ""),
                                ("\\[([^\\]]+)\\]\\([^)]+\\)", "$1"), ("(?m)^\\s*[-*•]\\s+", "• ")] {
            t = t.replacingOccurrences(of: pattern, with: repl, options: [.regularExpression])
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var buf = Data()
    func append(_ d: Data) { lock.lock(); buf.append(d); lock.unlock() }
    var data: Data { lock.lock(); defer { lock.unlock() }; return buf }
}
