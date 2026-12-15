import AppKit
import EventKit

// MARK: - Which app holds the user's tasks

/// Kaya keeps tasks in one place at a time: TickTick or Apple Reminders, chosen in Settings.
enum TaskBackend: String, CaseIterable, Identifiable {
    case ticktick, reminders

    var id: String { rawValue }
    var appName: String { self == .ticktick ? "TickTick" : "Reminders" }
    var settingsLabel: String { self == .ticktick ? "TickTick" : "Apple Reminders" }

    private static let key = "taskBackend"

    /// Nil until the user picks one (a fresh install asks).
    static var chosen: TaskBackend? {
        get { UserDefaults.standard.string(forKey: key).flatMap(TaskBackend.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: key) }
    }
}

// MARK: - Apple Reminders (EventKit)

enum RemindersError: LocalizedError {
    case noAccess
    case noList

    var errorDescription: String? {
        switch self {
        case .noAccess: return "Kaya can't see your Reminders. Allow it in System Settings → Privacy & Security → Reminders."
        case .noList: return "There's no Reminders list to add to. Make one in the Reminders app first."
        }
    }
}

final class RemindersClient: @unchecked Sendable {
    let store = EKEventStore()

    /// Settings → "New reminders go to". Empty means the user's default Reminders list.
    static let targetListKey = "remindersListID"

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    var undecided: Bool { EKEventStore.authorizationStatus(for: .reminder) == .notDetermined }
    var denied: Bool { !hasAccess && !undecided }

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToReminders()) ?? false
    }

    /// Every Reminders list on this Mac (iCloud, Exchange…), by name.
    var lists: [EKCalendar] {
        guard hasAccess else { return [] }
        return store.calendars(for: .reminder).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var defaultListName: String? { hasAccess ? store.defaultCalendarForNewReminders()?.title : nil }

    /// Open reminders from every list. Only dated ones unless `includeUndated`.
    func fetchTasks(includeUndated: Bool = false) async throws -> [KTask] {
        guard hasAccess else { throw RemindersError.noAccess }
        store.refreshSourcesIfNecessary()
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { (cont: CheckedContinuation<[KTask], Never>) in
            store.fetchReminders(matching: pred) { found in
                let tasks: [KTask] = (found ?? []).compactMap { r in
                    guard !r.isCompleted else { return nil }
                    let (due, allDay) = Self.due(r)
                    if due == nil && !includeUndated { return nil }
                    let title = (r.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    return KTask(id: r.calendarItemIdentifier, projectId: r.calendar?.calendarIdentifier ?? "",
                                 projectName: r.calendar?.title ?? "",
                                 title: title.isEmpty ? "Untitled reminder" : title,
                                 due: due, isAllDay: allDay, priority: Self.priority(r.priority))
                }
                cont.resume(returning: tasks)
            }
        }
    }

    /// A reminder with a day but no time is all-day.
    private static func due(_ r: EKReminder) -> (Date?, Bool) {
        guard let c = r.dueDateComponents else { return (nil, false) }
        let allDay = c.hour == nil
        var plain = DateComponents()
        plain.year = c.year; plain.month = c.month; plain.day = c.day
        if !allDay { plain.hour = c.hour; plain.minute = c.minute ?? 0 }
        var cal = Calendar.current
        if !allDay, let tz = c.timeZone { cal.timeZone = tz }
        return (cal.date(from: plain), allDay)
    }

    /// Reminders uses 1–4 high, 5 medium, 6–9 low, 0 none; Kaya uses TickTick's 5 / 3 / 1 / 0.
    private static func priority(_ p: Int) -> Int {
        switch p {
        case 1...4: return 5
        case 5: return 3
        case 6...9: return 1
        default: return 0
        }
    }

    func complete(_ task: KTask) throws {
        guard hasAccess else { throw RemindersError.noAccess }
        guard let r = store.calendarItem(withIdentifier: task.id) as? EKReminder else { return }  // already gone
        r.isCompleted = true
        try store.save(r, commit: true)
    }

    /// The list a new reminder goes to: the one the user named, else the one picked in Settings,
    /// else their default list. `missing` is set when they named a list Kaya can't add to
    /// (it doesn't exist, or it's read-only).
    func targetList(named name: String?) -> (list: EKCalendar?, missing: String?) {
        let fallback: EKCalendar? = {
            if let id = UserDefaults.standard.string(forKey: Self.targetListKey), !id.isEmpty,
               let c = store.calendar(withIdentifier: id), c.allowsContentModifications { return c }
            return store.defaultCalendarForNewReminders()
        }()
        guard let wanted = name?.trimmingCharacters(in: .whitespacesAndNewlines), !wanted.isEmpty else {
            return (fallback, nil)
        }
        // Lists in the same account as the default list come first, so a name shared across accounts
        // (iCloud and Exchange both having "Groceries") resolves the same way every time.
        let home = store.defaultCalendarForNewReminders()?.source?.sourceIdentifier
        let all = store.calendars(for: .reminder).filter(\.allowsContentModifications).sorted {
            let a = $0.source?.sourceIdentifier == home, b = $1.source?.sourceIdentifier == home
            return a != b ? a : $0.calendarIdentifier < $1.calendarIdentifier
        }
        func norm(_ s: String) -> String {
            s.lowercased().replacingOccurrences(of: "^(my|the)\\s+|\\s+list$", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
        let w = norm(wanted)
        if let hit = all.first(where: { $0.title.caseInsensitiveCompare(wanted) == .orderedSame })
            ?? all.first(where: { norm($0.title) == w })
            ?? all.first(where: { norm($0.title) == w + "s" || norm($0.title) + "s" == w }) {
            return (hit, nil)
        }
        return (fallback, wanted)
    }

    /// Adds a reminder. A timed one alerts at its due time; an all-day one gets the Reminders app's
    /// usual all-day notification. Returns the name of the list it went to.
    @discardableResult
    func createTask(title: String, due: Date?, isAllDay: Bool, list: EKCalendar?) throws -> String {
        guard hasAccess else { throw RemindersError.noAccess }
        guard let list else { throw RemindersError.noList }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = list
        if let due {
            let cal = Calendar.current
            if isAllDay {
                r.dueDateComponents = cal.dateComponents([.year, .month, .day], from: due)
            } else {
                var c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                c.timeZone = .current
                r.dueDateComponents = c
                r.addAlarm(EKAlarm(absoluteDate: due))
            }
        }
        try store.save(r, commit: true)
        return list.title
    }

    static func openApp() {
        let ws = NSWorkspace.shared
        if let url = ws.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            ws.openApplication(at: url, configuration: .init())
        }
    }
}
