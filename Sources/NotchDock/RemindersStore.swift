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
        if cal.isDateInToday(dueDate) {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            let comps = cal.dateComponents([.hour, .minute], from: dueDate)
            if comps.hour == 0 && comps.minute == 0 {
                return "Today"
            }
            return "Today, \(formatter.string(from: dueDate))"
        }
        if cal.isDateInTomorrow(dueDate) {
            return "Tomorrow"
        }
        if cal.isDateInYesterday(dueDate) {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: dueDate)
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
            reloadReminders()
        case .notDetermined:
            authState = .notDetermined
        case .denied, .restricted, .writeOnly:
            authState = .denied
        @unknown default:
            authState = .denied
        }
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

    func reloadReminders() {
        guard authState == .authorized else {
            allIncomplete = []
            lists = []
            return
        }

        isLoading = true
        let store = eventStore
        Task { [weak self] in
            let (items, listSummaries) = await Self.fetchIncompleteReminders(from: store)
            guard let self else { return }
            self.allIncomplete = items
            self.lists = listSummaries
            self.isLoading = false
        }
    }

    private nonisolated static func fetchIncompleteReminders(
        from store: EKEventStore
    ) async -> ([ReminderItem], [ReminderListSummary]) {
        let reminderCalendars = store.calendars(for: .reminder)
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: nil,
            calendars: reminderCalendars
        )

        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { fetched in
                let ekReminders = fetched ?? []
                let now = Date()
                let cal = Calendar.current

                let items: [ReminderItem] = ekReminders.map { rem in
                    let rgb = Self.rgbComponents(from: rem.calendar.cgColor)
                    let due = rem.dueDateComponents.flatMap { cal.date(from: $0) }
                    let isDueToday = due.map { cal.isDateInToday($0) } ?? false
                    let isOverdue: Bool
                    if let due {
                        isOverdue = !isDueToday && due < cal.startOfDay(for: now)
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

                continuation.resume(returning: (items, listSummaries))
            }
        }
    }

    func completeReminder(id: String) {
        guard authState == .authorized else { return }
        guard let item = eventStore.calendarItem(withIdentifier: id) as? EKReminder else { return }
        item.isCompleted = true
        item.completionDate = Date()
        do {
            try eventStore.save(item, commit: true)
            allIncomplete.removeAll { $0.id == id }
            reloadReminders()
        } catch {
            reloadReminders()
        }
    }

    func addReminder(title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, authState == .authorized else { return }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = trimmed

        switch selectedFilter {
        case .list(let listID):
            reminder.calendar = eventStore.calendar(withIdentifier: listID)
                ?? eventStore.defaultCalendarForNewReminders()
        case .today:
            reminder.calendar = eventStore.defaultCalendarForNewReminders()
            reminder.dueDateComponents = calendar.dateComponents([.year, .month, .day], from: Date())
        case .all, .scheduled:
            reminder.calendar = eventStore.defaultCalendarForNewReminders()
        }

        do {
            try eventStore.save(reminder, commit: true)
            reloadReminders()
        } catch {
            reloadReminders()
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
