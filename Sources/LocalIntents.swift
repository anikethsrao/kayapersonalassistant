import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// A simple request Kaya can handle herself, without Hermes.
enum LocalRequest {
    case add(KayaActions.AddTask)
    case check(CheckScope, day: Date?)
    case complete(String)            // words that name the task
    case quickAnswer                 // a simple question Apple's model can answer itself
    case weather(day: Date?, place: String?)
}

enum CheckScope { case today, overdue, tomorrow, week, day, undated, all }

extension LocalRequest {
    static func check(day: Date) -> LocalRequest {
        let cal = Calendar.current
        return cal.isDateInToday(day) ? .check(.today, day: nil)
            : cal.isDateInTomorrow(day) ? .check(.tomorrow, day: nil) : .check(.day, day: day)
    }
}

/// Reads days, places and short follow-ups straight from the user's words. Apple's small model is good at telling
/// what kind of request it is, but it gets "tomorrow" wrong by a day and makes up cities nobody mentioned.
enum PlainWords {
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let dayPattern = "\\b(?:(?:on|for|this)\\s+)?(the day after tomorrow|day after tomorrow|tomorrow|tmrw|today|tonight|right now|now|"
        + weekdays.joined(separator: "|") + ")\\b"
    private static let dateWords = "\\d|\\b(today|tonight|now|tomorrow|tmrw|(sun|mon|tues|wednes|thurs|fri|satur)day|next|week|weekend|month|year|"
        + "day|days|hour|hours|minute|minutes|morning|afternoon|evening|night|noon|midnight|later|soon|eve|christmas|"
        + "jan(uary)?|feb(ruary)?|march|april|may|june|july|aug(ust)?|sept?(ember)?|oct(ober)?|nov(ember)?|dec(ember)?)\\b"

    private static func ranges(_ pattern: String, _ s: String) -> [NSTextCheckingResult] {
        (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?
            .matches(in: s, range: NSRange(s.startIndex..., in: s)) ?? []
    }

    /// The one day they named in plain words, and the sentence without it. Nil if there's none, or more than one.
    static func day(in said: String) -> (date: Date, rest: String)? {
        let found = ranges(dayPattern, said)
        guard found.count == 1, let whole = Range(found[0].range, in: said), let r = Range(found[0].range(at: 1), in: said),
              ranges("\\b(next|last|every|each)\\s+$", String(said[..<whole.lowerBound])).isEmpty else { return nil }
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        let word = said[r].lowercased()
        let ahead: Int
        if word.contains("after tomorrow") { ahead = 2 }
        else if word == "tomorrow" || word == "tmrw" { ahead = 1 }
        else if let i = weekdays.firstIndex(of: word) { ahead = (i + 1 - cal.component(.weekday, from: today) + 7) % 7 }
        else { ahead = 0 }
        var rest = said
        rest.replaceSubrange(whole, with: " ")
        return (cal.date(byAdding: .day, value: ahead, to: today)!, rest)
    }

    /// The model's date (YYYY-MM-DD, maybe with a time), with its day put right when they named one,
    /// and dropped when they said nothing about a date at all.
    static func correct(date: String, said: String) -> String {
        guard date.count >= 10 else { return date }
        if ranges(dateWords, said).isEmpty { return "" }
        let date = date.contains("T") ? date : date + clock(in: said)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = day(in: said)?.date else {
            // "January 5" said in December means the next one, unless they gave the year.
            guard let guess = f.date(from: String(date.prefix(10))), guess < Calendar.current.startOfDay(for: Date()),
                  ranges("\\b\\d{4}\\b", said).isEmpty,
                  let next = Calendar.current.date(byAdding: .year, value: 1, to: guess) else { return date }
            return f.string(from: next) + date.dropFirst(10)
        }
        return f.string(from: d) + date.dropFirst(10)
    }

    /// "at 5", "at 5:30 pm" as "T17:00:00", or empty. Without am or pm, 1 to 7 means the afternoon.
    private static func clock(in said: String) -> String {
        let found = ranges("\\bat\\s+(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)?(?![\\w:])", said)
        guard found.count == 1 else { return "" }
        func part(_ i: Int) -> String { Range(found[0].range(at: i), in: said).map { said[$0].lowercased() } ?? "" }
        guard var h = Int(part(1)), h < 24, let m = Int(part(2).isEmpty ? "0" : part(2)), m < 60 else { return "" }
        let half = part(3).first
        if half == "p", h < 12 { h += 12 } else if half == "a", h == 12 { h = 0 } else if half == nil, (1...7).contains(h) { h += 12 }
        return String(format: "T%02d:%02d:00", h, m)
    }

    /// The model's place if they really said it; otherwise the one in their words; otherwise empty (the home city).
    static func place(_ guess: String, said: String) -> String {
        let g = guess.trimmingCharacters(in: .whitespacesAndNewlines)
        if !g.isEmpty, said.range(of: g, options: [.caseInsensitive, .diacriticInsensitive]) != nil { return g }
        let text = day(in: said)?.rest ?? said
        guard let m = ranges("\\b(?:in|at|for)\\s+([\\p{L}][\\p{L} .,'’-]*)", text).last, let r = Range(m.range(at: 1), in: text) else { return "" }
        return placeName(String(text[r])) ?? ""
    }

    /// A name that could be a city: one to four words, not "me" or "the weekend".
    private static func placeName(_ s: String) -> String? {
        let name = s.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let words = name.lowercased().split(separator: " ").map(String.init)
        let notPlaces: Set = ["i", "me", "my", "you", "your", "we", "us", "our", "it", "its", "that", "this", "these", "those", "them",
                              "him", "her", "his", "mom", "mum", "dad", "everyone", "someone", "the", "a", "an", "here", "home", "there", "work", "if", "when", "why", "how", "what",
                              "doing", "going", "some", "any", "next", "now", "later", "to"]
        guard (1...4).contains(words.count), !notPlaces.contains(words[0]),
              name.range(of: "^[\\p{L} .,'’-]+$", options: .regularExpression) != nil,
              ranges(dateWords, name).isEmpty else { return nil }
        return name
    }

    /// "How's the weather in Pune tomorrow?", when the model wasn't sure.
    static func weatherQuestion(_ said: String) -> LocalRequest? {
        guard said.split(separator: " ").count <= 10,
              !ranges("^\\s*(how|how's|hows|what|what's|whats|is|will)\\b.*\\b(weather|forecast)\\b|^\\s*(weather|forecast)\\b", said).isEmpty
        else { return nil }
        let when = day(in: said)
        if when == nil, !ranges(dateWords, said).isEmpty { return nil }   // a date only the brain can work out
        return .weather(day: when?.date, place: place("", said: said))
    }

    /// "And tomorrow?" on its own only makes sense to whoever answered last.
    static func isBareFollowUp(_ said: String) -> Bool {
        if case .check? = followUp(said, to: .check(.today, day: nil)) { return true }
        return false
    }

    /// "What about Bengaluru?" or "and tomorrow?" right after Kaya handled `last`: the same request with that part swapped.
    static func followUp(_ said: String, to last: LocalRequest) -> LocalRequest? {
        guard let m = ranges("^\\s*(?:(?:and|ok|okay|so)\\b[ ,]*)?(?:(?:what|how)\\s+(?:about|abt)\\s+)?(.+?)[?.! ]*$", said).first,
              let r = Range(m.range(at: 1), in: said),
              !ranges("^\\s*(and|(?:(and|ok|okay|so)[ ,]+)?(what|how)\\s+(about|abt))\\b", said).isEmpty else { return nil }
        let text = String(said[r])
        let when = day(in: text)
        let left = (when?.rest ?? text).replacingOccurrences(of: "^\\s*(in|for|at|on)\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        switch last {
        case .weather(let day, let place):
            if left.isEmpty { return when.map { .weather(day: $0.date, place: place) } }
            return placeName(left).map { .weather(day: when?.date ?? day, place: $0) }
        case .check:
            return left.isEmpty ? when.map { .check(day: $0.date) } : nil
        default:
            return nil
        }
    }
}

/// Uses Apple's on-device model (Foundation Models, macOS 26+) to spot simple requests:
/// add a task or reminder, check tasks, complete a task, or a quick question it can answer itself. Anything else, anything the model isn't
/// sure about, and every Mac without Apple Intelligence returns nil, which means "ask Hermes".
enum LocalIntents {
    static let minConfidence = 70

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    static func understand(_ said: String) async -> LocalRequest? {
        let text = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 240, !PlainWords.isBareFollowUp(text) else { return nil }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            // The on-device model usually answers in well under a second; don't let a stall hold up Hermes.
            if let r = await withTimeout(8, { await OnDeviceIntents.classify(text) }) { return r }
        }
        #endif
        // The brain has no live weather, so catch a plain weather question the model wasn't sure about.
        return PlainWords.weatherQuestion(text)
    }

    /// A short answer from Apple's model, in Kaya's voice. Nil when it isn't sure (then Hermes answers).
    static func quickAnswer(_ said: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            return await withTimeout(12) { await OnDeviceIntents.answer(said) }
        }
        #endif
        return nil
    }

    /// Returns `op`'s result, or nil after `seconds`, whichever comes first. It doesn't wait for a cancelled
    /// model call to wind down (a task group would), so a stalled model can't hold up the Hermes fallback.
    static func withTimeout<T: Sendable>(_ seconds: Double,
                                                 _ op: @escaping @Sendable () async -> T?) async -> T? {
        await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let gate = ResumeOnce(cont)
            let work = Task { gate.resume(await op()) }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
                work.cancel()
                gate.resume(nil)
            }
        }
    }

    /// The user's words must plausibly be about adding something before Kaya creates a task on her own.
    static func soundsLikeAdd(_ said: String) -> Bool {
        said.range(of: "\\b(remind|reminder|add|task|to-?do|list|ticktick|forget|note|put)\\b",
                   options: [.regularExpression, .caseInsensitive]) != nil
    }
}

#if canImport(FoundationModels)

// The schema is built at runtime (DynamicGenerationSchema) rather than with @Generable/@Guide,
// because those macros need a compiler plugin that only ships with full Xcode, not the Command Line Tools.
@available(macOS 26.0, *)
enum IntentSchema {
    static let kinds = ["addTask", "checkTasks", "completeTask", "checkWeather", "quickAnswer", "other"]
    static let scopes = ["today", "overdue", "tomorrow", "thisWeek", "oneDay", "noDate", "all", "notAsked"]

    static func make() throws -> GenerationSchema {
        func prop(_ name: String, _ description: String, _ schema: DynamicGenerationSchema) -> DynamicGenerationSchema.Property {
            DynamicGenerationSchema.Property(name: name, description: description, schema: schema, isOptional: false)
        }
        let root = DynamicGenerationSchema(
            name: "KayaIntent", description: "What the user wants Kaya to do",
            properties: [
                prop("kind", "addTask, checkTasks, completeTask, checkWeather, quickAnswer, or other for anything else",
                     DynamicGenerationSchema(name: "IntentKind", description: nil, anyOf: kinds)),
                prop("confidence", "How sure you are about kind, from 0 to 100",
                     DynamicGenerationSchema(type: Int.self, guides: [.range(0...100)])),
                prop("title", "addTask: a short task title without date or time words. completeTask: the words naming the task. Otherwise empty.",
                     DynamicGenerationSchema(type: String.self, guides: [])),
                prop("place", "checkWeather: the city or place they named. Otherwise empty.",
                     DynamicGenerationSchema(type: String.self, guides: [])),
                prop("date", "addTask, checkWeather, or checkTasks for one day: YYYY-MM-DD, or YYYY-MM-DDTHH:MM when a time is given, local time. Empty if none.",
                     DynamicGenerationSchema(type: String.self, guides: [])),
                prop("scope", "checkTasks: which tasks they asked about. notAsked for other kinds.",
                     DynamicGenerationSchema(name: "TaskScope", description: nil, anyOf: scopes)),
            ])
        return try GenerationSchema(root: root, dependencies: [])
    }
}

/// The model's answer, read out of the generated content.
struct KayaIntent {
    var kind: String
    var confidence: Int
    var title: String
    var place: String
    var date: String
    var scope: String
}

@available(macOS 26.0, *)
enum OnDeviceIntents {
    static func classify(_ said: String) async -> LocalRequest? {
        let session = LanguageModelSession(instructions: instructions())
        do {
            let r = try await session.respond(to: said, schema: try IntentSchema.make(),
                                              options: GenerationOptions(sampling: .greedy))
            let c = r.content
            let intent = KayaIntent(kind: try c.value(String.self, forProperty: "kind"),
                                    confidence: try c.value(Int.self, forProperty: "confidence"),
                                    title: try c.value(String.self, forProperty: "title"),
                                    place: try c.value(String.self, forProperty: "place"),
                                    date: try c.value(String.self, forProperty: "date"),
                                    scope: try c.value(String.self, forProperty: "scope"))
            return map(intent, said: said)
        } catch {
            return nil      // guardrails, context, model busy, anything: Hermes takes it
        }
    }

    private static func map(_ i: KayaIntent, said: String) -> LocalRequest? {
        guard i.confidence >= LocalIntents.minConfidence else { return nil }
        let title = i.title.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let date = PlainWords.correct(date: i.date.trimmingCharacters(in: .whitespaces), said: said)
        switch i.kind {
        case "addTask":
            guard !title.isEmpty, LocalIntents.soundsLikeAdd(said) else { return nil }
            let due = KayaActions.parseDue(date)
            if !date.isEmpty && due == nil { return nil }       // a date we can't read: let Hermes try
            let clean = title.replacingOccurrences(of: "^(to|that i|i need to|i have to)\\s+", with: "",
                                                   options: [.regularExpression, .caseInsensitive])
            return .add(KayaActions.AddTask(title: clean.prefix(1).uppercased() + clean.dropFirst(),
                                            due: due == nil ? nil : date, allDay: due?.allDay,
                                            list: KayaActions.listName(in: said)))
        case "checkTasks":
            if ["today", "tomorrow", "oneDay"].contains(i.scope), let d = PlainWords.day(in: said)?.date {
                return .check(day: d)
            }
            switch i.scope {
            case "today": return .check(.today, day: nil)
            case "overdue": return .check(.overdue, day: nil)
            case "tomorrow": return .check(.tomorrow, day: nil)
            case "thisWeek": return .check(.week, day: nil)
            case "noDate": return .check(.undated, day: nil)
            case "all": return .check(.all, day: nil)
            case "oneDay":
                guard let d = KayaActions.parseDue(date)?.date else { return nil }
                return .check(.day, day: Calendar.current.startOfDay(for: d))
            default: return nil
            }
        case "completeTask":
            return title.isEmpty ? nil : .complete(title)
        case "checkWeather":
            let place = PlainWords.place(i.place, said: said)
            if let d = PlainWords.day(in: said)?.date { return .weather(day: d, place: place) }
            if date.isEmpty { return .weather(day: nil, place: place) }
            guard let d = KayaActions.parseDue(date)?.date else { return nil }
            return .weather(day: Calendar.current.startOfDay(for: d), place: place)
        case "quickAnswer":
            return .quickAnswer
        default:
            return nil
        }
    }

    /// Answers a simple question in Kaya's voice, or returns nil if the model says it isn't sure.
    static func answer(_ said: String) async -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE, MMMM d, yyyy 'at' h:mm a"
        let session = LanguageModelSession(instructions: """
        \(PetCharacter.current.persona) \
        Answer in one to three short sentences of plain text that also sound natural read aloud: \
        no markdown, lists, emoji or URLs. It is now \(f.string(from: Date())), time zone \(TimeZone.current.identifier). \
        If you aren't confident the answer is correct, or it needs live information, reply with exactly: HANDOFF
        """)
        do {
            let r = try await session.respond(to: said)
            let text = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty || text.uppercased().contains("HANDOFF") { return nil }
            return Hermes.plain(text)
        } catch {
            return nil
        }
    }

    private static func instructions() -> String {
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE yyyy-MM-dd"
        let now = Date()
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm"
        let days = (1...14).compactMap { cal.date(byAdding: .day, value: $0, to: now) }.map { f.string(from: $0) }
        return """
        You sort requests for Kaya, a desktop assistant. The user's tasks and reminders live in their task app; \
        "task", "reminder" and "to-do" mean the same thing.
        Right now it is \(f.string(from: now)) \(clock.string(from: now)). The next days are: \(days.joined(separator: ", ")).

        kind:
        - addTask: they plainly ask to add, create or set one task or reminder ("remind me to call mom at 5", "add buy milk to my list").
        - checkTasks: they ask what tasks or reminders they have ("what's on today?", "anything overdue?", "what do I have Friday?").
        - completeTask: they say a task is done or ask to tick it off ("mark call mom as done", "I finished the report").
        - checkWeather: they ask about the weather, temperature, rain, snow, wind, or whether they need an umbrella, \
        coat or jacket, now or on a day in the next two weeks. Put the day in date (empty for now or today) and a named city in place.
        - quickAnswer: a simple, self-contained question or remark you could answer well in one or two sentences from \
        general knowledge: greetings and small talk ("how are you?", "tell me a joke"), the date or time, simple math or \
        unit conversions, word meanings and spellings, and well-known facts ("what's the capital of Peru?").
        - other: everything else. That includes anything needing live or recent information (news, prices, scores), \
        advice or planning ("what should I do first?"), questions about meetings or the calendar, anything \
        about the user's own life, files or apps, editing, moving, renaming or deleting tasks, anything that refers back \
        to earlier conversation ("and tomorrow?", "why?"), long or multi-step questions, several requests at once, and anything unclear.
        If you are unsure, choose other with low confidence.

        date: write dates from the list above. For times use 24-hour HH:MM: "at 5" means 17:00 unless they say am; \
        morning 09:00, noon 12:00, afternoon 15:00, evening 18:00, tonight 20:00. Leave date empty if they gave no day or time; \
        if they gave only a time, use today (or tomorrow if that time has passed).

        scope (checkTasks only): today, overdue, tomorrow, thisWeek (the coming week), oneDay (one named day, put it in date), \
        noDate (tasks without a date, the inbox), all (every open task).
        """
    }
}

#endif

/// Resumes a continuation exactly once, from whichever caller gets there first.
private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T?, Never>?
    init(_ cont: CheckedContinuation<T?, Never>) { self.cont = cont }
    func resume(_ value: T?) {
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        c?.resume(returning: value)
    }
}

/// Finds the open task(s) a few spoken words refer to.
enum TaskMatcher {
    private static let stop: Set<String> = ["the", "a", "an", "my", "to", "task", "reminder", "as", "done", "complete",
                                            "completed", "mark", "off", "it", "that", "for", "of", "on", "in", "and",
                                            "i", "todo", "to-do", "please"]

    static func words(_ s: String) -> [String] {
        s.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init).filter { !stop.contains($0) }
    }

    /// The best match, or the tied best ones (at most four) when it's unclear. Empty when nothing fits.
    static func matches(_ query: String, in tasks: [KTask]) -> [KTask] {
        let q = words(query)
        guard !q.isEmpty else { return [] }
        let qs = q.joined(separator: " ")
        let scored: [(KTask, Double)] = tasks.compactMap { t in
            let tw = words(t.title)
            let ts = tw.joined(separator: " ")
            if ts == qs { return (t, 3) }
            if ts.contains(qs) { return (t, 2) }
            let hits = q.filter { w in
                tw.contains { $0 == w || ($0.count >= 4 && w.count >= 4 && ($0.hasPrefix(w) || w.hasPrefix($0))) }
            }.count
            let score = Double(hits) / Double(q.count)
            return score >= 0.6 ? (t, score) : nil
        }
        guard let best = scored.map(\.1).max() else { return [] }
        return Array(scored.filter { $0.1 == best }.map(\.0).prefix(4))
    }
}

/// Carries out simple requests on-device, and remembers a pending question ("Mark X done?", "Which one?").
@MainActor
final class LocalAssistant {
    private enum Pending { case confirm(KTask), choose([KTask]) }
    private var pending: Pending?
    /// What she handled last, for "what about tomorrow?". Forgotten as soon as a message goes to the brain.
    private var last: (request: LocalRequest, at: Date)?

    /// Kaya's reply when she handled it herself (`isError` marks a problem); nil means ask the brain.
    /// `quickAnswers` lets Apple's model answer simple questions too; with a smarter brain picked, those go to it.
    func handle(_ said: String, quickAnswers: Bool = true, store: BriefingStore?) async -> (text: String, isError: Bool)? {
        guard let store, !store.isMock else { return nil }
        if let p = pending {
            pending = nil
            if let r = await answer(p, said: said, store: store) { return r }
            // Not an answer to the question: treat it as a fresh request.
        }
        let before = last.flatMap { Date().timeIntervalSince($0.at) < 600 ? $0.request : nil }
        last = nil
        if let before, let req = PlainWords.followUp(said, to: before), let r = await carryOut(req, followUp: true, said: said, quickAnswers: quickAnswers, store: store) {
            last = (req, Date())
            return r
        }
        guard let req = await LocalIntents.understand(said),
              let r = await carryOut(req, followUp: false, said: said, quickAnswers: quickAnswers, store: store) else { return nil }
        last = (req, Date())
        return r
    }

    private func carryOut(_ req: LocalRequest, followUp: Bool, said: String, quickAnswers: Bool,
                          store: BriefingStore) async -> (text: String, isError: Bool)? {
        switch req {
        case .add(let task):
            if let problem = await store.addTasks([task]) { return (problem, true) }
            let due = KayaActions.parseDue(task.due)
            let when = due.map { " for " + Self.when($0.date, allDay: $0.allDay) } ?? ""
            return ("Added “\(task.title)”\(when).", false)
        case .check(let scope, let day):
            return await check(scope, day: day, store: store)
        case .complete(let query):
            return await findToComplete(query, store: store)
        case .quickAnswer:
            guard quickAnswers, let text = await LocalIntents.quickAnswer(said) else { return nil }
            return (text, false)
        case .weather(let day, let place):
            // "What about lunch?" isn't a place: a follow-up has to name a real town.
            if followUp, let place, !place.isEmpty, await !Weather.isTown(place) { return nil }
            guard let text = await LocalIntents.withTimeout(6, { await Weather.answer(day: day, place: place) })
            else { return nil }
            return (text, false)
        }
    }

    // MARK: follow-ups

    private static func matches(_ said: String, _ pattern: String) -> Bool {
        said.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }
    private static let yes = "^\\s*(yes|yeah|yep|yup|sure|ok|okay|do it|go ahead|please do|correct|right|confirm|mark it)\\b"
    private static let no = "^\\s*(no|nope|nah|cancel|never ?mind|don'?t|stop|leave it|not that)\\b"

    private func answer(_ p: Pending, said: String, store: BriefingStore) async -> (text: String, isError: Bool)? {
        switch p {
        case .confirm(let task):
            if Self.matches(said, Self.yes) { return await complete(task, store: store) }
            if Self.matches(said, Self.no) { return ("Okay, I'll leave “\(task.title)” open.", false) }
            return nil
        case .choose(let tasks):
            if Self.matches(said, Self.no) { return ("Okay, never mind.", false) }
            let ordinals: [(String, Int)] = [("\\b(first|1st|one|1)\\b", 0), ("\\b(second|2nd|two|2)\\b", 1),
                                             ("\\b(third|3rd|three|3)\\b", 2), ("\\b(fourth|4th|four|4)\\b", 3)]
            if Self.matches(said, "\\blast\\b"), let t = tasks.last { return await complete(t, store: store) }
            if let i = ordinals.first(where: { Self.matches(said, $0.0) })?.1, i < tasks.count {
                return await complete(tasks[i], store: store)
            }
            let picked = TaskMatcher.matches(said, in: tasks)
            if picked.count == 1 { return await complete(picked[0], store: store) }
            return nil
        }
    }

    // MARK: actions

    private enum Fetched { case ok([KTask]), failed(String) }

    private func openTasks(_ store: BriefingStore) async -> Fetched {
        guard store.ttConnected else { return .failed(store.notConnectedText) }
        do { return .ok(try await store.fetchOpenTasks(includeUndated: true)) }
        catch where BriefingStore.isAccessError(error) {
            return .failed(store.lostAccess())
        } catch {
            return .failed("I couldn't reach \(store.taskAppName) just now.")
        }
    }

    private func findToComplete(_ query: String, store: BriefingStore) async -> (text: String, isError: Bool) {
        let tasks: [KTask]
        switch await openTasks(store) {
        case .ok(let t): tasks = t
        case .failed(let why): return (why, true)
        }
        let found = TaskMatcher.matches(query, in: tasks)
        switch found.count {
        case 0:
            return ("I couldn't find an open task matching “\(query)”.", false)
        case 1:
            pending = .confirm(found[0])
            return ("Mark “\(found[0].title)”\(Self.dueSuffix(found[0])) as done?", false)
        default:
            pending = .choose(found)
            let list = found.enumerated().map { "\($0.offset + 1). \($0.element.title)\(Self.dueSuffix($0.element))" }
            return ("I found \(found.count) that could be it: \(list.joined(separator: "; ")). Which one?", false)
        }
    }

    private func complete(_ task: KTask, store: BriefingStore) async -> (text: String, isError: Bool) {
        await store.complete(task)
        if store.completed.contains(task.id) {
            store.hop()
            return ("Done! Ticked off “\(task.title)”.", false)
        }
        return ("I couldn't tick off “\(task.title)” in \(store.taskAppName).", true)
    }

    private func check(_ scope: CheckScope, day: Date?, store: BriefingStore) async -> (text: String, isError: Bool) {
        let tasks: [KTask]
        switch await openTasks(store) {
        case .ok(let t): tasks = t
        case .failed(let why): return (why, true)
        }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func on(_ d: Date) -> [KTask] { tasks.filter { $0.due.map { cal.isDate($0, inSameDayAs: d) } ?? false } }
        let overdue = tasks.filter { ($0.due ?? .distantFuture) < today }

        switch scope {
        case .today:
            var s = Self.list(on(today), empty: "Nothing's due today.", lead: "Today you have")
            if !overdue.isEmpty { s += " Plus \(Fmt.plural(overdue.count, "overdue task"))." }
            let ev = store.upcomingEvents.prefix(5).map { $0.isAllDay ? $0.title : "\($0.title) at \(Fmt.time($0.start))" }
            if !ev.isEmpty { s += " On your calendar: \(Self.join(Array(ev)))." }
            return (s, false)
        case .overdue:
            return (Self.list(overdue, empty: "Nothing's overdue. Nice!", lead: "Overdue:", showDay: true), false)
        case .tomorrow:
            let d = cal.date(byAdding: .day, value: 1, to: today)!
            return (Self.list(on(d), empty: "Nothing's due tomorrow.", lead: "Tomorrow you have"), false)
        case .day:
            let d = day ?? today
            let label = d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
            return (Self.list(on(d), empty: "Nothing's due on \(label).", lead: "On \(label) you have"), false)
        case .week:
            let end = cal.date(byAdding: .day, value: 7, to: today)!
            let week = tasks.filter { guard let d = $0.due else { return false }; return d >= today && d < end }
                .sorted { $0.due! < $1.due! }
            return (Self.list(week, empty: "Nothing's due in the next week.", lead: "This week:", showDay: true), false)
        case .undated:
            let none = tasks.filter { $0.due == nil }
            return (Self.list(none, empty: "You have no tasks without a date.", lead: "Without a date:"), false)
        case .all:
            let sorted = tasks.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            return (Self.list(sorted, empty: "You have no open tasks.", lead: "You have", showDay: true), false)
        }
    }

    // MARK: wording

    private static func list(_ tasks: [KTask], empty: String, lead: String, showDay: Bool = false) -> String {
        guard !tasks.isEmpty else { return empty }
        let shown = tasks.prefix(6).map { t -> String in
            guard let d = t.due else { return t.title }
            if showDay { return "\(t.title) (\(when(d, allDay: t.isAllDay)))" }
            return t.isAllDay ? t.title : "\(t.title) at \(Fmt.time(d))"
        }
        var items = Array(shown)
        if tasks.count > 6 { items.append("\(tasks.count - 6) more") }
        let count = lead.hasSuffix(":") ? "" : " \(Fmt.plural(tasks.count, "task")):"
        return "\(lead)\(count) \(join(items))."
    }

    private static func join(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + ", and " + items.last!
        }
    }

    private static func dueSuffix(_ t: KTask) -> String {
        t.due.map { " (\(when($0, allDay: t.isAllDay)))" } ?? ""
    }

    static func when(_ d: Date, allDay: Bool) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
        let day: String
        if days == 0 { day = "today" }
        else if days == 1 { day = "tomorrow" }
        else if days == -1 { day = "yesterday" }
        else if days > 1 && days < 7 { day = d.formatted(.dateTime.weekday(.wide)) }
        else { day = d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
        return allDay ? day : "\(day) at \(Fmt.time(d))"
    }
}
