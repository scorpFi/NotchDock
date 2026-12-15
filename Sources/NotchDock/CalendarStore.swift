import AppKit
import Combine
@preconcurrency import EventKit
import SwiftUI

enum CalendarAuthState: Equatable {
    case notDetermined
    case authorized
    case denied
}

struct CalendarEventItem: Identifiable, Hashable, Sendable {
    let id: String
    let editID: String?
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarTitle: String
    let location: String?
    let meetingURL: URL?
    let colorRed: Double
    let colorGreen: Double
    let colorBlue: Double

    var swiftUIColor: Color {
        Color(red: colorRed, green: colorGreen, blue: colorBlue)
    }

    var timeLabel: String {
        if isAllDay {
            return "All Day"
        }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return "\(formatter.string(from: startDate)) - \(formatter.string(from: endDate))"
    }
}

@MainActor
final class CalendarStore: ObservableObject {
    @Published private(set) var authState: CalendarAuthState = .notDetermined
    @Published var selectedDate: Date = Date()
    @Published var displayedMonth: Date = Date()
    struct SearchEntry {
        let title: String
        let location: String
        let date: Date
    }
    private(set) var monthIndex: [SearchEntry] = []
    @Published private(set) var todayEvents: [CalendarEventItem] = []
    @Published private(set) var selectedDayEvents: [CalendarEventItem] = []
    @Published private(set) var monthEventDots: [Date: [Color]] = [:]
    @Published private(set) var isLoading: Bool = false

    @Published var draft: ScheduleDraft?
    @Published var actionError: String?
    var destinations: [ScheduleDestination] { eventStore.destinations(for: .event) }

    private static func canEdit(_ event: EKEvent) -> Bool {
        // EventKit can populate occurrenceDate even for a one-off event.
        event.calendar.allowsContentModifications && !event.hasAttendees &&
            !event.hasRecurrenceRules && !event.isDetached
    }

    func newEvent() {
        let now = Date()
        let hour = calendar.isDateInToday(selectedDate) ? min(23, calendar.component(.hour, from: now) + 1) : 9
        let start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: selectedDate) ?? selectedDate
        let target = eventStore.defaultCalendarForNewEvents?.calendarIdentifier
        let choices = destinations
        draft = ScheduleDraft(destination: choices.first { $0.id == target }?.id ?? choices.first?.id ?? "",
                              date: start, end: start.addingTimeInterval(3600), timed: true)
    }

    func editEvent(_ item: CalendarEventItem) {
        guard let id = item.editID, let event = eventStore.event(withIdentifier: id),
              Self.canEdit(event) else {
            actionError = "Event unavailable. Refresh your calendar."
            return
        }
        draft = ScheduleDraft(id: id, modified: event.lastModifiedDate, title: event.title ?? "",
                              notes: event.notes ?? "", destination: event.calendar.calendarIdentifier,
                              date: event.startDate, end: event.isAllDay ? event.endDate.addingTimeInterval(-1) : event.endDate,
                              timed: !event.isAllDay, location: event.location ?? "")
    }

    func saveEvent(_ value: ScheduleDraft) -> String? {
        guard authState == .authorized, !value.cleanTitle.isEmpty, let interval = value.eventInterval,
              let target = eventStore.calendar(withIdentifier: value.destination),
              target.allowsContentModifications else { return "Check the calendar, title and times." }
        let event: EKEvent
        if let id = value.id {
            guard let current = eventStore.event(withIdentifier: id), Self.canEdit(current),
                  current.calendar.calendarIdentifier == value.destination,
                  current.lastModifiedDate == value.modified else { return "Event changed. Reopen it to edit." }
            event = current
        } else {
            event = EKEvent(eventStore: eventStore)
            event.calendar = target
        }
        event.title = value.cleanTitle
        if (event.location ?? "") != value.location { event.location = value.location }
        event.notes = value.notes.isEmpty ? nil : value.notes
        event.isAllDay = !value.timed
        event.startDate = interval.start
        event.endDate = interval.end
        do {
            try eventStore.save(event, span: .thisEvent, commit: true)
            actionError = nil
            draft = nil
            selectDate(interval.start)
            reloadEvents()
            return nil
        } catch {
            event.rollback()
            return error.localizedDescription
        }
    }

    private let eventStore: EKEventStore
    private let calendar = Calendar.current
    private var storeChangeObserver: Any?

    init(eventStore: EKEventStore = EKEventStore()) {
        self.eventStore = eventStore
        let now = Date()
        self.selectedDate = calendar.startOfDay(for: now)
        self.displayedMonth = Self.startOfMonth(for: now, calendar: calendar)
        refreshAuthorizationStatus()

        storeChangeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reloadEvents()
            }
        }
    }

    func refreshAuthorizationStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        Self.logAuth("Calendar status rawValue=\(status.rawValue)")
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
        reloadEvents()
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            do {
                let granted = try await eventStore.requestFullAccessToEvents()
                Self.logAuth("Calendar requestFullAccess granted=\(granted)")
                eventStore.reset()
                if granted {
                    authState = .authorized
                    reloadEvents()
                } else {
                    refreshAuthorizationStatus()
                }
            } catch {
                Self.logAuth("Calendar requestFullAccess error=\(error.localizedDescription)")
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

    func openSystemCalendarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAppleCalendarApp() {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func selectDate(_ date: Date) {
        let day = calendar.startOfDay(for: date)
        selectedDate = day
        let monthStart = Self.startOfMonth(for: day, calendar: calendar)
        if monthStart != displayedMonth {
            displayedMonth = monthStart
            if authState == .authorized { reloadMonthDots() }
        }
        guard authState == .authorized else { return }
        selectedDayEvents = calendar.isDateInToday(day) ? todayEvents : events(on: day)
    }

    func goToToday() {
        selectDate(Date())
    }

    func shiftMonth(by offset: Int) {
        guard let next = calendar.date(byAdding: .month, value: offset, to: displayedMonth) else { return }
        selectDate(next)
    }

    func reloadEvents() {
        guard authState == .authorized else {
            monthIndex = []
            todayEvents = []
            selectedDayEvents = []
            monthEventDots = [:]
            return
        }
        isLoading = true
        selectedDayEvents = events(on: selectedDate)
        todayEvents = calendar.isDateInToday(selectedDate) ? selectedDayEvents : events(on: Date())
        reloadMonthDots()
        isLoading = false
    }

    private func events(on date: Date) -> [CalendarEventItem] {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
        let ekEvents = eventStore.events(matching: predicate)
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay {
                    return lhs.isAllDay && !rhs.isAllDay
                }
                return lhs.startDate < rhs.startDate
            }

        return ekEvents.map { Self.makeItem(from: $0) }
    }

    private func reloadMonthDots() {
        guard let rangeStart = calendar.date(byAdding: .day, value: -7, to: displayedMonth),
              let nextMonth = calendar.date(byAdding: .month, value: 1, to: displayedMonth),
              let rangeEnd = calendar.date(byAdding: .day, value: 14, to: nextMonth) else {
            return
        }

        let predicate = eventStore.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: nil)
        let ekEvents = eventStore.events(matching: predicate)

        monthIndex = ekEvents.map {
            SearchEntry(title: $0.title ?? "Untitled", location: $0.location ?? "", date: $0.startDate)
        }.sorted { $0.date < $1.date }

        var dotsByDay: [Date: [Color]] = [:]
        for event in ekEvents {
            let color = Self.swiftUIColor(from: event.calendar.cgColor)
            let startDay = calendar.startOfDay(for: event.startDate)
            let rawEnd = calendar.startOfDay(for: event.endDate.addingTimeInterval(-1))
            let endDay = max(startDay, rawEnd)

            var cursor = max(startDay, rangeStart)
            while cursor <= endDay && cursor < rangeEnd {
                var list = dotsByDay[cursor] ?? []
                if list.count < 3 {
                    list.append(color)
                    dotsByDay[cursor] = list
                }
                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = nextDay
            }
        }
        monthEventDots = dotsByDay
    }

    private static func makeItem(from event: EKEvent) -> CalendarEventItem {
        let rgb = rgbComponents(from: event.calendar.cgColor)
        let detectedURL = extractMeetingURL(from: event)
        let stableID = "\(event.eventIdentifier ?? UUID().uuidString)-\(event.startDate.timeIntervalSince1970)"
        return CalendarEventItem(
            id: stableID,
            editID: canEdit(event) ? event.eventIdentifier : nil,
            title: event.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? event.title!
                : "Untitled Event",
            startDate: event.startDate,
            endDate: event.endDate,
            isAllDay: event.isAllDay,
            calendarTitle: event.calendar.title,
            location: event.location?.trimmingCharacters(in: .whitespacesAndNewlines),
            meetingURL: detectedURL,
            colorRed: rgb.r,
            colorGreen: rgb.g,
            colorBlue: rgb.b
        )
    }

    private static func extractMeetingURL(from event: EKEvent) -> URL? {
        if let url = event.url, ["http", "https"].contains(url.scheme?.lowercased()) {
            return url
        }
        let haystack = [event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard !haystack.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(haystack.startIndex..<haystack.endIndex, in: haystack)
        for match in detector.matches(in: haystack, options: [], range: range) {
            if let url = match.url,
               let host = url.host?.lowercased(),
               (host.contains("zoom.us") || host.contains("meet.google.com") || host.contains("teams.microsoft.com") || host.contains("webex.com")) {
                return url
            }
        }
        return nil
    }

    private static func rgbComponents(from cgColor: CGColor?) -> (r: Double, g: Double, b: Double) {
        guard let cgColor,
              let nsColor = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else {
            return (0.29, 0.62, 1.0)
        }
        return (Double(nsColor.redComponent), Double(nsColor.greenComponent), Double(nsColor.blueComponent))
    }

    private static func swiftUIColor(from cgColor: CGColor?) -> Color {
        let rgb = rgbComponents(from: cgColor)
        return Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    private static func startOfMonth(for date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? calendar.startOfDay(for: date)
    }
}
