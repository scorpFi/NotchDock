import SwiftUI

struct MemoryNotice: View {
    @EnvironmentObject var memory: MemoryStore
    var body: some View {
        let text = memory.problem.isEmpty ? memory.notice : memory.problem
        if !text.isEmpty {
            Button { memory.notice = ""; memory.problem = "" } label: {
                Text(text).font(.drawerLabel).lineLimit(2).padding(9).background(.regularMaterial, in: Capsule())
            }.buttonStyle(.plain).padding(.bottom, 6)
            .task(id: text) {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { memory.notice = "" }
            }
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var memory: MemoryStore
    @ObservedObject var speech: PronunciationStore
    let reminders: RemindersStore
    let maths: ConceptStore
    let coding: ConceptStore
    let notes: NotesStore
    let open: (NotchModule) -> Void
    @State private var replay: StudyConcept?
    @State private var related: [MemoryCard] = []
    @State private var compare: MemoryCard?
    @StateObject private var voice = VoicePractice()

    var body: some View {
        Group {
            if let value = memory.draft {
                let draft = Binding(get: { memory.draft ?? value }, set: { if memory.draft?.id == value.id { memory.draft = $0 } })
                CaptureEditor(speech: speech, reminders: reminders, card: draft)
            } else if memory.lab {
                LearningLab()
            } else if let replay {
                MathsAnimationView(item: replay, editing: false, close: { self.replay = nil },
                    save: { maths.saveAnimation($0, for: replay, imported: $1) })
            } else {
                HStack(spacing: 16) {
                    sidebar.frame(width: 228)
                    Divider()
                    if let card = memory.current {
                        detail(card).id(card.id)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "books.vertical").font(.largeTitle).foregroundStyle(.mint)
                            Text("Keep an idea for later").font(.title3)
                            Text("Capture a passage with ⌥⌘K or try an interactive lesson.").foregroundStyle(.secondary)
                            Button("Explore lessons") { memory.lab = true }
                        }.frame(maxWidth: .infinity)
                    }
                }.padding(16)
            }
        }.tint(.mint)
        .onDisappear { voice.stop() }
    }

    private var sidebar: some View {
        VStack(spacing: 9) {
            HStack {
                TextField("Find a card", text: $memory.filter).textFieldStyle(.plain)
                Button { memory.draft = MemoryCard() } label: { Image(systemName: "plus") }.help("New capture (⌥⌘K)")
                Menu {
                    Button("Export all to Markdown or Obsidian…") { memory.export(memory.cards, includeSessions: true) }
                    Button("Restore local backup…") { memory.restoreBackup() }
                    if let archived = memory.data.archived, !archived.isEmpty {
                        Menu("Restore archived card") {
                            ForEach(memory.data.cards.filter { archived.contains($0.id) }) { card in
                                Button(String(card.title.prefix(50))) {
                                    if memory.change({ $0.archived?.remove(card.id) }) { memory.show(card) }
                                }
                            }
                        }
                    }
                    Button("Show local backups") { memory.revealBackups() }
                    Button("Review missed words") { memory.filter = "words i struggle with" }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
            }
            HStack {
                Button("Lessons") { memory.lab = true }
                Spacer()
                if let first = memory.nextReview {
                    Button("Review next") { memory.show(first, quiz: true) }
                }
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    let currentID = memory.current?.id
                    ForEach(memory.matches(memory.filter)) { item in
                        Button {
                            let query = memory.filter
                            memory.show(item)
                            memory.filter = query
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.drawerLabel).lineLimit(1)
                                Text(item.kind).font(.drawerCaption).foregroundStyle(.secondary)
                            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
                                .background(currentID == item.id ? .mint.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func detail(_ card: MemoryCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(card.kind.uppercased()).font(.drawerCaption).tracking(1).foregroundStyle(.mint)
                Spacer()
                Button(memory.reviewing ? "Close review" : "Test me") { memory.show(card, quiz: !memory.reviewing) }
                if !memory.reviewing || memory.revealed { actions(card) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(memory.reviewing ? prompt(card) : card.title).font(.drawerTitle)
                    if memory.reviewing && !memory.revealed {
                        TextField("Try an answer, or think it through…", text: $memory.response, axis: .vertical)
                            .lineLimit(2...5).onSubmit { memory.revealed = true }
                        Button("Reveal explanation") { memory.revealed = true }.buttonStyle(.borderedProminent)
                    } else {
                        explanation(card)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            if memory.reviewing && memory.revealed {
                HStack {
                    Text("How did it go?").foregroundStyle(.secondary)
                    Spacer()
                    ForEach(Practice.Grade.allCases, id: \.self) { grade in
                        Button(grade.rawValue) { memory.grade(grade, card: card) }
                    }
                }
            }
        }.frame(maxWidth: .infinity)
        .task(id: card.connectionText) {
            compare = nil
            related = []
            // Avoid starting a model pass for each card as the user browses.
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            let results = await Connections.rank(card.connectionText, among: memory.cards.filter { $0.id != card.id }, suggesting: true)
            if !Task.isCancelled { related = results }
        }
        .onDisappear { voice.stop() }
    }

    private func prompt(_ card: MemoryCard) -> String {
        if !card.question.isEmpty { return card.question }
        if card.kind == "Word" { return "How would you use ‘\(card.title)’ in a sentence?" }
        if card.title.lowercased() == "standard deviation" { return "Can two sets have the same mean but different spreads? Give an example." }
        return "How would you explain \(card.title) in your own words?"
    }

    @ViewBuilder private func actions(_ card: MemoryCard) -> some View {
        if let item = maths.concepts.first(where: { $0.id.uuidString == card.id }), item.hasAnimation {
            Button("Replay") { replay = item }
        }
        Button("Hear") { speech.readAloud(card.title) }
        if memory.data.cards.contains(where: { $0.id == card.id }) {
            Button("Edit") { memory.draft = card }
        } else {
            Button(card.kind == "Word" ? "Words" : "Original") {
                if card.kind == "Note" {
                    notes.searchText = ""
                    notes.selectedNoteID = UUID(uuidString: card.id)
                    open(.notes)
                } else if card.kind == "Word" {
                    if speech.currentWord?.id != String(card.id.dropFirst(5)) { memory.notice = "Find this word in Past words" }
                    open(.pronunciation)
                } else {
                    let store = card.kind == "Maths" ? maths : coding
                    if let item = store.concepts.first(where: { $0.id.uuidString == card.id }) {
                        if store.draft == nil { store.select(item) }
                        else { memory.notice = "Finish the current draft first" }
                        open(card.kind == "Maths" ? .maths : .coding)
                    }
                }
            }
        }
        Menu("More") {
            if memory.data.cards.contains(where: { $0.id == card.id }) {
                Button("Archive card") {
                    guard memory.change({ $0.archived = ($0.archived ?? []).union([card.id]) }) else { return }
                    memory.selected = nil
                    memory.reviewing = false
                    memory.revealed = false
                    memory.response = ""
                }
            }
            Button("Export Markdown…") { memory.export([card]) }
            Menu("Compare with") {
                ForEach(memory.cards.filter { $0.id != card.id }) { other in
                    Button(String(other.title.prefix(45))) { compare = other }
                }
            }
        }.fixedSize()
    }

    @ViewBuilder private func explanation(_ card: MemoryCard) -> some View {
        if !memory.response.isEmpty { Text("Your answer\n" + memory.response).foregroundStyle(.mint) }
        if !card.answer.isEmpty { Text(card.answer).lineSpacing(3) }
        if card.title.lowercased() == "standard deviation" && memory.reviewing {
            Text("For example, 4 and 6 have the same mean as 2 and 8. Their population standard deviations are 1 and 3.")
        }
        if !card.passage.isEmpty { Text(card.passage).italic().foregroundStyle(.secondary) }
        if !card.source.isEmpty {
            if let url = URL(string: card.source), MemoryStore.supported(url) { Link(card.source, destination: url) }
            else { Text(card.source).foregroundStyle(.secondary) }
        }
        if card.kind == "Word" {
            HStack {
                Button(voice.recording ? "Stop" : "Record · 20s") { speech.stop(); voice.record() }
                Button("Play mine") { voice.play() }.disabled(!voice.available || voice.recording)
                Text(voice.message).font(.caption)
            }
        }
        if let id = compare?.id, let compare = memory.card(id: id) {
            Divider()
            Button("Close comparison") { self.compare = nil }
            Text(compare.title).font(.headline)
            Text(compare.answer + "\n" + compare.passage)
            Text(compare.source).foregroundStyle(.secondary)
        }
        TextField("Your explanation, example or comparison…", text: Binding(
            get: { memory.data.annotations[card.id] ?? "" },
            set: { memory.editAnnotation($0, for: card.id) }
        ), axis: .vertical).lineLimit(1...6).onDisappear { memory.flushText() }
        if let practice = memory.data.practice[card.id] {
            Text("\(practice.attempts) reviews · \(practice.misses) missed · Next \(practice.due.formatted())").font(.caption).foregroundStyle(.secondary)
            if let answers = memory.data.attempts[card.id] {
                DisclosureGroup("Previous answers") { ForEach(answers.indices, id: \.self) { Text(answers[$0]) } }
            }
        }
        if let item = related.lazy.compactMap({ memory.card(id: $0.id) })
            .first(where: { !(memory.data.dismissed[card.id] ?? []).contains($0.id) }) {
            Divider()
            HStack {
                Button("Possible connection · " + item.title) { compare = item }.lineLimit(1)
                Spacer()
                Button("Open") { memory.show(item) }
                Button("Dismiss") { memory.change { $0.dismissed[card.id, default: []].append(item.id) } }
            }.buttonStyle(.plain).foregroundStyle(.mint)
        }
    }
}
