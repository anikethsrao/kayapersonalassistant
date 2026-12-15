import AppKit
import SwiftUI

/// "Sign in with Claude Code": starts Claude Code's own sign-in, which opens the browser and stores the result itself.
/// Kaya only watches whether it worked. She never sees the login, a code or a token.
@MainActor
final class ClaudeCodeSignIn: ObservableObject {
    static let shared = ClaudeCodeSignIn()

    enum State: Equatable { case checking, notInstalled, signedOut, waitingForBrowser, waitingForTerminal, connected }

    @Published private(set) var state = State.checking
    /// Why the last try didn't work, or why a sign-in is needed.
    @Published private(set) var problem: String?

    private var login: Process?
    private var watch: Task<Void, Never>?
    /// Goes up with each try or cancel, so a late answer from an older one is ignored.
    private var attempt = 0

    static var timeLimit: TimeInterval = 180

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ClaudeCodeSignIn.shared.stop() }
        }
    }

    var isWaiting: Bool { state == .waitingForBrowser || state == .waitingForTerminal }

    /// Asks Claude Code whether it's signed in with a Claude plan.
    func refresh() async {
        guard !isWaiting else { return }
        let id = attempt
        if state != .connected { state = .checking }
        let (found, why) = await Self.look()
        guard id == attempt, !isWaiting else { return }
        state = found
        problem = why
    }

    /// A chat just failed because of the sign-in, whatever Claude Code's status says.
    func signInNeeded() {
        guard !isWaiting else { return }
        attempt += 1
        state = .signedOut
        problem = nil   // the chat already says why
    }

    func signIn() {
        stop()
        problem = nil
        let id = attempt
        do {
            login = try ClaudeCodeBrain.startLogin { worked in
                Task { @MainActor in await ClaudeCodeSignIn.shared.loginEnded(id, worked: worked) }
            }
        } catch {
            state = ClaudeCodeBrain.executable == nil ? .notInstalled : .signedOut
            problem = error.localizedDescription
            return
        }
        state = .waitingForBrowser
        watch = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.timeLimit * 1e9))
            guard !Task.isCancelled else { return }
            self?.giveUp(id)
        }
    }

    /// For when the browser can't hand the result back: any code is pasted into Terminal, never into Kaya.
    func signInWithTerminal() {
        stop()
        problem = nil
        let id = attempt
        guard ClaudeCodeBrain.openLoginInTerminal() else {
            state = .signedOut
            problem = "I couldn't open Terminal."
            return
        }
        state = .waitingForTerminal
        watch = Task { [weak self] in
            let end = Date().addingTimeInterval(Self.timeLimit)
            while Date() < end {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled else { return }
                let (found, _) = await Self.look()
                guard let self, id == self.attempt else { return }
                if found == .connected { self.state = .connected; return }
            }
            self?.giveUp(id)
        }
    }

    func cancel() {
        stop()
        state = .signedOut
        problem = nil
    }

    private func loginEnded(_ id: Int, worked: Bool) async {
        guard id == attempt else { return }
        login = nil
        let (found, why) = await Self.look()
        guard id == attempt else { return }
        watch?.cancel()
        attempt += 1
        state = found
        problem = found == .connected ? nil : (worked ? why : nil) ?? "The sign-in didn't finish. Try again, or use Terminal."
    }

    private func giveUp(_ id: Int) {
        guard id == attempt else { return }
        stop()
        state = .signedOut
        problem = "The sign-in took too long, so I stopped waiting. Try again."
    }

    private func stop() {
        attempt += 1
        watch?.cancel()
        watch = nil
        if let login, login.isRunning { login.terminate() }
        login = nil
    }

    private static func look() async -> (State, String?) {
        do {
            try await ClaudeCodeBrain.checkSignIn()
            return (.connected, nil)
        } catch ClaudeCodeBrain.Failure.notInstalled {
            return (.notInstalled, nil)
        } catch ClaudeCodeBrain.Failure.notSignedIn {
            return (.signedOut, nil)
        } catch {
            return (.signedOut, error.localizedDescription)
        }
    }
}

/// The sign-in button and its progress, used in Settings and in the chat bubble.
struct ClaudeCodeSignInView: View {
    var inChat = false
    @ObservedObject private var session = ClaudeCodeSignIn.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch session.state {
            case .checking:
                waiting("Checking your sign-in…")
            case .notInstalled:
                status("Claude Code isn't installed on this Mac.", "exclamationmark.triangle.fill", K.coral)
                Link("Get Claude Code ↗", destination: URL(string: "https://code.claude.com/docs/en/setup")!)
                    .font(caption)
            case .signedOut:
                if inChat {
                    Button("Sign in with Claude Code") { session.signIn() }.buttonStyle(InkButtonStyle(filled: true))
                } else {
                    Button("Sign in with Claude Code") { session.signIn() }.buttonStyle(.borderedProminent).tint(K.fur)
                }
                hint("Opens your browser. The page will say Claude Code, because that's what you're signing in to. Pick the account with your Claude plan.")
            case .waitingForBrowser:
                waiting("Waiting for you to approve in your browser…")
                HStack(spacing: 12) {
                    Button("Cancel") { session.cancel() }
                    Button("Not working? Use Terminal") { session.signInWithTerminal() }
                }
                .buttonStyle(.link).font(caption)
            case .waitingForTerminal:
                waiting("Finish signing in from the Terminal window…")
                Button("Cancel") { session.cancel() }.buttonStyle(.link).font(caption)
            case .connected:
                status(inChat ? "Connected to your Claude plan. Ask me again!" : "Connected to your Claude plan",
                       "checkmark.circle.fill", K.teal)
            }
            if let problem = session.problem {
                Text(problem).font(caption).foregroundColor(K.coral).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var caption: Font { inChat ? .system(size: 11.5, weight: .medium, design: .rounded) : .caption }
    private var main: Font { inChat ? .system(size: 12.5, weight: .semibold, design: .rounded) : .system(size: 12.5) }

    private func status(_ text: String, _ symbol: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol).font(main).foregroundColor(tint)
    }
    private func waiting(_ text: String) -> some View {
        HStack(spacing: 8) {
            PulseDots(tint: K.teal)
            Text(text).font(main).foregroundColor(inChat ? K.ink.opacity(0.7) : .secondary)
        }
    }
    private func hint(_ text: String) -> some View {
        Text(text).font(caption).foregroundColor(inChat ? K.ink.opacity(0.55) : .secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
