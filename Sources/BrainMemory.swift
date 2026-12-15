import Foundation

/// What Kaya remembers for the brains other than Hermes (Apple's model, Claude Code, Claude, Gemini, OpenRouter), kept on this Mac in
/// ~/Library/Application Support/Kaya/memory.json. Claude, Gemini and OpenRouter forget everything
/// between requests, so this goes along with each message:
///   - recent chat: the last `keepTurns` messages, word for word
///   - summary: older chat folded into a few paragraphs, rewritten as it fills so it stays the same size
///   - notes: lasting facts about the user (routines, people, preferences), about a page; viewable in Settings
/// Every chat that reaches a brain is recorded, Hermes included, so switching brains keeps the thread.
@MainActor
final class BrainMemory: ObservableObject {
    static let shared = BrainMemory()

    static let keepTurns = 20          // messages sent word for word
    static let foldAt = 30             // when there are this many, the oldest are folded into the summary
    static let maxNotes = 25
    static let maxNoteLength = 200
    static let maxSummary = 1500       // characters

    struct Stored: Codable {
        var turns: [BrainTurn] = []
        var summary = ""
        var notes: [String] = []
    }

    @Published private(set) var data = Stored()
    private var folding = false

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kaya", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("memory.json")
    }()

    private init() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let d = try? Data(contentsOf: url), let s = try? dec.decode(Stored.self, from: d) {
            data = s
        }
    }

    var recent: [BrainTurn] { Array(data.turns.suffix(Self.keepTurns)) }

    func record(user: String, reply: String) {
        data.turns.append(BrainTurn(role: "user", text: user))
        data.turns.append(BrainTurn(role: "assistant", text: reply))
        save()
    }

    func forgetNote(_ note: String) {
        data.notes.removeAll { $0 == note }
        save()
    }

    func forgetAll() {
        data = Stored()
        save()
    }

    /// The memory part of the instructions sent to a cloud brain.
    var promptSection: String {
        var parts: [String] = []
        if !data.notes.isEmpty {
            parts.append("What you remember about the user:\n" + data.notes.map { "- \($0)" }.joined(separator: "\n"))
        }
        if !data.summary.isEmpty {
            parts.append("Summary of earlier conversations:\n" + data.summary)
        }
        return parts.joined(separator: "\n\n")
    }

    /// Folds the oldest messages into the summary and updates the notes, using the current cloud brain.
    /// Runs in the background after a reply. Without a cloud brain, old messages are just dropped past a limit.
    func maintain() async {
        guard data.turns.count > Self.foldAt, !folding else { return }
        let brain = BrainKind.current
        guard brain.isCloud, CloudBrain.hasKey(brain) else {
            if data.turns.count > Self.foldAt * 2 { data.turns.removeFirst(data.turns.count - Self.foldAt); save() }
            return
        }
        folding = true
        defer { folding = false }
        let old = Array(data.turns.prefix(data.turns.count - Self.keepTurns))
        // Apple's model has a small context, so it gets shortened messages.
        let cap = brain == .apple ? 300 : 4000
        let transcript = old.map { "\($0.role == "user" ? "User" : "Kaya"): \(String($0.text.prefix(cap)))" }.joined(separator: "\n")
        let system = """
        You keep the memory of Kaya, a desktop pet assistant. Reply with only a JSON object, no other text: \
        {"summary": "...", "notes": ["...", "..."]}. \
        "summary": rewrite the earlier summary to also cover the new conversation, in under \(Self.maxSummary) characters. \
        Keep what may matter later (plans, open questions, things promised); drop small talk. \
        "notes": the lasting facts about the user worth remembering for weeks (routines, people and pets, \
        preferences, goals, important dates), at most \(Self.maxNotes), each one short sentence. Keep the existing \
        notes unless the conversation shows they changed; merge duplicates; drop the least useful if over the limit. \
        Never store passwords, keys or other secrets. Tasks themselves live in the task app, so don't copy them.
        """
        let user = """
        Earlier summary:
        \(data.summary.isEmpty ? "(none)" : data.summary)

        Current notes:
        \(data.notes.isEmpty ? "(none)" : data.notes.map { "- \($0)" }.joined(separator: "\n"))

        New conversation to fold in:
        \(transcript)
        """
        do {
            let raw = try await CloudBrain.ask(brain, system: system, history: [], user: user, maxTokens: 3000)
            guard let parsed = Self.parse(raw) else { return }
            // Only drop the messages that were folded; new ones may have arrived meanwhile.
            let folded = old.count
            if data.turns.count >= folded, Array(data.turns.prefix(folded)) == old {
                data.turns.removeFirst(folded)
            }
            data.summary = String(parsed.summary.prefix(Self.maxSummary))
            data.notes = parsed.notes
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { String($0.prefix(Self.maxNoteLength)) }
                .prefix(Self.maxNotes).map { $0 }
            save()
        } catch {
            // Try again after the next reply. Keep the file from growing without limit meanwhile.
            if data.turns.count > Self.foldAt * 2 { data.turns.removeFirst(data.turns.count - Self.foldAt); save() }
        }
    }

    private static func parse(_ raw: String) -> (summary: String, notes: [String])? {
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"), start < end,
              let obj = try? JSONSerialization.jsonObject(with: Data(raw[start...end].utf8)) as? [String: Any],
              let summary = obj["summary"] as? String else { return nil }
        return (summary, obj["notes"] as? [String] ?? [])
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        enc.dateEncodingStrategy = .iso8601
        if let d = try? enc.encode(data) { try? d.write(to: url, options: [.atomic]) }
    }
}
