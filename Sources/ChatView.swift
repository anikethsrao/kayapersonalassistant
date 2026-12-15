import SwiftUI

/// The bubble's chat face: your words, the brain's answers (in Kaya's voice), and a little input row.
struct ChatPanel: View {
    @ObservedObject var voice: VoiceController
    @ObservedObject var store: BriefingStore
    @ObservedObject var layout: BubbleLayout
    var actions: BubbleActions
    @State private var draft = ""
    @AppStorage("voiceWake") private var wakeOn = true
    @AppStorage(BrainKind.storageKey) private var brainID = BrainKind.hermes.rawValue
    private var brainName: String { (BrainKind(rawValue: brainID) ?? .hermes).label }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if voice.lines.isEmpty && voice.phase != .hearing {
                Text(wakeOn ? "Say “Hey Kaya” and ask me anything. \(brainName) does the thinking, I do the talking. You can type too."
                            : "Ask me anything: \(brainName) does the thinking, I do the talking. Tap the mic or type below.")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundColor(K.ink)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !voice.lines.isEmpty {
                CappedScroll(layout: layout, follow: voice.lines.last?.id) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(voice.lines.suffix(6)) { line in ChatBubbleRow(line: line).id(line.id) }
                    }
                }
            }
            if voice.claudeSignInNeeded, voice.phase != .thinking, brainID == BrainKind.claudeCode.rawValue {
                ClaudeCodeSignInView(inChat: true)
            }
            status
            if let p = voice.problem {
                Label(p, systemImage: "mic.slash")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundColor(K.coral)
                    .fixedSize(horizontal: false, vertical: true)
            }
            input
        }
    }

    private var title: String {
        switch voice.phase {
        case .hearing: return "I'm listening…"
        case .thinking: return "Let me check…"
        case .speaking: return "Here's the scoop"
        default: return "What's up\(store.firstName.isEmpty ? "" : ", \(store.firstName)")?"
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Kaya × \(brainName)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .textCase(.uppercase)
                    .foregroundColor(K.fur)
                Text(title)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundColor(K.ink)
            }
            Spacer()
            IconButton(symbol: "checklist") { store.chatMode = false }
            IconButton(symbol: "xmark", action: actions.dismiss)
        }
    }

    @ViewBuilder private var status: some View {
        switch voice.phase {
        case .hearing:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                PulseDots(tint: K.coral)
                Text(voice.live.isEmpty ? "Go ahead…" : voice.live)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .italic()
                    .foregroundColor(K.ink.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .thinking:
            HStack(spacing: 8) {
                PulseDots(tint: K.teal)
                Text("Thinking…")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(K.ink.opacity(0.55))
            }
        case .speaking:
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11, weight: .bold)).foregroundColor(K.fur)
                Text("Speaking").font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundColor(K.ink.opacity(0.55))
                Spacer()
                Button("Hush") { voice.stopSpeaking() }.buttonStyle(InkButtonStyle(filled: false))
            }
        default:
            EmptyView()
        }
    }

    private var input: some View {
        HStack(spacing: 8) {
            TextField("Ask Kaya…", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(K.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.7)))
                .overlay(Capsule().strokeBorder(K.ink.opacity(0.35), lineWidth: 1.2))
                .onSubmit(sendDraft)
                .disabled(voice.phase == .thinking)
            Button(action: { voice.listenNow() }) {
                Image(systemName: voice.phase == .hearing ? "waveform" : "mic.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(K.paper)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(voice.phase == .hearing ? K.coral : K.ink))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Talk to Kaya")
        }
    }

    private func sendDraft() {
        let t = draft
        draft = ""
        voice.send(t)
    }
}

struct ChatBubbleRow: View {
    let line: ChatLine
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if line.fromUser { Spacer(minLength: 46) }
            Text(line.text)
                .font(.system(size: 13, weight: line.fromUser ? .semibold : .medium, design: .rounded))
                .foregroundColor(line.fromUser ? K.paper : (line.isError ? K.coral : K.ink))
                .lineSpacing(1.5)
                .lineLimit(14)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 11)
                .padding(.vertical, 7.5)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(line.fromUser ? K.ink : (line.isError ? K.coral.opacity(0.1) : K.cream))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(line.fromUser ? Color.clear : K.ink.opacity(0.12), lineWidth: 1)
                )
            if !line.fromUser { Spacer(minLength: 30) }
        }
    }
}

struct PulseDots: View {
    var tint: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3.5) {
                ForEach(0..<3) { i in
                    let s = 0.55 + 0.45 * max(0, sin((t * 5.5) - Double(i) * 0.8))
                    Circle().fill(tint).frame(width: 6, height: 6).scaleEffect(s).opacity(0.4 + 0.6 * s)
                }
            }
        }
        .frame(width: 26, height: 10)
    }
}
