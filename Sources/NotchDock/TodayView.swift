import SwiftUI

struct TodayView: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var reminders: RemindersStore
    @ObservedObject var timer: TimerStore
    @ObservedObject var music: MusicStore
    @ObservedObject var notes: NotesStore
    @Binding var capture: String
    let open: (NotchModule) -> Void
    @State private var captureError: String?
    @State private var saved: String?
    @State private var savedAt = Date.distantPast

    private var text: String { capture.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            HStack(spacing: 16) {
                VStack(spacing: 8) {
                    DayClock(date: clock.date)
                    timerRow
                    musicRow
                }
                .frame(width: 211)
                VStack(spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        agenda(now: clock.date)
                        Divider().overlay(.white.opacity(0.08))
                        tasks
                    }
                    captureBar
                }
            }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .task(id: savedAt) {
            guard saved != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { saved = nil }
        }
    }

    private var timerRow: some View {
        HStack(spacing: 10) {
            Button { open(.timer) } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(timer.mode.accentColor.opacity(0.26), lineWidth: 2)
                        Circle().trim(from: 0, to: timer.progress)
                            .stroke(timer.mode.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Image(systemName: "timer").font(.system(size: 13)).foregroundStyle(timer.mode.accentColor)
                    }.frame(width: 29, height: 29)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(timer.isPaused ? "Paused" : timer.didFinish ? "Finished" : timer.mode.title)
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                        Text(timer.formattedRemaining).monospacedDigit().font(.system(size: 16, weight: .semibold))
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            Button { timer.toggleStartPause() } label: {
                Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 30, height: 30).background(timer.mode.accentColor, in: Circle())
            }.help(timer.isRunning ? "Pause timer" : "Start or resume timer")
        }
        .padding(.horizontal, 12).frame(height: 55)
        .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
    }

    private var musicRow: some View {
        HStack(spacing: 9) {
            Button { open(.music) } label: {
                HStack(spacing: 9) {
                    Group {
                        if let art = music.artworkImage, music.nowPlaying != nil {
                            Image(nsImage: art).resizable().scaledToFill()
                        } else {
                            Image(systemName: "music.note").foregroundStyle(NotchModule.music.tint)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .background(NotchModule.music.tint.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(music.nowPlaying?.title ?? "Music").font(.system(size: 12, weight: .semibold))
                        Text(music.nowPlaying?.artist ?? "Open player").font(.system(size: 11)).foregroundStyle(.white.opacity(0.64))
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            if let track = music.nowPlaying {
                Button { music.togglePlayPause() } label: {
                    Image(systemName: track.isPlaying ? "pause.fill" : "play.fill").frame(width: 26, height: 30)
                }.help(track.isPlaying ? "Pause music" : "Play music")
            }
        }
        .padding(.horizontal, 12).frame(height: 53)
        .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
    }

    private func heading(_ module: NotchModule, _ title: String, count: Int?, add: @escaping () -> Void) -> some View {
        HStack(spacing: 6) {
            Button {
                if module == .calendar { calendar.goToToday() } else { reminders.selectedFilter = .today }
                open(module)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: module.systemImage).foregroundStyle(module.tint)
                    Text(title).font(.system(size: 14, weight: .semibold))
                    if let count {
                        Text(String(count)).font(.system(size: 11, weight: .bold)).foregroundStyle(module.tint)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(module.tint.opacity(0.14), in: Capsule())
                    }
                }
            }.help("Open " + module.title)
            Spacer()
            if count != nil {
                Button(action: add) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 25, height: 25)
                        .background(.white.opacity(0.09), in: Circle())
                }.help(module == .calendar ? "New event or resume draft" : "New reminder or resume draft")
            }
        }.frame(height: 28)
    }

    private func showEvent(_ event: CalendarEventItem) {
        calendar.goToToday()
        if event.editID != nil && calendar.draft == nil { calendar.editEvent(event) }
        open(.calendar)
    }

    private func showReminder(_ item: ReminderItem) {
        reminders.selectedFilter = .today
        if item.editable && reminders.draft == nil { reminders.editReminder(item.id) }
        open(.reminders)
    }

    private func agenda(now: Date) -> some View {
        let events = calendar.todayEvents.filter { $0.endDate > now }
        let connected = calendar.authState == .authorized
        return VStack(spacing: 8) {
            heading(.calendar, "Up next", count: connected ? events.count : nil) {
                calendar.goToToday()
                if calendar.draft == nil { calendar.newEvent() }
                open(.calendar)
            }
            if !connected {
                connect(.calendar)
            } else if events.isEmpty {
                empty("sun.max", "Your day is clear", "No more events today")
            } else {
                ScheduleList(items: events, canEdit: { $0.editID != nil && calendar.draft == nil },
                             edit: showEvent) { event in
                    HStack(spacing: 8) {
                        Capsule().fill(event.swiftUIColor).frame(width: 3, height: 32)
                        Button { showEvent(event) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(event.title).font(.system(size: 12, weight: .semibold))
                                Text((!event.isAllDay && event.startDate <= now ? "Now · " : "") + event.timeLabel)
                                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.help(event.title + "\n" + (event.location ?? event.calendarTitle))
                        if let url = event.meetingURL {
                            Link(destination: url) {
                                Image(systemName: "video.fill").frame(width: 28, height: 26)
                                    .background(.white.opacity(0.1), in: Capsule())
                            }.help("Open meeting link")
                        }
                    }.frame(height: 45)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var tasks: some View {
        let due = reminders.allIncomplete.filter { $0.isDueToday || $0.isOverdue }
        let connected = reminders.authState == .authorized
        return VStack(spacing: 8) {
            heading(.reminders, "Due today", count: connected ? due.count : nil) {
                reminders.selectedFilter = .today
                if reminders.draft == nil { reminders.draft = reminders.newReminder() }
                open(.reminders)
            }
            if !connected {
                connect(.reminders)
            } else if let error = reminders.actionError {
                Button(error + "  ×") { reminders.actionError = nil }.foregroundStyle(.orange).font(.caption)
            } else if due.isEmpty {
                if reminders.isLoading { ProgressView().controlSize(.small) }
                else { empty("checkmark.circle", "All caught up", "Nothing due today") }
            } else {
                ScheduleList(items: due, canEdit: { $0.editable && reminders.draft == nil },
                             edit: showReminder) { item in
                    HStack(spacing: 6) {
                        Button { reminders.completeReminder(id: item.id) } label: {
                            Circle().stroke(item.swiftUIColor, lineWidth: 1.6).frame(width: 15, height: 15)
                                .frame(width: 23, height: 32).contentShape(Rectangle())
                        }.help("Complete " + item.title)
                        Button { showReminder(item) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.system(size: 12, weight: .semibold))
                                Text((item.dueLabel ?? "") + " · " + item.listTitle)
                                    .font(.system(size: 11)).foregroundStyle(item.isOverdue ? .orange : .white.opacity(0.7))
                            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.help(item.title)
                    }.frame(height: 45)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func empty(_ icon: String, _ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 22, weight: .light)).foregroundStyle(NotchModule.today.tint).padding(.bottom, 3)
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.62))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func connect(_ module: NotchModule) -> some View {
        Button { open(module) } label: {
            VStack(spacing: 10) {
                Image(systemName: module.systemImage).font(.system(size: 22)).foregroundStyle(module.tint)
                Text("Connect " + module.title).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6).background(.white.opacity(0.1), in: Capsule())
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var captureBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let captureError { Text(captureError).font(.caption).foregroundStyle(.orange).lineLimit(2) }
            HStack(spacing: 8) {
                Image(systemName: saved == nil ? "square.and.pencil" : "checkmark.circle.fill")
                    .foregroundStyle(saved == nil ? Color.white.opacity(0.68) : .green)
                TextField("Quick capture", text: $capture, prompt: Text(saved ?? "Jot something down…").foregroundStyle(.white.opacity(0.6)))
                    .textFieldStyle(.plain).onSubmit { saveNote() }
                    .onChange(of: capture) { captureError = nil }
                Button("Note ↵") { saveNote() }.foregroundStyle(NotchModule.notes.tint)
                    .help("Save as a local note")
                if reminders.authState == .authorized {
                    Divider().frame(height: 14)
                    Button("Remind today") { saveTask() }.foregroundStyle(NotchModule.reminders.tint)
                        .help("Save to the default reminders list for today")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12).frame(height: 42)
            .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.09)))
        }
    }

    private func saveNote() {
        guard !text.isEmpty else { return }
        if notes.capture(text) {
            confirm("Saved to Notes")
        } else {
            captureError = "Couldn’t save the note. Your text is still here."
        }
    }

    private func saveTask() {
        guard !text.isEmpty else { return }
        guard reminders.defaultListAvailable else {
            captureError = "Choose a writable default list in Apple Reminders first."
            return
        }
        var value = reminders.newReminder(in: .today)
        value.title = text
        if let error = reminders.saveReminder(value, followResult: false) { captureError = error }
        else { confirm("Added to today") }
    }

    private func confirm(_ message: String) {
        capture = ""
        saved = message
        savedAt = Date()
    }
}

struct DayClock: View {
    let date: Date

    var body: some View {
        ZStack(alignment: .topLeading) {
            DayLandscape(date: date)
            VStack(alignment: .leading, spacing: 1) {
                Text(date, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    .font(.system(size: 12, weight: .medium))
                Text(date, format: .dateTime.hour().minute())
                    .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.75).lineLimit(1)
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 4)
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(.white.opacity(0.11)))
    }
}
