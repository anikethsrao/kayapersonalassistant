import AppKit
import AVFoundation

/// Kokoro voices Kaya can use (on-device, via the helper in ~/Library/Application Support/Kaya/kokoro).
enum KokoroVoices {
    static let all: [(id: String, label: String)] = [
        ("af_bella", "Bella · bright"), ("af_heart", "Heart · warm"), ("af_nicole", "Nicole · soft"),
        ("af_sky", "Sky · light"), ("af_kore", "Kore · clear"), ("bf_emma", "Emma · British"),
    ]
    static let defaultID = "kokoro:af_bella"
}

/// Runs the Kokoro helper (a small Python process) and keeps it warm so each line takes well under a second.
final class KokoroEngine: @unchecked Sendable {
    static let shared = KokoroEngine()

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kaya/kokoro", isDirectory: true)
    }
    private static var python: URL { folder.appendingPathComponent("venv/bin/python") }
    private static var model: URL { folder.appendingPathComponent("kokoro-v1.0.onnx") }
    private static var voices: URL { folder.appendingPathComponent("voices-v1.0.bin") }
    private static var script: URL? { Bundle.main.url(forResource: "kokoro_server", withExtension: "py") }

    static var isInstalled: Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: python.path) && fm.fileExists(atPath: model.path)
            && fm.fileExists(atPath: voices.path) && script != nil
    }

    private let queue = DispatchQueue(label: "kaya.kokoro")   // one request at a time
    private var proc: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var pending = Data()
    private var counter = 0

    enum Failure: Error { case notInstalled, crashed, failed(String) }

    /// Starts the helper in the background so the first reply doesn't wait for the model to load.
    func warmUp() { queue.async { try? self.ensureRunning() } }

    func synthesize(_ text: String, voice: String, speed: Double = 1.0) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            queue.async {
                do { cont.resume(returning: try self.run(text, voice: voice, speed: speed)) }
                catch { cont.resume(throwing: error) }
            }
        }
    }

    private func run(_ text: String, voice: String, speed: Double) throws -> URL {
        try ensureRunning()
        counter += 1
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("kaya-say-\(counter % 8).wav")
        let req: [String: Any] = ["text": text, "voice": voice, "speed": speed, "out": out.path]
        var line = try JSONSerialization.data(withJSONObject: req)
        line.append(0x0A)
        do { try input?.write(contentsOf: line) } catch { stop(); throw Failure.crashed }
        guard let reply = readLine(), let obj = try? JSONSerialization.jsonObject(with: reply) as? [String: Any] else {
            stop(); throw Failure.crashed
        }
        if obj["ok"] as? Bool == true { return out }
        throw Failure.failed(obj["error"] as? String ?? "")
    }

    private func ensureRunning() throws {
        if let p = proc, p.isRunning { return }
        guard Self.isInstalled, let script = Self.script else { throw Failure.notInstalled }
        let p = Process()
        p.executableURL = Self.python
        p.arguments = ["-I", script.path, Self.model.path, Self.voices.path]
        let i = Pipe(), o = Pipe()
        p.standardInput = i
        p.standardOutput = o
        p.standardError = FileHandle.nullDevice
        try p.run()
        proc = p; input = i.fileHandleForWriting; output = o.fileHandleForReading
        pending = Data()
        guard let ready = readLine(), String(decoding: ready, as: UTF8.self).contains("ready") else {
            stop(); throw Failure.crashed
        }
    }

    /// Blocking read of one line from the helper (we're on our own serial queue).
    private func readLine() -> Data? {
        while true {
            if let nl = pending.firstIndex(of: 0x0A) {
                let line = pending[pending.startIndex..<nl]
                pending.removeSubrange(pending.startIndex...nl)
                return Data(line)
            }
            // availableData returns as soon as anything arrives (read(upToCount:) waits for the full count).
            guard let chunk = output?.availableData, !chunk.isEmpty else { return nil }
            pending.append(chunk)
        }
    }

    func stop() {
        proc?.terminate()
        proc = nil; input = nil; output = nil
    }
}

/// Speaks text in Kaya's chosen voice: a Kokoro voice ("kokoro:af_bella") or an Apple voice identifier.
/// Kokoro lines are made sentence by sentence, so she starts talking while the rest is still being made.
@MainActor
final class Speaker: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()

    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var playDone: CheckedContinuation<Void, Never>?
    private var job: Task<Void, Never>?
    private var appleDone: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    nonisolated static var currentID: String {
        let id = UserDefaults.standard.string(forKey: "voiceID") ?? ""
        return id.isEmpty ? KokoroVoices.defaultID : id
    }

    /// Calls `done` once speaking finishes or is stopped.
    func speak(_ text: String, voiceID: String = Speaker.currentID, done: @escaping () -> Void = {}) {
        stop()
        if voiceID.hasPrefix("kokoro:"), KokoroEngine.isInstalled {
            let voice = String(voiceID.dropFirst("kokoro:".count))
            job = Task { [weak self] in
                let ok = await self?.speakKokoro(text, voice: voice) ?? true
                guard let self, !Task.isCancelled else { return }
                if ok { done() } else { self.speakApple(text, voiceID: "", done: done) }
            }
        } else {
            speakApple(text, voiceID: voiceID.hasPrefix("kokoro:") ? "" : voiceID, done: done)
        }
    }

    func stop() {
        job?.cancel(); job = nil
        player?.stop(); player = nil
        playDone?.resume(); playDone = nil
        if synth.isSpeaking {
            let d = appleDone
            appleDone = nil
            synth.stopSpeaking(at: .immediate)
            d?()
        }
    }

    /// Returns false if Kokoro failed before saying anything (caller falls back to an Apple voice).
    private func speakKokoro(_ text: String, voice: String) async -> Bool {
        let parts = Self.sentences(text)
        guard !parts.isEmpty else { return true }
        let engine = KokoroEngine.shared
        var next: Task<URL?, Never>? = Task.detached { try? await engine.synthesize(parts[0], voice: voice) }
        var spoke = false
        for i in parts.indices {
            guard let url = await next?.value else { return spoke }
            if Task.isCancelled { return true }
            next = i + 1 < parts.count
                ? Task.detached { try? await engine.synthesize(parts[i + 1], voice: voice) } : nil
            await play(url)
            spoke = true
            if Task.isCancelled { return true }
        }
        return true
    }

    private func play(_ url: URL) async {
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        player = p
        p.delegate = self
        await withCheckedContinuation { c in
            playDone = c
            if !p.play() { playDone = nil; c.resume() }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) {
        Task { @MainActor in self.playDone?.resume(); self.playDone = nil }
    }

    private func speakApple(_ text: String, voiceID: String, done: @escaping () -> Void) {
        let v = (voiceID.isEmpty || voiceID == "apple") ? KayaVoice.automatic : AVSpeechSynthesisVoice(identifier: voiceID)
        appleDone = done
        synth.speak(KayaVoice.utterance(text, voice: v))
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in let d = self.appleDone; self.appleDone = nil; d?() }
    }

    /// Splits a reply into sentences, merging tiny fragments so playback doesn't stutter.
    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in
            guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
            if let last = out.last, last.count < 25 { out[out.count - 1] = last + " " + s } else { out.append(s) }
        }
        return out
    }
}
