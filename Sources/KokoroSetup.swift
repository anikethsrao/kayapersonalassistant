import Foundation
import SwiftUI

/// Sets up Kokoro on a Mac that doesn't have it, by running the copy of setup-kokoro.sh inside Kaya.app.
/// The script fetches its own Python when the Mac has none, so people only have to click Download.
@MainActor
final class KokoroInstaller: ObservableObject {
    static let shared = KokoroInstaller()

    enum Phase: Equatable { case idle, running, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var step = ""
    /// How far the current download has got (nil while a step has no download to measure).
    @Published private(set) var fraction: Double?
    @Published private(set) var installed = KokoroEngine.isInstalled
    /// Set when you click Later in the bubble: she stops offering there (Settings still can).
    @Published var offerDismissed = UserDefaults.standard.bool(forKey: "kokoroOfferDismissed") {
        didSet { UserDefaults.standard.set(offerDismissed, forKey: "kokoroOfferDismissed") }
    }

    var running: Bool { phase == .running }
    /// Whether the bubble should show the download offer (or its progress).
    var showOffer: Bool { !installed && (!offerDismissed || phase != .idle) }

    private var proc: Process?
    private var outBuffer = ""
    private var errLines: [String] = []
    private var watch: (path: String, bytes: Double)?
    private var timer: Timer?

    func refresh() { installed = KokoroEngine.isInstalled }

    func start() {
        guard !running else { return }
        guard let script = Bundle.main.url(forResource: "setup-kokoro", withExtension: "sh") else {
            phase = .failed("This copy of Kaya is missing its voice setup file.")
            return
        }
        phase = .running
        step = "Getting ready…"
        fraction = nil
        watch = nil
        outBuffer = ""
        errLines = []

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { h.readabilityHandler = nil; return }
            let s = String(decoding: d, as: UTF8.self)
            Task { @MainActor in KokoroInstaller.shared.consume(s) }
        }
        err.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { h.readabilityHandler = nil; return }
            let s = String(decoding: d, as: UTF8.self)
            Task { @MainActor in KokoroInstaller.shared.noteError(s) }
        }
        p.terminationHandler = { p in
            let status = p.terminationStatus
            // Let the last output lines arrive before deciding how it went.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                Task { @MainActor in KokoroInstaller.shared.finish(status: status) }
            }
        }
        do {
            try p.run()
            proc = p
        } catch {
            phase = .failed("I couldn't start the setup (\(error.localizedDescription)).")
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task { @MainActor in KokoroInstaller.shared.measure() }
        }
    }

    func stop() {
        proc?.terminate()
    }

    private func consume(_ text: String) {
        outBuffer += text
        while let nl = outBuffer.firstIndex(of: "\n") {
            let line = String(outBuffer[..<nl])
            outBuffer.removeSubrange(...nl)
            if line.hasPrefix("@step ") {
                step = String(line.dropFirst(6))
                fraction = nil
                watch = nil
            } else if line.hasPrefix("@file ") {
                // "@file <bytes> <path>" (the path may contain spaces)
                let rest = line.dropFirst(6)
                if let sp = rest.firstIndex(of: " "), let bytes = Double(rest[..<sp]), bytes > 0 {
                    watch = (String(rest[rest.index(after: sp)...]), bytes)
                    fraction = 0
                }
            }
        }
    }

    private func noteError(_ text: String) {
        errLines += text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if errLines.count > 20 { errLines.removeFirst(errLines.count - 20) }
    }

    private func measure() {
        guard let w = watch,
              let size = (try? FileManager.default.attributesOfItem(atPath: w.path))?[.size] as? NSNumber else { return }
        fraction = min(1, size.doubleValue / w.bytes)
    }

    private func finish(status: Int32) {
        timer?.invalidate()
        timer = nil
        proc = nil
        watch = nil
        fraction = nil
        refresh()
        if status == 0 && installed {
            phase = .idle
            KokoroEngine.shared.warmUp()
        } else {
            let why = errLines.last(where: { !$0.hasPrefix("WARNING") }) ?? "the setup stopped (code \(status))."
            phase = .failed(why.count > 160 ? String(why.prefix(160)) + "…" : why)
        }
    }
}

/// Progress bar plus the current step, shared by the bubble and Settings.
struct KokoroProgressView: View {
    @ObservedObject var kokoro: KokoroInstaller

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let f = kokoro.fraction {
                ProgressView(value: f).progressViewStyle(.linear).tint(K.fur)
            } else {
                ProgressView().progressViewStyle(.linear).tint(K.fur)
            }
            HStack {
                Text(kokoro.step)
                Spacer()
                if let f = kokoro.fraction { Text("\(Int(f * 100))%").monospacedDigit() }
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
        }
    }
}

/// The offer in Kaya's bubble on a Mac without Kokoro: "Want my real voice?" with Download / Later.
struct KokoroOfferCallout: View {
    @ObservedObject var kokoro = KokoroInstaller.shared

    var body: some View {
        if kokoro.showOffer {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(K.fur)
                    Text(message)
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundColor(K.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                if kokoro.running {
                    KokoroProgressView(kokoro: kokoro)
                } else {
                    HStack {
                        Spacer()
                        Button("Later") { kokoro.offerDismissed = true }
                            .buttonStyle(InkButtonStyle(filled: false))
                        Button(isFailed ? "Try again" : "Download") { kokoro.start() }
                            .buttonStyle(InkButtonStyle(filled: true))
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 12).fill(K.fur.opacity(0.1)))
        }
    }

    private var isFailed: Bool { if case .failed = kokoro.phase { return true } else { return false } }

    private var message: String {
        switch kokoro.phase {
        case .running: return "Setting up my real voice. I'll keep using this one until it's ready."
        case .failed(let why): return "I couldn't finish setting up my voice: \(why)"
        case .idle: return "Want my real voice? It's a one-time download of about 400 MB."
        }
    }
}

/// Settings → Voice: whether Kokoro is installed, with an Install button and progress when it isn't.
struct KokoroSettingsRow: View {
    @ObservedObject var kokoro = KokoroInstaller.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if kokoro.installed {
                Label("Kokoro voices are installed on this Mac.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(K.teal)
            } else if kokoro.running {
                KokoroProgressView(kokoro: kokoro)
            } else {
                if case .failed(let why) = kokoro.phase {
                    Text("Setup didn't finish: \(why)")
                        .foregroundStyle(K.coral).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Kokoro voices aren't installed yet, so Kaya uses an Apple voice.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Button("Install Kokoro voices (about 400 MB)") { kokoro.start() }
            }
        }
        .font(.caption)
        .onAppear { kokoro.refresh() }
    }
}
