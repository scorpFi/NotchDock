import SwiftUI

struct DockSearch: View {
    @ObservedObject var tabs: DrawerTabs
    let openTab: (DrawerTab) -> Void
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
        if words.count == 2, words[0].lowercased() == "focus", let minutes = Int(words[1]), (1...180).contains(minutes) {
            let busy = timer.isRunning || timer.isPaused
            rows.append(Match(module: .timer, title: busy ? "Open current timer" : "Focus for \(minutes) minutes", detail: "Timer") {
                if !timer.isRunning && !timer.isPaused { timer.beginFocus(minutes) }
                open(.timer)
            })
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
        for module in NotchModule.allCases where matchesText(module.title) {
            rows.append(Match(module: module, title: module.title, detail: "⌘\(module.shortcut)") { open(module) })
        }
        let ordered = tabs.pinned.compactMap { tab -> UUID? in
            if case .scratchpad(let id) = tab { return id }
            return nil
        }
        let pinned = Set(ordered)
        if !pinned.isEmpty {
            var scratchpads = [UUID: QuickNote]()
            for note in notes.notes where pinned.contains(note.id) { scratchpads[note.id] = note }
            for id in ordered {
                guard let note = scratchpads[id], words.isEmpty || matchesText(note.title + " " + note.body) else { continue }
                rows.append(Match(module: .notes, title: note.displayTitle, detail: "Scratchpad") { openTab(.scratchpad(id)) })
            }
        }
        guard !words.isEmpty else { return rows }
        for note in notes.sortedNotes where !pinned.contains(note.id) && matchesText(note.title + " " + note.body) {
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
                TextField("Search", text: $query, prompt: Text("Search tabs, notes, reminders, events and files…").foregroundStyle(.white.opacity(0.6)))
                    .font(.drawerHeading).textFieldStyle(.plain).focused($focused)
                    .onSubmit { if results.indices.contains(index) { results[index].run() } }
                    .onChange(of: query) { index = 0 }
                    .onChange(of: results.count) { index = min(index, max(0, results.count - 1)) }
                    .onKeyPress(.downArrow) { index = min(index + 1, max(0, results.count-1)); return .handled }
                    .onKeyPress(.upArrow) { index = max(0, index-1); return .handled }
                Button(action: close) {
                    Text("Esc").drawerPill(.compact).background(.white.opacity(0.1), in: Capsule())
                }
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
                                        Text(result.title).font(.drawerLabel).lineLimit(1)
                                        Spacer()
                                        Text(result.detail).font(.drawerCaption).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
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
