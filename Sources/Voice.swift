import AppKit
import AVFoundation
import Speech

enum VoicePhase: Equatable {
    case off          // mic closed
    case waiting      // listening only for "Hey Kaya"
    case hearing      // capturing what you say after the wake word
    case thinking     // waiting on Hermes
    case speaking     // reading the reply aloud
}

struct ChatLine: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    let text: String
    var isError = false
}

/// Audio buffers arrive on a realtime thread; this hands them to whichever recognition request is current.
/// It also keeps the last fraction of a second of audio, so a request started by a click or a key
/// still hears a word you began saying just before it existed.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recent: [AVAudioPCMBuffer] = []
    private var recentFrames: AVAudioFrameCount = 0
    private let keepSeconds = 0.6

    /// `preroll`: first feed the new request the audio captured just before it.
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?, preroll: Bool = false) {
        lock.lock(); defer { lock.unlock() }
        request = r
        if let r, preroll { recent.forEach { r.append($0) } }
    }

    func append(_ b: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(b)
        guard let copy = Self.copy(b) else { return }
        recent.append(copy)
        recentFrames += copy.frameLength
        let keep = AVAudioFrameCount(b.format.sampleRate * keepSeconds)
        while recentFrames > keep, let first = recent.first, recentFrames - first.frameLength >= keep {
            recent.removeFirst()
            recentFrames -= first.frameLength
        }
    }

    func clearRecent() { lock.lock(); recent.removeAll(); recentFrames = 0; lock.unlock() }

    private static func copy(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let c = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength) else { return nil }
        c.frameLength = b.frameLength
        let n = Int(b.format.channelCount), frames = Int(b.frameLength)
        if let src = b.floatChannelData, let dst = c.floatChannelData {
            for ch in 0..<(b.format.isInterleaved ? 1 : n) {
                dst[ch].update(from: src[ch], count: frames * (b.format.isInterleaved ? n : 1))
            }
        } else if let src = b.int16ChannelData, let dst = c.int16ChannelData {
            for ch in 0..<(b.format.isInterleaved ? 1 : n) {
                dst[ch].update(from: src[ch], count: frames * (b.format.isInterleaved ? n : 1))
            }
        } else { return nil }
        return c
    }
}

/// Wake word ("Hey Kaya") → capture what follows → ask Hermes → show + speak the reply.
/// Recognition runs on-device only: nothing you say leaves the Mac until it is sent to Hermes.
@MainActor
final class VoiceController: NSObject, ObservableObject {
    @Published private(set) var phase: VoicePhase = .off
    @Published private(set) var live = ""          // what Kaya is hearing right now
    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var claudeSignInNeeded = false   // the last message failed because Claude Code is signed out
    @Published private(set) var problem: String?   // why the wake word isn't running, if it isn't

    weak var store: BriefingStore?
    var onWake: () -> Void = {}

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var taskStarted = Date()
    private var carried = ""                // command words from earlier recogniser segments (see updateCommand)
    private var carriedBefore = ""
    private var segmentEndRaw: String?      // transcript at the last segment end, until we know if it reset
    private var heardAt = Date()
    private var lastChange = Date()
    private var command = ""
    private var ticker: Timer?
    private var tapInstalled = false
    private let local = LocalAssistant()

    private static let wake = try! NSRegularExpression(
        pattern: "\\b(hey|hi|hay|okay|ok|yo)[,.!\\s]+(kaya|kaia|kaiya|kaja|kya|kayah|caya|kyah|kiya)\\b[,.!?]?",
        options: [.caseInsensitive])

    var wakeEnabled: Bool { UserDefaults.standard.bool(forKey: "voiceWake") }
    var speakReplies: Bool { UserDefaults.standard.bool(forKey: "voiceSpeak") }

    override init() {
        super.init()
        KokoroEngine.shared.warmUp()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartAfterDeviceChange() }
        }
    }

    // MARK: - Public

    /// Turns the wake word on or off to match Settings.
    func syncWithSettings() {
        if wakeEnabled {
            if phase == .off { Task { await startWaiting() } }
        } else if phase == .waiting {
            stopListening()
            phase = .off
        }
    }

    /// Skip the wake word: start hearing a request right now (menu item, mic button).
    func listenNow() {
        guard phase != .hearing else { return }
        if phase == .speaking { phase = .off }
        Speaker.shared.stop()
        Task {
            guard await ensurePermissions() else { return }
            beginHearing(fresh: true)
        }
    }

    /// Typed messages skip the mic entirely.
    func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, phase != .thinking else { return }
        if phase == .speaking { phase = .off }
        Speaker.shared.stop()
        stopListening()
        Task { await ask(t, spoken: false) }
    }

    func stopSpeaking() {
        guard phase == .speaking else { return }
        Speaker.shared.stop()
        backToWaiting()
    }

    func clearChat() { lines.removeAll() }

    /// For --render-preview only.
    func loadPreview(phase: VoicePhase, live: String = "") {
        lines = [ChatLine(fromUser: true, text: "What should I tackle first this morning?"),
                 ChatLine(fromUser: false, text: "Start with the Q3 budget draft: it's overdue and your 1:1 with Maya is at 10:30. Knock that out and the rest of your day gets a lot lighter.")]
        self.phase = phase
        self.live = live
    }

    /// Wake after sleep / unlock: the audio route may have changed underneath us.
    func resume() {
        guard wakeEnabled, phase == .waiting || phase == .off else { return }
        stopListening()
        phase = .off
        Task { await startWaiting() }
    }

    // MARK: - Listening

    private func ensurePermissions() async -> Bool {
        guard let recognizer, recognizer.isAvailable else {
            problem = "Speech recognition isn't available on this Mac right now."; return false
        }
        guard recognizer.supportsOnDeviceRecognition else {
            problem = "On-device speech isn't available, so Kaya won't listen (she never streams your mic off the Mac)."
            return false
        }
        let speech: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard speech == .authorized else {
            problem = "Kaya needs Speech Recognition permission (System Settings → Privacy & Security)."; return false
        }
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        guard mic else {
            problem = "Kaya needs Microphone permission (System Settings → Privacy & Security)."; return false
        }
        problem = nil
        return true
    }

    private func startWaiting() async {
        guard wakeEnabled else { return }
        guard await ensurePermissions() else { phase = .off; return }
        guard phase == .off, wakeEnabled else { return }   // something else took the mic meanwhile
        guard startEngine() else { phase = .off; return }
        phase = .waiting
        live = ""
        startTask()
        startTicker()
    }

    private func startEngine() -> Bool {
        if engine.isRunning { return true }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            problem = "No microphone found."; return false
        }
        if tapInstalled { input.removeTap(onBus: 0) }
        let box = self.box
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buf, _ in box.append(buf) }
        tapInstalled = true
        engine.prepare()
        do { try engine.start() } catch {
            problem = "Couldn't open the microphone: \(error.localizedDescription)"; return false
        }
        return true
    }

    private func startTask(preroll: Bool = false) {
        task?.cancel()
        generation += 1
        let gen = generation
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = true
        req.contextualStrings = ["Kaya", "Hey Kaya", "Okay Kaya"]
        req.addsPunctuation = false
        box.set(req, preroll: preroll)
        taskStarted = Date()
        task = recognizer?.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            // macOS fills in metadata when it closes an utterance after a pause; on-device recognition
            // then often starts the next transcript from scratch (see updateCommand).
            let segmentEnded = result?.speechRecognitionMetadata != nil
            let failed = error != nil
            Task { @MainActor in
                self?.handle(gen: gen, text: text, final: final, segmentEnded: segmentEnded, failed: failed)
            }
        }
    }

    private func stopListening() {
        ticker?.invalidate(); ticker = nil
        generation += 1
        task?.cancel(); task = nil
        box.set(nil)
        if engine.isRunning { engine.stop() }
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        box.clearRecent()
        live = ""
    }

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func handle(gen: Int, text: String?, final: Bool, segmentEnded: Bool, failed: Bool) {
        guard gen == generation else { return }
        switch phase {
        case .waiting:
            if let text, Self.wake.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                beginHearing(fresh: false, transcript: text, segmentEnded: segmentEnded)
            } else if final || failed {
                // The recogniser ends a task after a pause or its time limit: just start another.
                startTask()
            }
        case .hearing:
            if let text { updateCommand(from: text, segmentEnded: segmentEnded) }
            if final || failed { finishHearing() }
        default:
            break
        }
    }

    private func beginHearing(fresh: Bool, transcript: String = "", segmentEnded: Bool = false) {
        if fresh {
            guard startEngine() else { return }
            startTask(preroll: true)
            startTicker()
        }
        phase = .hearing
        heardAt = Date()
        lastChange = Date()
        command = ""
        carried = ""
        carriedBefore = ""
        segmentEndRaw = nil
        live = ""
        NSSound(named: "Tink")?.play()
        onWake()
        if !transcript.isEmpty { updateCommand(from: transcript, segmentEnded: segmentEnded) }
    }

    /// Turns the recogniser's running transcript into the request.
    ///
    /// Two things used to eat the start of what you said:
    /// - The command was cut out of the transcript at a fixed character offset (where "Hey Kaya" ended).
    ///   But after a pause — like the one you naturally leave for the chime — on-device recognition
    ///   restarts the transcript with only the new words, so that offset landed in the middle of your
    ///   first word or past it. Now the wake phrase is found again in each transcript, and a transcript
    ///   without it is all request.
    /// - The same reset after a pause mid-request dropped everything before the pause. Now the words so
    ///   far are carried over whenever macOS marks the end of an utterance, unless the next transcript
    ///   turns out to still contain them.
    private func updateCommand(from text: String, segmentEnded: Bool = false) {
        if let prev = segmentEndRaw {
            segmentEndRaw = nil
            // Older/newer macOS versions keep the earlier words in the transcript: don't count them twice.
            if Self.squash(text).hasPrefix(Self.squash(prev)) { carried = carriedBefore }
        }
        let cmd = Self.join(carried, Self.request(in: text))
        if segmentEnded {
            carriedBefore = carried
            carried = cmd
            segmentEndRaw = text
        }
        if cmd != command {
            command = cmd
            live = cmd
            lastChange = Date()
        }
    }

    /// The part of a transcript after the last "Hey Kaya" (all of it if there is none).
    private static func request(in text: String) -> String {
        let ns = text as NSString
        let tail: String
        if let m = wake.matches(in: text, range: NSRange(location: 0, length: ns.length)).last {
            tail = ns.substring(from: m.range.location + m.range.length)
        } else {
            tail = text
        }
        return tail.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private static func join(_ a: String, _ b: String) -> String {
        a.isEmpty ? b : b.isEmpty ? a : a + " " + b
    }

    private static func squash(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func tick() {
        let now = Date()
        switch phase {
        case .waiting:
            // Keep transcripts short so matching stays cheap and the recogniser stays fresh.
            if now.timeIntervalSince(taskStarted) > 50 { startTask() }
        case .hearing:
            if !command.isEmpty, now.timeIntervalSince(lastChange) > 1.4 { finishHearing() }
            else if command.isEmpty, now.timeIntervalSince(heardAt) > 7 {
                NSSound(named: "Pop")?.play()
                backToWaiting()
            }
        default:
            break
        }
    }

    private func finishHearing() {
        guard phase == .hearing else { return }
        let said = command
        stopListening()
        if said.isEmpty { backToWaiting(); return }
        Task { await ask(said, spoken: true) }
    }

    private func backToWaiting() {
        stopListening()
        phase = .off
        if wakeEnabled { Task { await startWaiting() } }
    }

    private func restartAfterDeviceChange() {
        guard phase == .waiting || phase == .hearing else { return }
        stopListening()
        phase = .off
        if wakeEnabled { Task { await startWaiting() } }
    }

    // MARK: - Asking the brain

    private func ask(_ said: String, spoken: Bool) async {
        lines.append(ChatLine(fromUser: true, text: said))
        trim()
        phase = .thinking
        live = ""
        // Simple task requests (add, check, complete) are handled on-device; everything else goes to the brain picked in Settings.
        // Weather and task actions stay on this Mac (fast, with real data). Simple questions do too only when
        // Apple's model is the brain; any smarter brain gets the conversation.
        let memory = BrainMemory.shared
        let previous = memory.data.turns.last { $0.role == "user" }
            .flatMap { Date().timeIntervalSince($0.at) < 600 ? $0.text : nil }
        if let handled = await local.handle(said, previous: previous,
                                            quickAnswers: BrainKind.current == .apple, store: store) {
            lines.append(ChatLine(fromUser: false, text: handled.text, isError: handled.isError))
            // One memory for everything, so the brain sees what Kaya answered herself.
            if !handled.isError {
                memory.record(user: said, reply: handled.text)
                Task { await memory.maintain() }
            }
            trim()
            if handled.isError { NSSound(named: "Basso")?.play() } else { store?.hop() }
            if speakReplies { speak(handled.text) } else { backToWaiting() }
            return
        }
        claudeSignInNeeded = false
        do {
            let brain = BrainKind.current
            let raw: String
            if brain.isCloud {
                raw = try await CloudBrain.ask(brain, system: cloudSystem(), history: BrainMemory.shared.recent,
                                               user: cloudMessage(for: said, spoken: spoken))
            } else {
                raw = try await Hermes.ask(prompt(for: said, spoken: spoken))
            }
            let (text, adds) = KayaActions.extract(from: raw)
            let app = store?.taskAppName ?? "your task app"
            var reply = Hermes.plain(text)
            var problem: String?
            if !adds.isEmpty {
                if let store { problem = await store.addTasks(adds) }
                else { problem = "I couldn't reach your task app to add that." }
                if reply.isEmpty && problem == nil {
                    reply = adds.count == 1 ? "Added “\(adds[0].title)” to \(app)." : "Added \(adds.count) tasks to \(app)."
                }
            } else if KayaActions.looksLikeAddRequest(said) {
                problem = "Heads up: nothing was added to \(app). Try asking me again."
            }
            if !reply.isEmpty { lines.append(ChatLine(fromUser: false, text: reply)) }
            if let problem { lines.append(ChatLine(fromUser: false, text: problem, isError: true)) }
            if !reply.isEmpty {
                BrainMemory.shared.record(user: said, reply: reply)
                Task { await BrainMemory.shared.maintain() }
            }
            trim()
            store?.hop()
            let spokenText = problem.map { reply + " " + $0 } ?? reply
            if speakReplies { speak(spokenText) } else { backToWaiting() }
        } catch {
            if let e = error as? ClaudeCodeBrain.Failure, e == .notSignedIn || e == .notAPlan {
                claudeSignInNeeded = true
                ClaudeCodeSignIn.shared.signInNeeded()
            }
            lines.append(ChatLine(fromUser: false, text: error.localizedDescription, isError: true))
            trim()
            NSSound(named: "Basso")?.play()
            backToWaiting()
        }
    }

    private func trim() { if lines.count > 12 { lines.removeFirst(lines.count - 12) } }

    /// Hermes keeps its own memory, so everything goes in one message.
    private func prompt(for said: String, spoken: Bool) -> String {
        """
        [\(PetCharacter.current.persona) \(howToReply(spoken)) \
        \(KayaActions.instructions(app: store?.taskAppName ?? "task app")) \
        Context — \(contextLine())]

        \(said)
        """
    }

    /// Cloud brains: the steady part (character, task rules, memory) is the system prompt…
    private func cloudSystem() -> String {
        var s = PetCharacter.current.persona + "\n\n" + KayaActions.instructions(app: store?.taskAppName ?? "task app")
        let memory = BrainMemory.shared.promptSection
        if !memory.isEmpty { s += "\n\n" + memory }
        return s
    }

    /// …and what changes each time (time, today's tasks, how to reply) rides along with the message.
    private func cloudMessage(for said: String, spoken: Bool) -> String {
        "[\(howToReply(spoken)) Context — \(contextLine())]\n\n\(said)"
    }

    private func howToReply(_ spoken: Bool) -> String {
        spoken
            ? "They said this out loud, so reply in one to three short sentences that sound natural spoken aloud: no markdown, lists, emoji or URLs."
            : "They typed this in the chat bubble. Keep it brief and plain text, no markdown."
    }

    private func contextLine() -> String {
        var ctx: [String] = []
        ctx.append("Now: \(Date().formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute())), " +
                   "time zone \(TimeZone.current.identifier).")
        if let s = store {
            let fmt: ([KTask]) -> String = { $0.prefix(8).map(\.title).joined(separator: "; ") }
            if !s.openOverdue.isEmpty { ctx.append("Overdue \(s.taskAppName) tasks: \(fmt(s.openOverdue)).") }
            if !s.openToday.isEmpty { ctx.append("Due today: \(fmt(s.openToday)).") }
            let ev = s.upcomingEvents.prefix(6).map { $0.isAllDay ? "\($0.title) (all day)" : "\(Fmt.time($0.start)) \($0.title)" }
            if !ev.isEmpty { ctx.append("Calendar today: \(ev.joined(separator: "; ")).") }
        }
        return ctx.joined(separator: " ")
    }

    // MARK: - Speaking

    private func speak(_ text: String) {
        phase = .speaking
        Speaker.shared.speak(text) { [weak self] in
            if self?.phase == .speaking { self?.backToWaiting() }
        }
    }
}

/// Which system voice Kaya speaks with. Chosen in Settings ("voiceID"); otherwise the best English voice installed.
enum KayaVoice {
    static let sample = "Hi! I'm Kaya. Two things are due today, and your first meeting is at ten."

    /// English voices worth offering: no novelty voices, best quality first, then by name.
    static var choices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en")
                && !$0.identifier.contains("speech.synthesis") && !$0.identifier.contains("eloquence") }
            .sorted { a, b in
                if rank(a) != rank(b) { return rank(a) > rank(b) }
                if a.name != b.name { return a.name < b.name }
                return a.language < b.language
            }
    }

    static func rank(_ v: AVSpeechSynthesisVoice) -> Int {
        v.quality == .premium ? 2 : v.quality == .enhanced ? 1 : 0
    }

    static func label(_ v: AVSpeechSynthesisVoice) -> String {
        let q = v.quality == .premium ? " · Premium" : v.quality == .enhanced ? " · Enhanced" : ""
        let region = Locale.current.localizedString(forRegionCode: String(v.language.split(separator: "-").last ?? "")) ?? v.language
        return "\(v.name) (\(region))\(q)"
    }

    static var automatic: AVSpeechSynthesisVoice? {
        let liked = ["Zoe", "Ava", "Allison", "Samantha", "Serena", "Kate", "Susan"]
        func score(_ v: AVSpeechSynthesisVoice) -> Int {
            rank(v) * 100 + (liked.firstIndex { v.name.hasPrefix($0) }.map { 50 - $0 } ?? 0)
                + (v.language == "en-US" ? 5 : 0)
        }
        return choices.max { score($0) < score($1) } ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    static var current: AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: "voiceID"), !id.isEmpty,
           let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return automatic
    }

    static func utterance(_ text: String, voice: AVSpeechSynthesisVoice? = current) -> AVSpeechUtterance {
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 1.02
        u.pitchMultiplier = 1.12
        return u
    }
}
