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
        return "\(startDate.formatted(date: .omitted, time: .shortened)) - \(endDate.formatted(date: .omitted, time: .shortened))"
    }
}

@MainActor
final class CalendarStore: ObservableObject {
    @Published private(set) var authState: CalendarAuthState = .notDetermined
    @Published var selectedDate: Date = Date()
    @Published var displayedMonth: Date = Date()
    struct SearchEntry: Sendable {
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

    nonisolated static func canEdit(_ event: EKEvent) -> Bool {
        // EventKit can populate occurrenceDate even for a one-off event.
        event.calendar?.allowsContentModifications == true && !event.hasAttendees &&
            !event.hasRecurrenceRules && !event.isDetached
    }

    nonisolated static func suggestedStart(on day: Date, now: Date, calendar: Calendar) -> Date {
        if calendar.isDate(day, inSameDayAs: now) {
            return calendar.dateInterval(of: .hour, for: now)?.end ?? now.addingTimeInterval(3600)
        }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
    }

    func newEvent() {
        let start = Self.suggestedStart(on: selectedDate, now: Date(), calendar: calendar)
        let target = eventStore.defaultCalendarForNewEvents?.calendarIdentifier
        let choices = destinations
        draft = ScheduleDraft(destination: choices.first { $0.id == target }?.id ?? choices.first?.id ?? "",
                              date: start, end: start.addingTimeInterval(3600), timed: true)
    }

    func editEvent(_ item: CalendarEventItem) {
        guard authState == .authorized, let id = item.editID, let event = eventStore.event(withIdentifier: id),
              let source = event.calendar, let start = event.startDate, let end = event.endDate,
              Self.canEdit(event) else {
            actionError = "Event unavailable. Refresh your calendar."
            return
        }
        draft = ScheduleDraft(id: id, modified: event.lastModifiedDate, title: event.title ?? "",
                              notes: event.notes ?? "", destination: source.calendarIdentifier,
                              date: start, end: event.isAllDay ? end.addingTimeInterval(-1) : end,
                              timed: !event.isAllDay, location: event.location ?? "")
    }

    func saveEvent(_ value: ScheduleDraft) -> String? {
        guard authState == .authorized, !value.cleanTitle.isEmpty, let interval = value.eventInterval,
              let target = eventStore.calendar(withIdentifier: value.destination),
              target.allowedEntityTypes.contains(.event), target.allowsContentModifications else { return "Check the calendar, title and times." }
        let event: EKEvent
        if let id = value.id {
            guard let current = eventStore.event(withIdentifier: id), Self.canEdit(current),
                  current.calendar?.calendarIdentifier == value.destination,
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
            updateSelection(interval.start)
            reloadEvents()
            return nil
        } catch {
            event.rollback()
            return error.localizedDescription
        }
    }

    private let eventStore: EKEventStore
    private var calendar = Calendar.current
    private var today: Date
    private var storeChangeObserver: AnyCancellable?
    private let reader = CalendarReader()
    private var readTask: Task<Void, Never>?
    private var indexedMonth: Date?

    init(eventStore: EKEventStore = EKEventStore(), automaticRefresh: Bool = true) {
        self.eventStore = eventStore
        let now = Date()
        self.today = calendar.startOfDay(for: now)
        self.selectedDate = today
        self.displayedMonth = Self.startOfMonth(for: now, calendar: calendar)
        guard automaticRefresh else { return }
        refreshAuthorizationStatus()

        storeChangeObserver = eventStore.observeSchedule { [weak self] in
            self?.refreshAuthorizationStatus()
        }
    }

    func refreshAuthorizationStatus(force: Bool = true) {
        let status = EKEventStore.authorizationStatus(for: .event)
        let next: CalendarAuthState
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
        guard force || authState != next || !Calendar.current.isDateInToday(today) else { return }
        if authState != next { authState = next }
        reloadEvents()
    }

    func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        Task {
            do {
                _ = try await eventStore.requestFullAccessToEvents()
            } catch {
                actionError = error.localizedDescription
            }
            refreshAuthorizationStatus()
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

    private func updateSelection(_ date: Date) {
        let day = calendar.startOfDay(for: date)
        let month = Self.startOfMonth(for: day, calendar: calendar)
        if month != displayedMonth {
            displayedMonth = month
            monthIndex = []
            monthEventDots = [:]
            indexedMonth = nil
        }
        if day != selectedDate {
            selectedDate = day
            selectedDayEvents = day == today ? todayEvents : []
        }
    }

    func selectDate(_ date: Date) {
        guard !calendar.isDate(date, inSameDayAs: selectedDate) else { return }
        updateSelection(date)
        loadSelection()
    }

    func goToToday() {
        selectDate(Date())
    }

    func shiftMonth(by offset: Int) {
        guard let next = calendar.date(byAdding: .month, value: offset, to: displayedMonth) else { return }
        selectDate(next)
    }

    func reloadEvents() {
        let now = Date()
        let current = Calendar.current
        let newToday = current.startOfDay(for: now)
        if newToday != today || current != calendar {
            let followsToday = selectedDate == today
            let selected = calendar.dateComponents([.era, .year, .month, .day], from: selectedDate)
            calendar = current
            today = newToday
            todayEvents = []
            updateSelection(followsToday ? today : current.date(from: selected) ?? selectedDate)
        }
        indexedMonth = nil
        loadSelection()
    }

    private func loadSelection() {
        readTask?.cancel()
        guard authState == .authorized else {
            monthIndex = []
            todayEvents = []
            selectedDayEvents = []
            monthEventDots = [:]
            isLoading = false
            return
        }
        let month = indexedMonth == displayedMonth ? nil : displayedMonth
        if month == nil && selectedDate == today {
            selectedDayEvents = todayEvents
            isLoading = false
            return
        }
        isLoading = true
        readTask = Task { [weak self, reader, selectedDate, today, calendar] in
            let selected = await reader.events(on: selectedDate, calendar: calendar)
            guard !Task.isCancelled else { return }
            self?.selectedDayEvents = selected
            if selectedDate == today {
                self?.todayEvents = selected
            } else if month != nil {
                let events = await reader.events(on: today, calendar: calendar)
                guard !Task.isCancelled else { return }
                self?.todayEvents = events
            }
            if let month {
                let (index, dots) = await reader.monthData(for: month, calendar: calendar)
                guard !Task.isCancelled else { return }
                self?.monthIndex = index
                self?.monthEventDots = dots
                self?.indexedMonth = month
            }
            self?.isLoading = false
        }
    }

    private static func startOfMonth(for date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }
}

// EventKit's event queries are synchronous. Isolate a read-only store here so
// neither its managed objects nor expensive searches run on the UI actor.
actor CalendarReader {
    private lazy var eventStore = EKEventStore()

    func events(on date: Date, calendar: Calendar) -> [CalendarEventItem] {
        guard !Task.isCancelled, let day = calendar.dateInterval(of: .day, for: date) else { return [] }
        let predicate = eventStore.predicateForEvents(withStart: day.start, end: day.end, calendars: nil)
        var seen = Set<String>()
        return eventStore.events(matching: predicate)
            .compactMap { event -> CalendarEventItem? in
                guard !Task.isCancelled, let item = Self.makeItem(from: event),
                      seen.insert(item.id).inserted else { return nil }
                return item
            }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                return lhs.id < rhs.id
            }
    }

    func monthData(for month: Date, calendar: Calendar) -> ([CalendarStore.SearchEntry], [Date: [Color]]) {
        guard !Task.isCancelled,
              let rangeStart = calendar.date(byAdding: .day, value: -7, to: month),
              let nextMonth = calendar.date(byAdding: .month, value: 1, to: month),
              let rangeEnd = calendar.date(byAdding: .day, value: 14, to: nextMonth) else {
            return ([], [:])
        }
        let predicate = eventStore.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: nil)
        let events = eventStore.events(matching: predicate)
        return Self.monthData(events, from: rangeStart, to: rangeEnd, calendar: calendar)
    }

    static func monthData(_ events: [EKEvent], from rangeStart: Date, to rangeEnd: Date,
                          calendar: Calendar) -> ([CalendarStore.SearchEntry], [Date: [Color]]) {
        var index: [CalendarStore.SearchEntry] = []
        var dotsByDay: [Date: [Color]] = [:]
        for event in events {
            if Task.isCancelled { return ([], [:]) }
            guard let start = event.startDate, let end = event.endDate, let source = event.calendar else { continue }
            index.append(.init(title: event.title ?? "Untitled", location: event.location ?? "", date: start))
            let startDay = calendar.startOfDay(for: start)
            var cursor = max(startDay, rangeStart)
            // End dates are exclusive. Keep zero-duration events on their start day.
            while (cursor < end || cursor == startDay) && cursor < rangeEnd {
                if dotsByDay[cursor, default: []].count < 3 {
                    dotsByDay[cursor, default: []].append(swiftUIColor(from: source.cgColor))
                }
                guard let nextDay = calendar.dateInterval(of: .day, for: cursor)?.end, nextDay > cursor else { break }
                cursor = nextDay
            }
        }
        index.sort { $0.date < $1.date }
        return (index, dotsByDay)
    }

    static func makeItem(from event: EKEvent) -> CalendarEventItem? {
        guard let source = event.calendar, let start = event.startDate, let end = event.endDate else { return nil }
        let rgb = rgbComponents(from: source.cgColor)
        let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let identifier = event.eventIdentifier ?? event.calendarItemIdentifier
        return CalendarEventItem(
            id: "\(identifier)-\(start.timeIntervalSince1970)",
            editID: CalendarStore.canEdit(event) ? event.eventIdentifier : nil,
            title: title.isEmpty ? "Untitled Event" : title,
            startDate: start,
            endDate: end,
            isAllDay: event.isAllDay,
            calendarTitle: source.title,
            location: event.location?.trimmingCharacters(in: .whitespacesAndNewlines),
            meetingURL: extractMeetingURL(from: event),
            colorRed: rgb.r,
            colorGreen: rgb.g,
            colorBlue: rgb.b
        )
    }

    private static let meetingDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func extractMeetingURL(from event: EKEvent) -> URL? {
        if let url = event.url, isWebLink(url) {
            return url
        }
        let haystack = [event.location, event.notes].compactMap { $0 }.joined(separator: " ")
        guard !haystack.isEmpty,
              let detector = meetingDetector else {
            return nil
        }
        let range = NSRange(haystack.startIndex..<haystack.endIndex, in: haystack)
        for match in detector.matches(in: haystack, options: [], range: range) {
            if let url = match.url, isWebLink(url), let host = url.host?.lowercased(),
               ["zoom.us", "meet.google.com", "teams.microsoft.com", "webex.com"]
                .contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                return url
            }
        }
        return nil
    }

    private static func isWebLink(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased()) && url.host?.isEmpty == false && url.user == nil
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
}
