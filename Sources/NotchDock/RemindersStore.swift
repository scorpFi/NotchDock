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
    let incompleteCount: Int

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
    let isOverdue: Bool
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
    private let calendar = Calendar.current
    private var storeChangeObserver: Any?

    init(eventStore: EKEventStore = EKEventStore()) {
        self.eventStore = eventStore
        refreshAuthorizationStatus()
        storeChangeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reloadReminders()
            }
        }
    }

    var filteredReminders: [ReminderItem] {
        switch selectedFilter {
        case .all:
            return allIncomplete
        case .today:
            return allIncomplete.filter { $0.isDueToday || $0.isOverdue }
        case .scheduled:
            return allIncomplete.filter { $0.dueDate != nil }
        case .list(let listID):
            return allIncomplete.filter { $0.listID == listID }
        }
    }

    var todayCount: Int {
        allIncomplete.filter { $0.isDueToday || $0.isOverdue }.count
    }

    var scheduledCount: Int {
        allIncomplete.filter { $0.dueDate != nil }.count
    }

    var selectedFilterTitle: String {
        switch selectedFilter {
        case .all: return "All Reminders"
        case .today: return "Today"
        case .scheduled: return "Scheduled"
        case .list(let id):
            return lists.first(where: { $0.id == id })?.title ?? "Reminders"
        }
    }

    func refreshAuthorizationStatus() {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        Self.logAuth("Reminders status rawValue=\(status.rawValue)")
        switch status {
        case .fullAccess, .authorized:
            authState = .authorized
        case .notDetermined:
            authState = .notDetermined
        case .denied, .restricted, .writeOnly:
            authState = .denied
        @unknown default:
            authState = .denied
        }
        reloadReminders()
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            do {
                let granted = try await eventStore.requestFullAccessToReminders()
                Self.logAuth("Reminders requestFullAccess granted=\(granted)")
                eventStore.reset()
                if granted {
                    authState = .authorized
                    reloadReminders()
                } else {
                    refreshAuthorizationStatus()
                }
            } catch {
                Self.logAuth("Reminders requestFullAccess error=\(error.localizedDescription)")
                refreshAuthorizationStatus()
            }
        }
    }

    private static func logAuth(_ message: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/notchdock_auth.log")
        if let data = line.data(using: .utf8) {
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: url)
            }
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

    private var fetchVersion = 0

    func reloadReminders() {
        fetchVersion += 1
        let version = fetchVersion
        guard authState == .authorized else {
            allIncomplete = []
            lists = []
            return
        }

        isLoading = true
        let store = eventStore
        Task { [weak self] in
            let (items, listSummaries) = await Self.fetchIncompleteReminders(from: store)
            guard let self, self.fetchVersion == version else { return }
            self.allIncomplete = items
            self.lists = listSummaries
            self.isLoading = false
        }
    }

    private static func fetchIncompleteReminders(
        from store: EKEventStore
    ) async -> ([ReminderItem], [ReminderListSummary]) {
        let reminderCalendars = store.calendars(for: .reminder)
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: nil,
            calendars: reminderCalendars
        )

        // EventKit can call back on a background queue. Only pass value types back to the UI.
        let items: [ReminderItem] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { @Sendable fetched in
                continuation.resume(returning: Self.reminderItems(from: fetched ?? []))
            }
        }

        var countsByList: [String: Int] = [:]
        for item in items {
            countsByList[item.listID, default: 0] += 1
        }

        let listSummaries: [ReminderListSummary] = reminderCalendars.map { list in
            let rgb = Self.rgbComponents(from: list.cgColor)
            return ReminderListSummary(
                id: list.calendarIdentifier,
                title: list.title,
                colorRed: rgb.r,
                colorGreen: rgb.g,
                colorBlue: rgb.b,
                incompleteCount: countsByList[list.calendarIdentifier] ?? 0
            )
        }

        return (items, listSummaries)
    }

    nonisolated static func reminderItems(from ekReminders: [EKReminder]) -> [ReminderItem] {
        let now = Date()
        let cal = Calendar.current

        return ekReminders.map { rem in
            let rgb = Self.rgbComponents(from: rem.calendar.cgColor)
            let due = rem.dueDateComponents.flatMap { cal.date(from: $0) }
            let timed = rem.dueDateComponents?.hour != nil
            let isDueToday = due.map { cal.isDateInToday($0) } ?? false
            let isOverdue: Bool
            if let due {
                isOverdue = due < (timed ? now : cal.startOfDay(for: now))
            } else {
                isOverdue = false
            }
            return ReminderItem(
                id: rem.calendarItemIdentifier,
                title: rem.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? rem.title!
                    : "Untitled Reminder",
                notes: rem.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
                dueDate: due,
                timed: timed,
                editable: rem.calendar.allowsContentModifications,
                repeats: rem.hasRecurrenceRules,
                isOverdue: isOverdue,
                isDueToday: isDueToday,
                priority: rem.priority,
                listID: rem.calendar.calendarIdentifier,
                listTitle: rem.calendar.title,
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
        guard let item = eventStore.calendarItem(withIdentifier: id) as? EKReminder,
              !item.isCompleted, item.calendar.allowsContentModifications else {
            actionError = "Reminder unavailable. Refresh your lists."
            return
        }
        actionError = nil
        draft = Self.editDraft(for: item)
    }

    nonisolated static func editDraft(for item: EKReminder) -> ScheduleDraft {
        let due = item.dueDateComponents
        return ScheduleDraft(id: item.calendarItemIdentifier, modified: item.lastModifiedDate, title: item.title ?? "",
                              notes: item.notes ?? "", destination: item.calendar.calendarIdentifier,
                              date: due.flatMap { Calendar.current.date(from: $0) } ?? Date(),
                              timed: due?.hour != nil, scheduled: due != nil, priority: item.priority,
                              repeatingReminder: item.hasRecurrenceRules)
    }

    func saveReminder(_ value: ScheduleDraft) -> String? {
        saveReminder(value, followResult: true)
    }

    func saveReminder(_ value: ScheduleDraft, followResult: Bool) -> String? {
        guard authState == .authorized, !value.cleanTitle.isEmpty,
              let list = eventStore.calendar(withIdentifier: value.destination),
              list.allowsContentModifications else { return "Choose a writable list and enter a title." }
        let item: EKReminder
        if let id = value.id {
            guard let current = eventStore.calendarItem(withIdentifier: id) as? EKReminder,
                  !current.isCompleted, current.calendar.allowsContentModifications,
                  current.hasRecurrenceRules == value.repeatingReminder,
                  current.lastModifiedDate == value.modified else { return "Reminder changed. Reopen it to edit." }
            if current.hasRecurrenceRules {
                guard current.calendar.calendarIdentifier == value.destination, value.scheduled else {
                    return "Keep the list and a due date for this repeating reminder."
                }
            }
            item = current
        } else {
            item = EKReminder(eventStore: eventStore)
        }
        if value.id == nil || item.calendar.calendarIdentifier != value.destination { item.calendar = list }
        item.title = value.cleanTitle
        item.notes = value.notes.isEmpty ? nil : value.notes
        item.priority = value.priority
        let existing = item.dueDateComponents.flatMap { calendar.date(from: $0) }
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

    func completeReminder(id: String) {
        guard authState == .authorized, let item = eventStore.calendarItem(withIdentifier: id) as? EKReminder,
              item.calendar.allowsContentModifications, !item.isCompleted else {
            actionError = "Cannot complete this reminder."
            return
        }
        item.isCompleted = true
        item.completionDate = Date()
        do {
            try eventStore.save(item, commit: true)
            actionError = nil
            allIncomplete.removeAll { $0.id == id }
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
