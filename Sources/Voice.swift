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
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); request = r; lock.unlock() }
    func append(_ b: AVAudioPCMBuffer) { lock.lock(); request?.append(b); lock.unlock() }
}

/// Wake word ("Hey Kaya") → capture what follows → ask Hermes → show + speak the reply.
/// Recognition runs on-device only: nothing you say leaves the Mac until it is sent to Hermes.
@MainActor
final class VoiceController: NSObject, ObservableObject {
    @Published private(set) var phase: VoicePhase = .off
    @Published private(set) var live = ""          // what Kaya is hearing right now
    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var problem: String?   // why the wake word isn't running, if it isn't

    weak var store: BriefingStore?
    var onWake: () -> Void = {}

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private var task: SFSpeechRecognitionTask?
    private var generation = 0
    private var taskStarted = Date()
    private var wakeEnd = 0                 // UTF-16 offset in the transcript where the command starts
    private var heardAt = Date()
    private var lastChange = Date()
    private var command = ""
    private var ticker: Timer?
    private var tapInstalled = false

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

    private func startTask() {
        task?.cancel()
        generation += 1
        let gen = generation
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = true
        req.contextualStrings = ["Kaya", "Hey Kaya", "Okay Kaya"]
        req.addsPunctuation = false
        box.set(req)
        taskStarted = Date()
        task = recognizer?.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in self?.handle(gen: gen, text: text, final: final, failed: failed) }
        }
    }

    private func stopListening() {
        ticker?.invalidate(); ticker = nil
        generation += 1
        task?.cancel(); task = nil
        box.set(nil)
        if engine.isRunning { engine.stop() }
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
        live = ""
    }

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func handle(gen: Int, text: String?, final: Bool, failed: Bool) {
        guard gen == generation else { return }
        switch phase {
        case .waiting:
            if let text, let m = Self.wake.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
                wakeEnd = m.range.location + m.range.length
                beginHearing(fresh: false, transcript: text)
            } else if final || failed {
                // The recogniser ends a task after a pause or its time limit: just start another.
                startTask()
            }
        case .hearing:
            if let text { updateCommand(from: text) }
            if final || failed { finishHearing() }
        default:
            break
        }
    }

    private func beginHearing(fresh: Bool, transcript: String = "") {
        if fresh {
            guard startEngine() else { return }
            wakeEnd = 0
            startTask()
            startTicker()
        }
        phase = .hearing
        heardAt = Date()
        lastChange = Date()
        command = ""
        live = ""
        NSSound(named: "Tink")?.play()
        onWake()
        if !transcript.isEmpty { updateCommand(from: transcript) }
    }

    private func updateCommand(from text: String) {
        let ns = text as NSString
        let tail = wakeEnd <= ns.length ? ns.substring(from: wakeEnd) : ""
        let cmd = tail.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        if cmd != command {
            command = cmd
            live = cmd
            lastChange = Date()
        }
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

    // MARK: - Hermes

    private func ask(_ said: String, spoken: Bool) async {
        lines.append(ChatLine(fromUser: true, text: said))
        trim()
        phase = .thinking
        live = ""
        do {
            let raw = try await Hermes.ask(prompt(for: said, spoken: spoken))
            let (text, adds) = KayaActions.extract(from: raw)
            var reply = Hermes.plain(text)
            var problem: String?
            if !adds.isEmpty {
                if let store { problem = await store.addTasks(adds) }
                else { problem = "I couldn't reach TickTick to add that." }
                if reply.isEmpty {
                    reply = adds.count == 1 ? "Added “\(adds[0].title)” to TickTick." : "Added \(adds.count) tasks to TickTick."
                }
            } else if KayaActions.looksLikeAddRequest(said) {
                problem = "Heads up: nothing was added to TickTick. Try asking me again."
            }
            lines.append(ChatLine(fromUser: false, text: reply))
            if let problem { lines.append(ChatLine(fromUser: false, text: problem, isError: true)) }
            trim()
            store?.hop()
            let spokenText = problem.map { reply + " " + $0 } ?? reply
            if speakReplies { speak(spokenText) } else { backToWaiting() }
        } catch {
            lines.append(ChatLine(fromUser: false, text: error.localizedDescription, isError: true))
            trim()
            NSSound(named: "Basso")?.play()
            backToWaiting()
        }
    }

    private func trim() { if lines.count > 12 { lines.removeFirst(lines.count - 12) } }

    private func prompt(for said: String, spoken: Bool) -> String {
        var ctx: [String] = []
        ctx.append("Now: \(Date().formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute())).")
        if let s = store {
            let fmt: ([KTask]) -> String = { $0.prefix(8).map(\.title).joined(separator: "; ") }
            if !s.openOverdue.isEmpty { ctx.append("Overdue TickTick tasks: \(fmt(s.openOverdue)).") }
            if !s.openToday.isEmpty { ctx.append("Due today: \(fmt(s.openToday)).") }
            let ev = s.upcomingEvents.prefix(6).map { $0.isAllDay ? "\($0.title) (all day)" : "\(Fmt.time($0.start)) \($0.title)" }
            if !ev.isEmpty { ctx.append("Calendar today: \(ev.joined(separator: "; ")).") }
        }
        let how = spoken
            ? "They said this out loud, so reply in one to three short, warm sentences that sound natural spoken aloud: no markdown, lists, emoji or URLs."
            : "They typed this in Kaya's chat bubble. Keep it brief and plain text, no markdown."
        return """
        [You're answering through Kaya, the user's little desktop-pet assistant on their Mac. \(how) \
        \(KayaActions.instructions) \
        Context — \(ctx.joined(separator: " "))]

        \(said)
        """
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
