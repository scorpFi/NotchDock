import SwiftUI

struct SessionsView: View {
    @EnvironmentObject var memory: MemoryStore
    @ObservedObject var timer: TimerStore
    let open: (NotchModule) -> Void
    let openCard: (MemoryCard) -> Void
    @State private var name = ""
    @State private var link = ""

    var body: some View {
        let selected = memory.session
        HStack(spacing: 16) {
            VStack(spacing: 12) {
                HStack {
                    TextField("New session", text: $name).onSubmit(create)
                    Button(action: create) { Image(systemName: "plus") }.help("Create session")
                }
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(memory.data.sessions) { session in
                            Button { memory.sessionID = session.id } label: {
                                HStack {
                                    Image(systemName: memory.data.active == session.id ? "timer" : "folder")
                                    Text(session.name).lineLimit(1)
                                    Spacer()
                                }.padding(9).background(session.id == selected?.id ? .orange.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Button { open(.timer) } label: { Label(timer.formattedRemaining, systemImage: "timer").monospacedDigit() }
                    Spacer()
                    Button(timer.isRunning ? "Pause" : timer.isPaused ? "Continue" : "Start timer") { timer.toggleStartPause() }
                }
            }.frame(width: 220)
            Divider()
            if let session = selected {
                workspace(session).id(session.id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "scope").font(.largeTitle).foregroundStyle(.orange)
                    Text("Pick up where you left off").font(.title3)
                    Text("Name a session, then link your reading, files and notes.").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
            }
        }.padding(16).tint(.orange)
    }

    private func create() {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if memory.update(WorkSession(name: value)) { name = "" }
    }

    private func workspace(_ item: WorkSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(item.name).font(.title3).lineLimit(1)
                Spacer()
                Stepper("\(item.minutes) min", value: Binding(
                    get: { memory.data.sessions.first { $0.id == item.id }?.minutes ?? item.minutes },
                    set: { value in memory.editSession(item.id) { $0.minutes = value } }
                ), in: 5...180, step: 5).fixedSize()
                Button("Resume") { memory.resume(item, timer: timer) }.buttonStyle(.borderedProminent)
                    .help("Open linked documents and websites and start focus")
            }
            TextField("Where should you pick up next time?", text: Binding(
                get: { memory.data.sessions.first { $0.id == item.id }?.next ?? item.next },
                set: { memory.editNextStep($0, for: item.id) }
            )).onDisappear { memory.flushText() }
            HStack {
                Button("Add files…") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { attach(panel.urls, to: item) }
                }
                TextField("https://…", text: $link).onSubmit { addURL(item) }
                Button("Add site") { addURL(item) }
                Menu("Link memory") {
                    let linked = Set(item.cards)
                    ForEach(memory.cards.filter { !linked.contains($0.id) }) { card in
                        Button(String(card.title.prefix(45))) {
                            memory.editSession(item.id) { latest in
                                if !latest.cards.contains(card.id) { latest.cards.append(card.id) }
                            }
                        }
                    }
                }.fixedSize()
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(item.resources, id: \.self) { url in
                        row(url.isFileURL ? url.lastPathComponent : url.absoluteString, "link") {
                            if MemoryStore.supported(url) { NSWorkspace.shared.open(url) }
                        } unlink: {
                            memory.editSession(item.id) { $0.resources.removeAll { $0 == url } }
                        }
                    }
                    ForEach(item.cards, id: \.self) { id in
                        let card = memory.card(id: id)
                        row(card?.title ?? "Missing memory", "book") {
                            if let card { openCard(card) }
                        } unlink: {
                            memory.editSession(item.id) { $0.cards.removeAll { $0 == id } }
                        }
                    }
                    DisclosureGroup("History · \(item.completed) completed") {
                        ForEach(item.starts.indices.reversed(), id: \.self) { index in
                            Text("Started " + item.starts[index].formatted()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity)
    }

    private func row(_ title: String, _ icon: String, action: @escaping () -> Void, unlink: @escaping () -> Void) -> some View {
        HStack {
            Button(action: action) { Label(title, systemImage: icon).lineLimit(1) }
            Spacer()
            Button(action: unlink) { Image(systemName: "link.badge.minus") }.help("Unlink from session")
        }.buttonStyle(.plain).padding(5)
    }

    private func addURL(_ item: WorkSession) {
        guard let url = URL(string: link), !url.isFileURL, MemoryStore.supported(url) else {
            memory.notice = "Enter a full http or https address"; return
        }
        if attach([url], to: item) { link = "" }
    }

    @discardableResult
    private func attach(_ urls: [URL], to item: WorkSession) -> Bool {
        let supported = urls.filter { MemoryStore.supported($0) }
        if supported.count != urls.count { memory.notice = "Choose a document, image or website" }
        guard !supported.isEmpty else { return false }
        return memory.editSession(item.id) { latest in
            var seen = Set(latest.resources)
            latest.resources.append(contentsOf: supported.filter { seen.insert($0).inserted })
        }
    }
}
