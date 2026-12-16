import SwiftUI
import EventKit
import Combine

struct ScheduleDestination: Identifiable {
    let id: String
    let name: String
}

extension EKEventStore {
    // EventKit can post several changes for one edit, including permission changes.
    func observeSchedule(_ refresh: @escaping @MainActor @Sendable () -> Void) -> AnyCancellable {
        let centre = NotificationCenter.default
        return centre.publisher(for: .EKEventStoreChanged, object: self)
            .merge(with: centre.publisher(for: .NSSystemTimeZoneDidChange))
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .sink { @Sendable _ in Task { @MainActor in refresh() } }
    }

    func destinations(for type: EKEntityType) -> [ScheduleDestination] {
        calendars(for: type).filter(\.allowsContentModifications).map {
            let suffix = $0.source.map { " (\($0.title))" } ?? ""
            return ScheduleDestination(id: $0.calendarIdentifier, name: $0.title + suffix)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension Binding where Value == ScheduleDraft? {
    // SwiftUI can still read a field during the transition back to the list.
    // Keep the last snapshot readable, but ignore writes from dismissed editors.
    @MainActor var activeEditor: Binding<ScheduleDraft>? {
        guard let snapshot = wrappedValue else { return nil }
        return Binding<ScheduleDraft>(
            get: {
                guard let live = wrappedValue, live.session == snapshot.session else { return snapshot }
                return live
            },
            set: { value in
                guard wrappedValue?.session == snapshot.session else { return }
                wrappedValue = value
            }
        )
    }
}

struct ScheduleDraft {
    let session = UUID()
    var id: String?
    var modified: Date?
    var title = ""
    var notes = ""
    var destination = ""
    var date = Date()
    var end = Date()
    var timed = false
    var location = ""
    var scheduled = false
    var priority = 0
    var repeatingReminder = false
    var dueTimeZone: TimeZone?

    var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var eventInterval: DateInterval? {
        let cal = Calendar.current
        let start = timed ? date : cal.startOfDay(for: date)
        let finish = timed ? end : cal.dateInterval(of: .day, for: end)?.end
        guard let finish, finish > start else { return nil }
        return DateInterval(start: start, end: finish)
    }

    mutating func setAllDay(_ allDay: Bool) {
        guard timed == allDay else { return }
        let cal = Calendar.current
        // The editor shows inclusive end dates. EventKit ends at the next midnight.
        if allDay, end > date, end == cal.startOfDay(for: end) {
            end = end.addingTimeInterval(-1)
        } else if !allDay, let boundary = cal.dateInterval(of: .day, for: end)?.end,
                  boundary.timeIntervalSince(end) == 1 {
            end = boundary
        }
        timed = !allDay
    }

    mutating func moveStart(to new: Date) {
        if timed {
            end = new.addingTimeInterval(max(60, end.timeIntervalSince(date)))
        } else {
            let cal = Calendar.current
            let delta = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: new))
            end = cal.date(byAdding: delta, to: end) ?? new
        }
        date = new
    }

    // EventKit uses Gregorian components even when the user's display calendar differs.
    static func reminderDate(_ parts: DateComponents) -> Date? {
        Calendar(identifier: .gregorian).date(from: parts)
    }

    var due: DateComponents? {
        guard scheduled else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        if timed, let dueTimeZone { calendar.timeZone = dueTimeZone }
        var components = calendar.dateComponents(timed ? [.calendar, .year, .month, .day, .hour, .minute] : [.calendar, .year, .month, .day], from: date)
        components.timeZone = timed ? dueTimeZone : nil
        return components
    }
}

struct ScheduleEditor: View {
    let module: NotchModule
    @Binding var draft: ScheduleDraft
    let destinations: [ScheduleDestination]
    let cancel: () -> Void
    let save: (ScheduleDraft) -> String?
    @State private var error: String?

    private var event: Bool { module == .calendar }
    private var validation: String? {
        if !destinations.contains(where: { $0.id == draft.destination }) {
            return event ? "Choose a writable calendar." : "Choose a writable list."
        }
        if draft.repeatingReminder && !draft.scheduled { return "A repeating reminder needs a due date." }
        if event && draft.eventInterval == nil { return "Check the end date and time." }
        return nil
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: event ? "calendar" : "checklist").foregroundStyle(module.tint)
                Text((draft.id == nil ? "New " : "Edit ") + (event ? "event" : "reminder"))
                    .font(.drawerHeading)
                Spacer()
                Button(action: cancel) {
                    Text("Cancel").drawerPill().background(.white.opacity(0.09), in: Capsule())
                }
                .buttonStyle(DrawerButtonStyle())
                Button {
                    error = save(draft)
                } label: {
                    Text(draft.repeatingReminder ? "Save series" : draft.id == nil ? "Add" : "Save")
                        .drawerPill().foregroundStyle(.black).background(module.tint, in: Capsule())
                }
                .buttonStyle(DrawerButtonStyle())
                .keyboardShortcut("s", modifiers: .command)
                .disabled(draft.cleanTitle.isEmpty || validation != nil)
            }
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(event ? "Event title" : "Reminder title", text: $draft.title)
                        .font(.drawerHeading)
                    if event { TextField("Location", text: $draft.location) }
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(3...4)
                }
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Picker(event ? "Calendar" : "List", selection: $draft.destination) {
                        if draft.destination.isEmpty { Text("None available").tag("") }
                        ForEach(destinations) { Text($0.name).tag($0.id) }
                    }
                    .disabled((event && draft.id != nil) || draft.repeatingReminder)
                    if event {
                        Toggle("All day", isOn: Binding(get: { !draft.timed }, set: { draft.setAllDay($0) }))
                        DatePicker("Starts", selection: Binding(get: { draft.date }, set: { draft.moveStart(to: $0) }),
                                   displayedComponents: components)
                        DatePicker("Ends", selection: $draft.end, displayedComponents: components)
                    } else {
                        Picker("Priority", selection: $draft.priority) {
                            Text("None").tag(0)
                            Text("Low").tag(9)
                            Text("Medium").tag(5)
                            Text("High").tag(1)
                            if ![0,1,5,9].contains(draft.priority) { Text("\(draft.priority)").tag(draft.priority) }
                        }
                        HStack {
                            if draft.repeatingReminder {
                                Text("Due date")
                            } else {
                                Toggle("Due date", isOn: $draft.scheduled)
                            }
                            if draft.scheduled { Toggle("Time", isOn: $draft.timed) }
                            Spacer()
                            ForEach(0...1, id: \.self) { offset in
                                Button { moveDue(by: offset) } label: {
                                    Text(offset == 0 ? "Today" : "Tomorrow")
                                        .drawerPill(.compact).background(.white.opacity(0.09), in: Capsule())
                                }
                                .buttonStyle(DrawerButtonStyle())
                            }
                        }
                        if draft.scheduled {
                            DatePicker("Due", selection: $draft.date, displayedComponents: components)
                        }
                    }
                }
                .frame(width: 340, alignment: .leading)
            }
            .frame(maxHeight: 155, alignment: .top)
            if draft.repeatingReminder {
                Label("Changes apply to this reminder and future repeats. The repeat rule stays the same.", systemImage: "repeat")
                    .font(.drawerCaption).foregroundStyle(NotchModule.reminders.tint)
            }
            if let message = validation ?? error {
                Text(message).foregroundStyle(.orange).lineLimit(2).help(message)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .environment(\.colorScheme, .dark)
        .controlSize(.small)
        .font(.drawerBody)
        .onChange(of: draft.cleanTitle) { error = nil }
    }

    private var components: DatePickerComponents { draft.timed ? [.date, .hourAndMinute] : [.date] }

    private func moveDue(by days: Int) {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: days, to: Date()) ?? Date()
        draft.date = cal.date(bySettingHour: cal.component(.hour, from: draft.date),
                              minute: cal.component(.minute, from: draft.date), second: 0, of: day) ?? day
        draft.scheduled = true
    }
}
