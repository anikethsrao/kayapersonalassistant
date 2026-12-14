import Foundation

/// Hermes can't reach the user's task app itself (Kaya holds the TickTick key or the Reminders access),
/// so when you ask Kaya to add a task or reminder, Hermes writes a one-line action into its reply and Kaya does the adding:
///   KAYA_ADD_TASK {"title": "Call the dentist", "due": "2026-12-08T15:00", "allDay": false, "list": "Errands"}
enum KayaActions {
    struct AddTask: Decodable, Equatable {
        let title: String
        let due: String?
        let allDay: Bool?
        var list: String? = nil      // a list the user named ("add milk to my Groceries list")
    }

    static func instructions(app: String) -> String { """
    Kaya can add tasks and reminders to the user's \(app). You can't add them yourself, and no other tool \
    or app should be used for this. When the user asks you to add a task, to-do or reminder (for example \
    "remind me to…" or "add … to my list"), put one line per task anywhere in your reply, exactly like: \
    KAYA_ADD_TASK {"title": "Call the dentist", "due": "YYYY-MM-DDTHH:MM", "allDay": false} \
    Use the user's local time. For a day with no time, use "due": "YYYY-MM-DD" and "allDay": true. \
    Leave out "due" if they gave no date. If they name a list ("add milk to my Groceries list"), \
    add "list": "Groceries"; otherwise leave "list" out. Kaya removes that line before showing or speaking your reply, \
    so also say in plain words what you're adding. Never claim you added something without that line.
    """ }

    /// The list named in a request like "add milk to my groceries list", if any.
    static func listName(in said: String) -> String? {
        let ns = said as NSString
        guard let m = listPattern.firstMatch(in: said, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var name = ns.substring(with: m.range(at: 1))
        // "a reminder to the car in my Errands list": keep only what follows the last "in my" / "to the".
        // A bare "to" stays, so a list like "Stuff to buy" keeps its name.
        if let r = name.range(of: "^.*\\b(?:to|on|onto|in|into)\\s+(?:my|the)\\s+", options: [.regularExpression, .caseInsensitive]) {
            name = String(name[r.upperBound...])
        }
        name = name.trimmingCharacters(in: .whitespaces)
        name = name.replacingOccurrences(of: "^(my|the)\\s+", with: "", options: [.regularExpression, .caseInsensitive])
        let generic: Set<String> = ["", "my", "the", "to-do", "todo", "to do", "task", "tasks", "reminder", "reminders", "ticktick"]
        // List names are short; a long capture is a sentence that happens to end in "list".
        if generic.contains(name.lowercased()) || name.split(separator: " ").count > 3 { return nil }
        return name
    }
    private static let listPattern = try! NSRegularExpression(
        pattern: "\\b(?:to|on|onto|in|into)\\s+(?:(?:my|the)\\s+)?([\\p{L}\\p{N}'&\\- ]{1,30}?)\\s+list\\b",
        options: [.caseInsensitive])

    private static let pattern = try! NSRegularExpression(pattern: "`*KAYA_ADD_TASK`*\\s*(\\{[^\\n]*?\\})`*")

    /// Pulls the actions out of a raw Hermes reply and returns the reply without them.
    static func extract(from raw: String) -> (text: String, tasks: [AddTask]) {
        let ns = raw as NSString
        var tasks: [AddTask] = []
        for m in pattern.matches(in: raw, range: NSRange(location: 0, length: ns.length)) {
            let json = ns.substring(with: m.range(at: 1))
            if let t = try? JSONDecoder().decode(AddTask.self, from: Data(json.utf8)),
               !t.title.trimmingCharacters(in: .whitespaces).isEmpty {
                tasks.append(t)
            }
        }
        let stripped = pattern.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length),
                                                        withTemplate: "")
            .replacingOccurrences(of: "```\\s*```", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stripped, tasks)
    }

    /// "2026-12-08T15:00" (or with seconds) is a timed task; "2026-12-08" is all day. Local time.
    static func parseDue(_ s: String?) -> (date: Date, allDay: Bool)? {
        guard let s = s?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        for (format, allDay) in [("yyyy-MM-dd'T'HH:mm:ss", false), ("yyyy-MM-dd'T'HH:mm", false),
                                 ("yyyy-MM-dd HH:mm", false), ("yyyy-MM-dd", true)] {
            f.dateFormat = format
            if let d = f.date(from: s) { return (d, allDay) }
        }
        if let d = ISO8601DateFormatter().date(from: s) { return (d, false) }
        return nil
    }

    /// True when the user's words look like a request to add something, used to catch a reply
    /// that says "done" without actually asking Kaya to add it.
    static func looksLikeAddRequest(_ said: String) -> Bool {
        said.range(of: "\\b(remind me (?!(what|when|where|who|how|why|of what)\\b)|set (a |an )?reminder|add (a |an )?(task|reminder|to-?do)|add .+ to (my )?(list|tasks|ticktick|reminders|to-?dos?)|(add|put) .+ (to|on|in|into) (my|the) [\\w' -]{1,30} list|create (a |an )?(task|reminder))\\b",
                   options: [.regularExpression, .caseInsensitive]) != nil
    }
}
