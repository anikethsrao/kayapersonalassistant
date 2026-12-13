import AppKit
import EventKit
import SwiftUI

// MARK: - Apple Calendar (EventKit)

final class CalendarSource {
    let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    var undecided: Bool { EKEventStore.authorizationStatus(for: .event) == .notDetermined }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    func todaysEvents() -> [KEvent] {
        guard hasAccess else { return [] }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        var seen = Set<String>()
        return store.events(matching: pred)
            .filter { $0.status != .canceled }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .compactMap { e in
                let key = "\(e.title ?? "")|\(e.startDate.timeIntervalSince1970)"
                guard seen.insert(key).inserted else { return nil }   // same event in two calendars
                return KEvent(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                              title: (e.title ?? "").isEmpty ? "Untitled event" : e.title!,
                              start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                              color: NSColor(cgColor: e.calendar.cgColor) ?? .systemBlue,
                              location: e.location)
            }
    }
}

// MARK: - The briefing

@MainActor
final class BriefingStore: ObservableObject {
    @Published var events: [KEvent] = []
    @Published var overdue: [KTask] = []
    @Published var dueToday: [KTask] = []
    @Published var upcoming: [KTask] = []
    @Published var tab: BriefTab = .today
    @Published var completed: Set<String> = []
    @Published var isLoading = false
    @Published var errorText: String?
    @Published var lastUpdated: Date?
    @Published var ttConnected: Bool
    @Published var bubbleVisible = false
    @Published var hopStart: Double = -100
    @Published var chatMode = false          // bubble shows the Hermes chat instead of the briefing
    @Published var weatherLine: String?       // "Outside it's 2° and cloudy…", from Open-Meteo
    private var weatherGen = 0
    private var weatherCity = ""
    private var weatherAt = Date.distantPast
    private var weatherTask: Task<Void, Never>?
    @Published var voiceMood: PetMood?       // set while Kaya is listening / thinking / talking

    let ticktick = TickTickClient()
    let calendar = CalendarSource()
    var isMock = false

    init() {
        // Preview/icon renders must never touch the Keychain (each build would trigger a macOS prompt).
        let rendering = CommandLine.arguments.contains { $0.hasPrefix("--render") }
        ttConnected = rendering ? false : ticktick.isConnected
    }

    // MARK: derived

    var openOverdue: [KTask] { overdue.filter { !completed.contains($0.id) } }
    var openToday: [KTask] { dueToday.filter { !completed.contains($0.id) } }
    var openUpcoming: [KTask] { upcoming.filter { !completed.contains($0.id) } }

    var lookaheadDays: Int { max(1, UserDefaults.standard.integer(forKey: "lookaheadDays")) }

    /// Upcoming tasks grouped by calendar day, in date order.
    var upcomingByDay: [(day: Date, tasks: [KTask])] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: upcoming) { cal.startOfDay(for: $0.due ?? .distantFuture) }
        return groups.keys.sorted().map { ($0, groups[$0]!) }
    }

    static func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: d).day ?? 0
        if days < 7 { return d.formatted(.dateTime.weekday(.wide)) }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    var upcomingSpeech: String {
        let n = openUpcoming.count
        let span = lookaheadDays == 7 ? "this week" : "in the next \(lookaheadDays) days"
        if !ttConnected { return "Connect TickTick and I'll show you what's coming up." }
        if n == 0 { return upcoming.isEmpty ? "Nothing scheduled \(span). Wide open runway." : "You've cleared everything coming up. Show-off." }
        var s = "\(Fmt.plural(n, "task")) coming up \(span)."
        let open = upcomingByDay.map { ($0.day, $0.tasks.filter { !completed.contains($0.id) }.count) }
        if let busiest = open.max(by: { $0.1 < $1.1 }), busiest.1 >= 3 {
            s += " \(Self.dayLabel(busiest.0)) looks busiest, with \(busiest.1)."
        }
        let high = openUpcoming.filter { $0.priority == 5 }.count
        if high > 0 { s += " \(high == 1 ? "One is" : "\(high) are") high priority." }
        return s
    }
    var remainingCount: Int { openOverdue.count + openToday.count }
    var upcomingEvents: [KEvent] { events.filter { $0.isAllDay || $0.end > Date() } }

    var mood: PetMood {
        if let voiceMood { return voiceMood }
        if isLoading { return .thinking }
        let h = Calendar.current.component(.hour, from: Date())
        if !bubbleVisible && (h >= 23 || h < 5) { return .sleepy }
        if !openOverdue.isEmpty { return .alert }
        if lastUpdated != nil && ttConnected && remainingCount == 0 { return .happy }
        return .idle
    }

    func pose(at t: Double) -> KayaPose {
        let p = (t - hopStart) / 1.1
        return KayaPose(t: t, mood: mood,
                        hop: (p > 0 && p < 1) ? p : 0,
                        badge: bubbleVisible ? 0 : remainingCount)
    }

    func hop() { hopStart = Date().timeIntervalSinceReferenceDate }

    var firstName: String {
        NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
    }

    var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Good morning" : (h < 17 ? "Good afternoon" : "Good evening")
        return firstName.isEmpty ? part : "\(part), \(firstName)"
    }

    var speech: String {
        let base = briefingSpeech
        // Never speak a line fetched for a different home city than the one set now.
        guard let w = weatherLine, weatherCity == Weather.homeCity,
              Date().timeIntervalSince(weatherAt) < 3 * 3600,
              ttConnected || !events.isEmpty, lastUpdated != nil else { return base }
        return base + " " + w
    }

    private var briefingSpeech: String {
        if isLoading && lastUpdated == nil { return "Hang on, sniffing through your day…" }
        if !ttConnected && events.isEmpty {
            return "Hi, I'm Kaya! Connect TickTick and I'll keep watch over your tasks every morning."
        }
        let od = openOverdue.count, td = openToday.count, ev = upcomingEvents.count
        if od == 0 && td == 0 && ev == 0 {
            if lastUpdated == nil { return "Let me take a look…" }
            return completed.isEmpty
                ? "All clear. Nothing due, nothing booked. Go make something nice."
                : "That's everything. Look at you go."
        }
        var parts: [String] = []
        if ev > 0 { parts.append(Fmt.plural(ev, "event")) }
        if td > 0 { parts.append(Fmt.plural(td, "task") + " due") }
        var s = parts.isEmpty ? "" : "You've got " + parts.joined(separator: " and ") + " today."
        if let next = upcomingEvents.first(where: { !$0.isAllDay && $0.start > Date() }) {
            s += " First up: \(next.title) at \(Fmt.time(next.start))."
        }
        if od > 0 {
            let late = od == 1 ? "One thing slipped past, let's catch it first."
                               : "\(od) things slipped past, let's catch those first."
            s = s.isEmpty ? late : s + " " + late
        }
        return s
    }

    // MARK: actions

    func refresh(retries: Int = 0) async {
        if isMock { return }
        isLoading = true
        errorText = nil
        defer { isLoading = false; lastUpdated = Date() }

        // Only the newest fetch may set the line, and a changed home city drops the old line at once.
        weatherGen += 1
        let gen = weatherGen, city = Weather.homeCity
        if city != weatherCity { weatherLine = nil; weatherCity = city }
        weatherTask?.cancel()
        weatherTask = Task {
            let line = await Weather.briefingLine()
            guard gen == weatherGen else { return }
            if let line {
                weatherLine = line; weatherAt = Date()
            } else if Date().timeIntervalSince(weatherAt) > 3 * 3600 {
                weatherLine = nil       // a failed fetch keeps a recent forecast, but not a stale one
            }
        }

        if UserDefaults.standard.bool(forKey: "useCalendar") {
            if calendar.undecided { _ = await calendar.requestAccess() }
            events = calendar.todaysEvents()
        } else {
            events = []
        }

        ttConnected = ticktick.isConnected
        guard ttConnected else { overdue = []; dueToday = []; upcoming = []; return }

        for attempt in 0...retries {
            do {
                classify(try await ticktick.fetchTasks())
                completed = []
                return
            } catch TickTickError.unauthorized {
                ticktick.disconnect()
                ttConnected = false
                errorText = "TickTick needs reconnecting. Open Settings to sign in again."
                return
            } catch {
                if attempt == retries {
                    errorText = "Couldn't reach TickTick. I'll try again shortly."
                } else {
                    // Network is often still waking up right after login/unlock
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
    }

    private func classify(_ tasks: [KTask]) {
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: Date())
        let startTomorrow = cal.date(byAdding: .day, value: 1, to: startToday)!
        let horizon = cal.date(byAdding: .day, value: lookaheadDays + 1, to: startToday)!
        var od: [KTask] = [], td: [KTask] = [], up: [KTask] = []
        for t in tasks {
            guard let d = t.due else { continue }
            if d < startToday { od.append(t) }
            else if d < startTomorrow { td.append(t) }
            else if d < horizon { up.append(t) }
        }
        upcoming = up.sorted {
            let a = cal.startOfDay(for: $0.due!), b = cal.startOfDay(for: $1.due!)
            if a != b { return a < b }
            if $0.isAllDay != $1.isAllDay { return !$0.isAllDay }
            if !$0.isAllDay, $0.due! != $1.due! { return $0.due! < $1.due! }
            return $0.priority > $1.priority
        }
        overdue = od.sorted { ($0.priority, $1.due ?? .distantPast) > ($1.priority, $0.due ?? .distantPast) }
        dueToday = td.sorted {
            if $0.isAllDay != $1.isAllDay { return !$0.isAllDay }      // timed first
            if !$0.isAllDay, let a = $0.due, let b = $1.due, a != b { return a < b }
            return $0.priority > $1.priority
        }
    }

    func complete(_ task: KTask) async {
        completed.insert(task.id)
        if isMock { if remainingCount == 0 { hop() }; return }
        do {
            try await ticktick.complete(task)
            if remainingCount == 0 { hop() }
        } catch {
            completed.remove(task.id)
            errorText = "Couldn't tick that off: \(error.localizedDescription)"
        }
    }

    /// Adds tasks Hermes asked for, then refreshes the briefing. Returns a line to show only if something went wrong.
    func addTasks(_ adds: [KayaActions.AddTask]) async -> String? {
        guard !adds.isEmpty else { return nil }
        if isMock { return nil }
        guard ttConnected, ticktick.isConnected else {
            return "I couldn't add that: TickTick isn't connected. Open Settings to connect it."
        }
        var failed: [String] = []
        for a in adds {
            let due = KayaActions.parseDue(a.due)
            do {
                try await ticktick.createTask(title: a.title, due: due?.date,
                                              isAllDay: a.allDay ?? due?.allDay ?? false)
            } catch TickTickError.unauthorized {
                disconnect()
                errorText = "TickTick needs reconnecting. Open Settings to sign in again."
                return "I couldn't add that: TickTick needs reconnecting. Open Settings to sign in again."
            } catch {
                failed.append("“\(a.title)” (\(error.localizedDescription))")
            }
        }
        await refresh()
        return failed.isEmpty ? nil : "I couldn't add " + failed.joined(separator: ", ") + " to TickTick."
    }

    func disconnect() {
        ticktick.disconnect()
        ttConnected = false
        overdue = []
        dueToday = []
        upcoming = []
    }

    // MARK: sample data (for previews / icon rendering)

    func loadMock() {
        isMock = true
        ttConnected = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func at(_ h: Int, _ m: Int = 0) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: Date())! }
        events = [
            KEvent(id: "e1", title: "Design standup", start: at(9, 30), end: at(10), isAllDay: false, color: .systemTeal, location: nil),
            KEvent(id: "e2", title: "Lunch with Priya", start: at(12, 30), end: at(13, 30), isAllDay: false, color: .systemPink, location: nil),
            KEvent(id: "e3", title: "Client review: wall calendar", start: at(15), end: at(16), isAllDay: false, color: .systemOrange, location: nil),
        ]
        overdue = [
            KTask(id: "t1", projectId: "p", projectName: "Work", title: "Send invoice to Studio North",
                  due: cal.date(byAdding: .day, value: -2, to: today), isAllDay: true, priority: 5),
        ]
        dueToday = [
            KTask(id: "t2", projectId: "p", projectName: "Work", title: "Finalize ESP32 enclosure sketch", due: at(11), isAllDay: false, priority: 3),
            KTask(id: "t3", projectId: "p", projectName: "Home", title: "Pick up dry cleaning", due: today, isAllDay: true, priority: 0),
            KTask(id: "t4", projectId: "p", projectName: "Inbox", title: "Reply to Kessa playtest notes", due: today, isAllDay: true, priority: 1),
        ]
        func inDays(_ n: Int, _ h: Int? = nil) -> Date {
            let d = cal.date(byAdding: .day, value: n, to: today)!
            return h.map { cal.date(bySettingHour: $0, minute: 0, second: 0, of: d)! } ?? d
        }
        upcoming = [
            KTask(id: "u1", projectId: "p", projectName: "Work", title: "Prep slides for Monday sync", due: inDays(1, 10), isAllDay: false, priority: 3),
            KTask(id: "u2", projectId: "p", projectName: "Home", title: "Renew car registration", due: inDays(1), isAllDay: true, priority: 5),
            KTask(id: "u3", projectId: "p", projectName: "Work", title: "Ship calendar firmware v0.3", due: inDays(3), isAllDay: true, priority: 3),
            KTask(id: "u4", projectId: "p", projectName: "Inbox", title: "Book dentist appointment", due: inDays(3), isAllDay: true, priority: 0),
            KTask(id: "u5", projectId: "p", projectName: "Work", title: "Quarterly planning doc", due: inDays(3, 16), isAllDay: false, priority: 1),
            KTask(id: "u6", projectId: "p", projectName: "Home", title: "Water the plants", due: inDays(6), isAllDay: true, priority: 0),
        ]
        lastUpdated = Date()
    }
}

enum BriefTab: String, CaseIterable { case today, upcoming }
