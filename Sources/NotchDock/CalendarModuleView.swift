import SwiftUI

struct CalendarModuleView: View {
    @ObservedObject var store: CalendarStore

    private let calendar = Calendar.current
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        if store.authState == .authorized, let draft = $store.draft.activeEditor {
            ScheduleEditor(module: .calendar, draft: draft, destinations: store.destinations,
                           cancel: { store.draft = nil }, save: store.saveEvent)
        } else {
            overview
        }
    }

    private var overview: some View {
        HStack(spacing: 16) {
            monthGridSection
                .frame(width: 244)

            Divider()
                .background(Color.white.opacity(0.12))
                .padding(.vertical, 4)

            agendaSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .padding(.top, 6)
    }

    // MARK: - Month Grid

    private var monthGridSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text(monthYearTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()

                Button {
                    store.goToToday()
                } label: {
                    Text("Today")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                .buttonStyle(DrawerButtonStyle())

                Button {
                    store.shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())

                Button {
                    store.shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())
            }

            // Weekday labels
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                        .frame(height: 16)
                }
            }

            // Day cells
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(daysInDisplayedGrid, id: \.self) { date in
                    dayCell(for: date)
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func dayCell(for date: Date) -> some View {
        let isToday = calendar.isDateInToday(date)
        let isSelected = calendar.isDate(date, inSameDayAs: store.selectedDate)
        let isCurrentMonth = calendar.isDate(date, equalTo: store.displayedMonth, toGranularity: .month)
        let dayKey = calendar.startOfDay(for: date)
        let dots = store.monthEventDots[dayKey] ?? []

        return Button {
            store.selectDate(date)
        } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(size: 12, weight: isToday || isSelected ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected
                            ? Color.black
                            : (isToday
                                ? NotchModule.calendar.tint
                                : (isCurrentMonth ? Color.white : Color.white.opacity(0.44)))
                    )
                    .frame(width: 24, height: 22)
                    .background {
                        if isSelected {
                            Circle().fill(NotchModule.calendar.tint)
                        } else if isToday {
                            Circle().stroke(NotchModule.calendar.tint.opacity(0.85), lineWidth: 1.2)
                        }
                    }

                HStack(spacing: 2) {
                    ForEach(Array(dots.prefix(3).enumerated()), id: \.offset) { _, color in
                        Circle()
                            .fill(color)
                            .frame(width: 3.5, height: 3.5)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(DrawerButtonStyle())
    }

    // MARK: - Day Agenda

    private var agendaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedDayHeadline)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(selectedDaySubline)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                }

                Spacer()

                if store.authState == .authorized {
                    Button {
                        store.actionError = nil
                        store.newEvent()
                    } label: {
                        Label("New event", systemImage: "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(NotchModule.calendar.tint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    store.openAppleCalendarApp()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Open Apple Calendar")
            }

            switch store.authState {
            case .notDetermined:
                permissionCard(
                    title: "Connect Apple Calendar",
                    subtitle: "Grant access to view, add and edit events right from the notch.",
                    buttonTitle: "Allow Calendar Access",
                    action: { store.requestAccess() }
                )

            case .denied:
                permissionCard(
                    title: "Calendar Access Disabled",
                    subtitle: "Enable NotchDock in System Settings > Privacy & Security > Calendars to sync your schedule.",
                    buttonTitle: "Open Privacy Settings",
                    action: { store.openSystemCalendarSettings() }
                )

            case .authorized:
                if let error = store.actionError {
                    Button(error + "  ×") { store.actionError = nil }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(.orange).lineLimit(2)
                }
                if store.selectedDayEvents.isEmpty {
                    DrawerEmptyState(
                        symbol: "calendar.badge.checkmark", tint: NotchModule.calendar.tint,
                        title: "No events scheduled", detail: "Use New event to add one here."
                    )
                } else {
                    ScheduleList(items: store.selectedDayEvents, canEdit: { $0.editID != nil },
                                 edit: store.editEvent, row: eventRow)
                }
            }
        }
    }

    private func eventRow(_ event: CalendarEventItem) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.swiftUIColor)
                .frame(width: 3.5)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(event.timeLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))

                    Text("•")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.62))

                    Text(event.calendarTitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }

                if let location = event.location, !location.isEmpty {
                    Text(location)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if event.editID != nil {
                Button { store.editEvent(event) } label: {
                    Image(systemName: "pencil").frame(width: 24, height: 24)
                }
                .buttonStyle(.plain).help("Edit event")
            }
            if let meetingURL = event.meetingURL {
                Button {
                    NSWorkspace.shared.open(meetingURL)
                } label: {
                    Text("Join")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(event.swiftUIColor.opacity(0.85), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func permissionCard(
        title: String,
        subtitle: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.red)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)

            Button(action: action) {
                Text(buttonTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Date Helpers

    private var monthYearTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: store.displayedMonth)
    }

    private var selectedDayHeadline: String {
        if calendar.isDateInToday(store.selectedDate) {
            return "Today"
        }
        if calendar.isDateInTomorrow(store.selectedDate) {
            return "Tomorrow"
        }
        if calendar.isDateInYesterday(store.selectedDate) {
            return "Yesterday"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter.string(from: store.selectedDate)
    }

    private var selectedDaySubline: String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        return formatter.string(from: store.selectedDate)
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let firstWeekdayIndex = calendar.firstWeekday - 1
        return Array(symbols[firstWeekdayIndex...]) + Array(symbols[..<firstWeekdayIndex])
    }

    private var daysInDisplayedGrid: [Date] {
        let monthStart = store.displayedMonth
        let weekdayOfFirst = calendar.component(.weekday, from: monthStart)
        let leadingDays = (weekdayOfFirst - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leadingDays, to: monthStart) else {
            return []
        }
        return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: gridStart) }
    }
}
