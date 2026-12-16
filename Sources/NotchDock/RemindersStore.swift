import AppKit
import Combine
@preconcurrency import EventKit
import SwiftUI

enum RemindersAuthState: Equatable {
    case notDetermined
    case authorized
    case denied
}

enum ReminderFilter: Hashable {
    case today
    case scheduled
    case all
    case list(String)
}

struct ReminderListSummary: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let colorRed: Double
    let colorGreen: Double
    let colorBlue: Double
    var incompleteCount: Int

    var swiftUIColor: Color {
        Color(red: colorRed, green: colorGreen, blue: colorBlue)
    }
}

struct ReminderItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let notes: String?
    let dueDate: Date?
    let timed: Bool
    let editable: Bool
    let repeats: Bool
    let modified: Date?
    let isDueToday: Bool
    let priority: Int
    let listID: String
    let listTitle: String
    let colorRed: Double
    let colorGreen: Double
    let colorBlue: Double

    var swiftUIColor: Color {
        Color(red: colorRed, green: colorGreen, blue: colorBlue)
    }

    var isOverdue: Bool { isOverdue(at: Date()) }

    func isOverdue(at now: Date) -> Bool {
        guard let dueDate else { return false }
        return dueDate < (timed ? now : Calendar.current.startOfDay(for: now))
    }

    var dueLabel: String? {
        guard let dueDate else { return nil }
        let cal = Calendar.current
        let day: String
        if cal.isDateInToday(dueDate) { day = "Today" }
        else if cal.isDateInTomorrow(dueDate) { day = "Tomorrow" }
        else if cal.isDateInYesterday(dueDate) { day = "Yesterday" }
        else { day = dueDate.formatted(date: .abbreviated, time: .omitted) }
        return timed ? day + ", " + dueDate.formatted(date: .omitted, time: .shortened) : day
    }
}

@MainActor
final class RemindersStore: ObservableObject {
    @Published private(set) var authState: RemindersAuthState = .notDetermined
    @Published var selectedFilter: ReminderFilter = .all
    @Published private(set) var allIncomplete: [ReminderItem] = []
    @Published private(set) var lists: [ReminderListSummary] = []
    @Published private(set) var isLoading: Bool = false

    private let eventStore: EKEventStore
    private var calendar: Calendar { .current }
    private var storeChangeObserver: AnyCancellable?

    init(eventStore: EKEventStore = EKEventStore(), automaticRefresh: Bool = true) {
        self.eventStore = eventStore
        guard automaticRefresh else { return }
        refreshAuthorizationStatus()
        storeChangeObserver = eventStore.observeSchedule { [weak self] in
            self?.refreshAuthorizationStatus()
        }
    }

    // Cache these once per fetch. The Today drawer also redraws as the timer ticks.
    private(set) var todayReminders: [ReminderItem] = []
    private(set) var scheduledCount = 0
    private var loadedDay = Calendar.current.startOfDay(for: Date())

    private func replaceReminders(_ items: [ReminderItem]) {
        let now = Date()
        loadedDay = calendar.startOfDay(for: now)
        let tomorrow = calendar.dateInterval(of: .day, for: now)?.end ?? now
        // The fetch sorts dated items first, in chronological order.
        todayReminders = Array(items.prefix { ($0.dueDate ?? .distantFuture) < tomorrow })
        scheduledCount = items.firstIndex { $0.dueDate == nil } ?? items.count
        allIncomplete = items
    }

    var filteredReminders: [ReminderItem] {
        switch selectedFilter {
        case .all:
            return allIncomplete
        case .today:
            return todayReminders
        case .scheduled:
            return allIncomplete.filter { $0.dueDate != nil }
        case .list(let listID):
            return allIncomplete.filter { $0.listID == listID }
        }
    }

    var todayCount: Int { todayReminders.count }

    var selectedFilterTitle: String {
        switch selectedFilter {
        case .all: return "All Reminders"
        case .today: return "Today"
        case .scheduled: return "Scheduled"
        case .list(let id):
            return lists.first(where: { $0.id == id })?.title ?? "Reminders"
        }
    }

    func refreshAuthorizationStatus(force: Bool = true) {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        let next: RemindersAuthState
        switch status {
        case .fullAccess, .authorized:
            next = .authorized
        case .notDetermined:
            next = .notDetermined
        case .denied, .restricted, .writeOnly:
            next = .denied
        @unknown default:
            next = .denied
        }
        guard force || authState != next || !calendar.isDateInToday(loadedDay) else { return }
        if authState != next { authState = next }
        reloadReminders()
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            do {
                _ = try await eventStore.requestFullAccessToReminders()
            } catch {
                actionError = error.localizedDescription
            }
            refreshAuthorizationStatus()
        }
    }

    func openSystemRemindersSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAppleRemindersApp() {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private var fetchRequest: Any?
    private var fetchVersion = 0

    func reloadReminders() {
        fetchVersion += 1
        let version = fetchVersion
        if let request = fetchRequest {
            eventStore.cancelFetchRequest(request)
            fetchRequest = nil
        }
        guard authState == .authorized else {
            replaceReminders([])
            lists = []
            isLoading = false
            return
        }

        let sources = eventStore.calendars(for: .reminder)
        // Keep a value snapshot. A sync or permission change can invalidate the calendars
        // before the background fetch returns.
        let summaries = sources.map { list in
            let rgb = Self.rgbComponents(from: list.cgColor)
            return ReminderListSummary(
                id: list.calendarIdentifier, title: list.title,
                colorRed: rgb.r, colorGreen: rgb.g, colorBlue: rgb.b, incompleteCount: 0
            )
        }
        if case .list(let id) = selectedFilter, !summaries.contains(where: { $0.id == id }) {
            selectedFilter = .all
        }
        guard !sources.isEmpty else {
            replaceReminders([])
            lists = []
            isLoading = false
            return
        }

        isLoading = true
        let predicate = eventStore.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: sources
        )
        // Cancelling an EventKit fetch suppresses its callback, so never suspend a
        // checked continuation here. A callback already running can still arrive late.
        fetchRequest = eventStore.fetchReminders(matching: predicate) { @Sendable [weak self] fetched in
            let items = Self.reminderItems(from: fetched ?? [])
            var counts: [String: Int] = [:]
            for item in items { counts[item.listID, default: 0] += 1 }
            let lists = summaries.map { summary in
                var list = summary
                list.incompleteCount = counts[list.id, default: 0]
                return list
            }
            Task { @MainActor in
                guard let self, self.fetchVersion == version else { return }
                self.fetchRequest = nil
                self.replaceReminders(items)
                self.lists = lists
                self.isLoading = false
            }
        }
    }

    nonisolated static func reminderItems(from ekReminders: [EKReminder]) -> [ReminderItem] {
        let cal = Calendar.current
        var seen = Set<String>()
        return ekReminders.compactMap { rem -> ReminderItem? in
            guard let list = rem.calendar, !rem.isCompleted,
                  seen.insert(rem.calendarItemIdentifier).inserted else { return nil }
            let rgb = Self.rgbComponents(from: list.cgColor)
            let parts = rem.dueDateComponents
            let due = parts.flatMap(ScheduleDraft.reminderDate)
            let title = rem.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return ReminderItem(
                id: rem.calendarItemIdentifier,
                title: title.isEmpty ? "Untitled Reminder" : title,
                notes: rem.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
                dueDate: due,
                timed: parts?.hour != nil,
                editable: list.allowsContentModifications,
                repeats: rem.hasRecurrenceRules,
                modified: rem.lastModifiedDate,
                isDueToday: due.map { cal.isDateInToday($0) } ?? false,
                priority: rem.priority,
                listID: list.calendarIdentifier,
                listTitle: list.title,
                colorRed: rgb.r,
                colorGreen: rgb.g,
                colorBlue: rgb.b
            )
        }
        .sorted { lhs, rhs in
            switch (lhs.dueDate, rhs.dueDate) {
            case let (l?, r?):
                if l != r { return l < r }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    @Published var draft: ScheduleDraft?
    @Published var quickTitle = ""
    @Published var actionError: String?
    var destinations: [ScheduleDestination] { eventStore.destinations(for: .reminder) }

    var defaultListAvailable: Bool {
        eventStore.defaultCalendarForNewReminders()?.allowsContentModifications == true
    }

    func newReminder(in filter: ReminderFilter? = nil) -> ScheduleDraft {
        let selectedFilter = filter ?? self.selectedFilter
        let preferred: String?
        if case .list(let id) = selectedFilter { preferred = id }
        else { preferred = eventStore.defaultCalendarForNewReminders()?.calendarIdentifier }
        let choices = destinations
        return ScheduleDraft(title: quickTitle, destination: choices.first { $0.id == preferred }?.id ?? choices.first?.id ?? "",
                             scheduled: selectedFilter == .today || selectedFilter == .scheduled)
    }

    func editReminder(_ id: String) {
        guard authState == .authorized, let item = eventStore.calendarItem(withIdentifier: id) as? EKReminder,
              !item.isCompleted, item.calendar?.allowsContentModifications == true else {
            actionError = "Reminder unavailable. Refresh your lists."
            return
        }
        actionError = nil
        draft = Self.editDraft(for: item)
    }

    nonisolated static func editDraft(for item: EKReminder) -> ScheduleDraft {
        let due = item.dueDateComponents
        return ScheduleDraft(id: item.calendarItemIdentifier, modified: item.lastModifiedDate, title: item.title ?? "",
                              notes: item.notes ?? "", destination: item.calendar?.calendarIdentifier ?? "",
                              date: due.flatMap(ScheduleDraft.reminderDate) ?? Date(),
                              timed: due?.hour != nil, scheduled: due != nil, priority: item.priority,
                              repeatingReminder: item.hasRecurrenceRules, dueTimeZone: due?.timeZone)
    }

    func saveReminder(_ value: ScheduleDraft) -> String? {
        saveReminder(value, followResult: true)
    }

    func saveReminder(_ value: ScheduleDraft, followResult: Bool) -> String? {
        guard authState == .authorized, !value.cleanTitle.isEmpty,
              let list = eventStore.calendar(withIdentifier: value.destination),
              list.allowedEntityTypes.contains(.reminder), list.allowsContentModifications else { return "Choose a writable list and enter a title." }
        let item: EKReminder
        if let id = value.id {
            guard let current = eventStore.calendarItem(withIdentifier: id) as? EKReminder,
                  !current.isCompleted, let source = current.calendar, source.allowsContentModifications,
                  current.hasRecurrenceRules == value.repeatingReminder,
                  current.lastModifiedDate == value.modified else { return "Reminder changed. Reopen it to edit." }
            if current.hasRecurrenceRules {
                guard source.calendarIdentifier == value.destination, value.scheduled else {
                    return "Keep the list and a due date for this repeating reminder."
                }
            }
            item = current
        } else {
            item = EKReminder(eventStore: eventStore)
        }
        if value.id == nil || item.calendar?.calendarIdentifier != value.destination { item.calendar = list }
        item.title = value.cleanTitle
        item.notes = value.notes.isEmpty ? nil : value.notes
        item.priority = value.priority
        let existing = item.dueDateComponents.flatMap(ScheduleDraft.reminderDate)
        if existing != (value.scheduled ? value.date : nil) || (item.dueDateComponents?.hour != nil) != value.timed {
            item.dueDateComponents = value.due
        }
        do {
            try eventStore.save(item, commit: true)
            if !followResult { reloadReminders(); return nil }
            if value.id == nil { quickTitle = "" }
            draft = nil
            actionError = nil
            if case .list = selectedFilter { selectedFilter = .list(value.destination) }
            if selectedFilter == .today && (!value.scheduled || calendar.compare(value.date, to: Date(), toGranularity: .day) == .orderedDescending) {
                selectedFilter = value.scheduled ? .scheduled : .all
            }
            if selectedFilter == .scheduled && !value.scheduled { selectedFilter = .all }
            reloadReminders()
            return nil
        } catch {
            item.rollback()
            return error.localizedDescription
        }
    }

    func completeReminder(_ displayed: ReminderItem) {
        // A second click on a repeating item must not complete its next occurrence.
        guard displayed.editable, allIncomplete.contains(displayed) else { return }
        guard authState == .authorized,
              let item = eventStore.calendarItem(withIdentifier: displayed.id) as? EKReminder,
              item.calendar?.allowsContentModifications == true, !item.isCompleted,
              item.lastModifiedDate == displayed.modified,
              item.dueDateComponents.flatMap(ScheduleDraft.reminderDate) == displayed.dueDate else {
            actionError = "Reminder changed or is unavailable. Check your list."
            reloadReminders()
            return
        }
        item.completionDate = Date()
        do {
            try eventStore.save(item, commit: true)
            actionError = nil
            replaceReminders(allIncomplete.filter { $0.id != displayed.id })
            reloadReminders()
        } catch {
            item.rollback()
            actionError = error.localizedDescription
        }
    }

    private nonisolated static func rgbComponents(from cgColor: CGColor?) -> (r: Double, g: Double, b: Double) {
        guard let cgColor,
              let nsColor = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else {
            return (1.0, 0.58, 0.0)
        }
        return (Double(nsColor.redComponent), Double(nsColor.greenComponent), Double(nsColor.blueComponent))
    }
}
