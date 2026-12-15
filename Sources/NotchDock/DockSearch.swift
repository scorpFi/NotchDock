import SwiftUI

struct DockSearch: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var reminders: RemindersStore
    @ObservedObject var notes: NotesStore
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var timer: TimerStore
    let open: (NotchModule) -> Void
    let close: () -> Void

    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private struct Match {
        let module: NotchModule
        let title: String
        let detail: String
        let run: () -> Void
    }

    private var matches: [Match] {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        func matchesText(_ value: String) -> Bool {
            words.allSatisfy { value.localizedStandardContains($0) }
        }
        var rows = [Match]()
        func action(_ module: NotchModule, _ title: String, _ perform: @escaping () -> Void) {
            if matchesText(title) {
                rows.append(Match(module: module, title: title, detail: "Action", run: perform))
            }
        }
        action(.notes, "New note") { notes.createNote(); open(.notes) }
        if calendar.authState == .authorized {
            action(.calendar, calendar.draft == nil ? "New event today" : "Resume event draft") {
                if calendar.draft == nil { calendar.goToToday(); calendar.newEvent() }
                open(.calendar)
            }
        }
        if reminders.authState == .authorized {
            action(.reminders, reminders.draft == nil ? "New reminder" : "Resume reminder draft") {
                if reminders.draft == nil { reminders.draft = reminders.newReminder() }
                open(.reminders)
            }
        }
        action(.timer, (timer.isRunning ? "Pause" : timer.isPaused ? "Resume" : "Start") + " timer") {
            timer.toggleStartPause()
            open(.timer)
        }
        for (offset, module) in NotchModule.allCases.enumerated() where matchesText(module.title) {
            rows.append(Match(module: module, title: module.title, detail: "⌘\(offset + 1)") { open(module) })
        }
        guard !words.isEmpty else { return rows }
        for note in notes.sortedNotes where matchesText(note.title + " " + note.body) {
            rows.append(Match(module: .notes, title: note.displayTitle, detail: "Note") {
                notes.searchText = ""
                notes.selectedNoteID = note.id
                open(.notes)
            })
        }
        for item in reminders.allIncomplete where matchesText(item.title + " " + (item.notes ?? "") + " " + item.listTitle) {
            rows.append(Match(module: .reminders, title: item.title, detail: item.listTitle) {
                if reminders.draft == nil {
                    reminders.selectedFilter = .list(item.listID)
                    if item.editable { reminders.editReminder(item.id) }
                }
                open(.reminders)
            })
        }
        for event in calendar.monthIndex where matchesText(event.title + " " + event.location) {
            rows.append(Match(module: .calendar, title: event.title, detail: event.date.formatted(date: .abbreviated, time: .omitted)) {
                calendar.selectDate(event.date)
                open(.calendar)
            })
        }
        for file in shelf.items where matchesText(file.fileName) {
            rows.append(Match(module: .shelf, title: file.fileName, detail: "Reveal in Finder") {
                shelf.revealInFinder(file)
                close()
            })
        }
        return rows
    }

    var body: some View {
        let results = matches
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(NotchModule.today.tint)
                TextField("Search", text: $query, prompt: Text("Find actions, notes, reminders, files or events in the displayed month…").foregroundStyle(.white.opacity(0.6)))
                    .font(.system(size: 15)).textFieldStyle(.plain).focused($focused)
                    .onSubmit { if results.indices.contains(index) { results[index].run() } }
                    .onChange(of: query) { index = 0 }
                    .onKeyPress(.downArrow) { index = min(index + 1, max(0, results.count-1)); return .handled }
                    .onKeyPress(.upArrow) { index = max(0, index-1); return .handled }
                Button("Esc", action: close)
                    .font(.system(size: 11)).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            }
            .padding(.horizontal, 12).frame(height: 42)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
            if results.isEmpty {
                DrawerEmptyState(symbol: "magnifyingglass", tint: NotchModule.today.tint, title: "No matches", detail: "Try a shorter name or another keyword.")
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.offset) { offset, result in
                                Button(action: result.run) {
                                    HStack(spacing: 10) {
                                        Image(systemName: result.module.systemImage).foregroundStyle(result.module.tint).frame(width: 22)
                                        Text(result.title).lineLimit(1)
                                        Spacer()
                                        Text(result.detail).font(.caption).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                                        Image(systemName: "return").opacity(offset == index ? 1 : 0)
                                    }
                                    .padding(.horizontal, 12).frame(height: 33)
                                    .background(offset == index ? NotchModule.today.tint.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                                }
                                .id(offset)
                            }
                        }
                    }
                    .onChange(of: index) { scroll.scrollTo(index) }
                    .onChange(of: query) { scroll.scrollTo(0, anchor: .top) }
                }
            }
        }
        .padding(12).foregroundStyle(.white).buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
        .onAppear { focused = true }
    }
}
