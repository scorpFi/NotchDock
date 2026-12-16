import AppKit
import Combine
import NaturalLanguage

struct MemoryCard: Codable, Identifiable, Equatable, Sendable {
    var id = UUID().uuidString
    var kind = "Reading"
    var title = ""
    var answer = ""
    var source = ""
    var passage = ""
    var question = ""
    var connectionText: String {
        if kind == "Word" { return title }
        return String((title + " " + answer + " " + passage).prefix(280))
    }
    var searchable: String { [title, kind, answer, source, passage, question].joined(separator: " ") }
    var markdown: String {
        ["# " + title, kind, question, passage, answer, source].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static func concept(_ item: StudyConcept) -> Self {
        .init(id: item.id.uuidString, kind: item.language ?? "Maths", title: item.name,
              answer: [item.meaning, item.formula, item.example].filter { !$0.isEmpty }.joined(separator: "\n\n"))
    }
}

struct Practice: Codable, Equatable {
    var days = 0
    var due = Date()
    var dates: [Date]?
    var last: Date?
    var attempts = 0
    var misses = 0
    var response = ""
    enum Grade: String, CaseIterable { case again = "Again", almost = "Almost", got = "Got it" }
    mutating func mark(_ grade: Grade, at now: Date = Date()) {
        dates = (dates ?? []) + [now]
        last = now
        attempts += 1
        if grade == .again { misses += 1 }
        switch grade {
        case .again: days = 0
        case .almost: days = 1
        case .got: days = min(180, max(3, days * 2))
        }
        due = days == 0 ? now.addingTimeInterval(600) :
            Calendar.current.date(byAdding: .day, value: days, to: now) ?? now
    }
}

struct WorkSession: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var next = ""
    var resources: [URL] = []
    var cards: [String] = []
    var minutes = 25
    var starts: [Date] = []
    var completed = 0
}

struct MemoryData: Codable {
    var cards: [MemoryCard] = []
    var practice: [String: Practice] = [:]
    var sessions: [WorkSession] = []
    var active: UUID?
    var annotations: [String: String] = [:]
    var dismissed: [String: [String]] = [:]
    var attempts: [String: [String]] = [:]
    var archived: Set<String>?

    // Decoding alone accepts duplicate SwiftUI identities and counters that
    // would overflow during the next review or timer completion.
    func validate() throws {
        guard cards.allSatisfy({ !$0.id.isEmpty }),
              Set(cards.map(\.id)).count == cards.count,
              Set(sessions.map(\.id)).count == sessions.count,
              sessions.allSatisfy({
                  (1...180).contains($0.minutes) && (0..<Int.max).contains($0.completed)
                      && Set($0.cards).count == $0.cards.count
                      && Set($0.resources).count == $0.resources.count
              }),
              practice.values.allSatisfy({
                  (0...180).contains($0.days) && (0..<Int.max).contains($0.attempts)
                      && (0...$0.attempts).contains($0.misses)
              }) else { throw CocoaError(.fileReadCorruptFile) }
    }
}

@MainActor final class MemoryStore: ObservableObject {
    @Published private(set) var data = MemoryData() {
        didSet {
            if data.cards != oldValue.cards || data.practice != oldValue.practice || data.archived != oldValue.archived {
                invalidateIndex()
            } else if data.annotations != oldValue.annotations {
                cachedSearch = nil
            }
        }
    }
    @Published var selected: String?
    @Published var sessionID: UUID?
    @Published var draft: MemoryCard?
    @Published var reviewing = false
    @Published var revealed = false
    @Published var response = ""
    @Published var filter = ""
    @Published var lab = false
    @Published var lesson = "Spread"
    @Published var notice = ""
    @Published var problem = ""
    private let folder: URL
    private var snapshot: LocalSnapshot
    private var locked = false
    private var sourceChanges: AnyCancellable?
    private var pendingOriginals: (() -> [MemoryCard])?
    private var originals: [MemoryCard] = []
    private var termination: AnyCancellable?
    private var pendingText: Task<Void, Never>?
    private(set) var exporting = false

    private struct CardIndex {
        var cards: [MemoryCard] = []
        var offsets: [String: Int] = [:]
        var earliest: (card: MemoryCard, due: Date)?
        var unreviewed: MemoryCard?

        init(_ data: MemoryData, _ originals: [MemoryCard]) {
            for source in [data.cards, originals] {
                for card in source where data.archived?.contains(card.id) != true && offsets[card.id] == nil {
                    offsets[card.id] = cards.count
                    cards.append(card)
                    if let due = data.practice[card.id]?.due {
                        if due < (earliest?.due ?? .distantFuture) { earliest = (card, due) }
                    } else if unreviewed == nil && card.kind != "Note" && !card.answer.isEmpty {
                        unreviewed = card
                    }
                }
            }
        }
    }
    private var cachedIndex: CardIndex?
    private var cachedSearch: (query: String, cards: [MemoryCard])?
    private var index: CardIndex {
        if let cachedIndex { return cachedIndex }
        if let pendingOriginals {
            originals = pendingOriginals()
            self.pendingOriginals = nil
        }
        let result = CardIndex(data, originals)
        cachedIndex = result
        return result
    }

    private func invalidateIndex() {
        cachedIndex = nil
        cachedSearch = nil
    }

    func connect(_ notes: NotesStore, _ maths: ConceptStore, _ coding: ConceptStore, _ speech: PronunciationStore) {
        guard sourceChanges == nil else { return }
        let readCards = { [weak notes, weak maths, weak coding, weak speech] () -> [MemoryCard] in
            var seen = Set<String>()
            let entries = ([speech?.currentWord].compactMap { $0 } + (speech?.pastWords ?? []))
                .filter { seen.insert($0.id).inserted }
            let vocabulary = entries.map { MemoryCard(id: "word:" + $0.id, kind: "Word", title: $0.word,
                answer: [$0.ipa, $0.meaning, $0.sentence].joined(separator: "\n")) }
            let concepts = (maths?.concepts ?? []) + (coding?.concepts ?? [])
            return vocabulary + concepts.map(MemoryCard.concept) +
                (notes?.notes ?? []).map { MemoryCard(id: $0.id.uuidString, kind: "Note", title: $0.displayTitle, answer: $0.body) }
        }
        loadOriginals(readCards)
        sourceChanges = Publishers.MergeMany([
            notes.$notes.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            maths.$concepts.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            coding.$concepts.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            speech.$pastWords.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            speech.$currentWord.dropFirst().map { _ in () }.eraseToAnyPublisher()
        ])
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.loadOriginals(readCards) }
    }

    // Typing in Notes can emit several updates per keystroke. Read the latest
    // sources only once, when a card is next requested.
    func loadOriginals(_ read: @escaping () -> [MemoryCard]) {
        if pendingOriginals == nil { objectWillChange.send() }
        pendingOriginals = read
        invalidateIndex()
    }
    var cards: [MemoryCard] { index.cards }
    func card(id: String) -> MemoryCard? {
        let index = self.index
        return index.offsets[id].map { index.cards[$0] }
    }
    var current: MemoryCard? { selected.flatMap { card(id: $0) } ?? cards.first }
    var nextReview: MemoryCard? {
        if let first = index.earliest, first.due <= Date() { return first.card }
        return index.unreviewed
    }
    var session: WorkSession? { data.sessions.first { $0.id == sessionID } ?? data.sessions.first }
    var upcoming: [MemoryCard] {
        let now = Date()
        return cards.filter { card in
            if let state = data.practice[card.id] { return state.due <= now }
            return card.kind != "Note" && !card.answer.isEmpty
        }.sorted { (data.practice[$0.id]?.due ?? now) < (data.practice[$1.id]?.due ?? now) }
    }

    init(folder: URL = URL.applicationSupportDirectory.appendingPathComponent("NotchDock/Memory")) {
        self.folder = folder
        snapshot = LocalSnapshot(folder.appendingPathComponent("Library-v1.json"))
        termination = NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.flushText() }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let loaded = try JSONDecoder().decode(MemoryData.self, from: snapshot.load())
            try loaded.validate()
            data = loaded
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            locked = true
            problem = "Library unavailable. Original file preserved. " + error.localizedDescription
        }
    }

    @discardableResult
    func change(_ edit: (inout MemoryData) -> Void) -> Bool {
        guard !locked else { problem = "Read-only library. Check your local backups."; return false }
        var updated = data
        edit(&updated)
        do {
            try persist(updated, restoring: false)
            return true
        } catch CocoaError.fileWriteFileExists {
            problem = "Library changed on disk. Copy your edits and reopen NotchDock before saving."
            return false
        } catch { problem = error.localizedDescription; return false }
    }

    // Coalesce typing only. Any other save includes the current text, and
    // closing the editor or quitting forces the remaining write immediately.
    func editAnnotation(_ text: String, for id: String) {
        guard card(id: id) != nil else { return }
        editText { $0.annotations[id] = text }
    }

    func editNextStep(_ text: String, for id: UUID) {
        guard let i = data.sessions.firstIndex(where: { $0.id == id }) else { return }
        editText { $0.sessions[i].next = text }
    }

    private func editText(_ edit: (inout MemoryData) -> Void) {
        guard !locked else { problem = "Read-only library. Check your local backups."; return }
        edit(&data)
        pendingText?.cancel()
        pendingText = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.flushText()
        }
    }

    @discardableResult
    func flushText() -> Bool {
        pendingText == nil || change { _ in }
    }

    private func persist(_ updated: MemoryData, restoring: Bool) throws {
        try updated.validate()
        let bytes = try JSONEncoder().encode(updated)
        let backupName = restoring ? "Before-restore-" + UUID().uuidString : "Before-\(Int(Date().timeIntervalSince1970 / 86400))"
        let backup = folder.appendingPathComponent(backupName + ".json")
        try snapshot.save(bytes, restoring: restoring, backup: backup)
        pendingText?.cancel()
        pendingText = nil
        data = updated
        problem = ""
    }

    func show(_ card: MemoryCard, quiz: Bool = false) {
        guard draft == nil else { notice = "Finish your open capture first"; return }
        selected = card.id
        lab = false
        reviewing = quiz
        revealed = false
        response = ""
        filter = ""
    }

    func save(_ value: MemoryCard) {
        var card = value
        card.title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !card.title.isEmpty else { return }
        if change({ state in
            if let i = state.cards.firstIndex(where: { $0.id == card.id }) { state.cards[i] = card }
            else { state.cards.insert(card, at: 0) }
        }) { draft = nil; show(card); notice = "Saved" }
    }

    func grade(_ choice: Practice.Grade, card: MemoryCard) {
        var p = data.practice[card.id] ?? Practice()
        p.mark(choice)
        p.response = response
        if change({ state in
            state.practice[card.id] = p
            if !response.isEmpty { state.attempts[card.id, default: []].append(response) }
        }) {
            show(card)
            notice = "Next review " + p.due.formatted(date: .abbreviated, time: .shortened)
        }
    }

    @discardableResult
    func update(_ session: WorkSession) -> Bool {
        guard change({ state in
            if let i = state.sessions.firstIndex(where: { $0.id == session.id }) { state.sessions[i] = session }
            else { state.sessions.insert(session, at: 0) }
        }) else { return false }
        sessionID = session.id
        return true
    }

    @discardableResult
    func editSession(_ id: UUID, _ edit: (inout WorkSession) -> Void) -> Bool {
        guard var latest = data.sessions.first(where: { $0.id == id }) else { return false }
        edit(&latest)
        return update(latest)
    }

    func resume(_ session: WorkSession, timer: TimerStore) {
        guard !timer.isRunning && !timer.isPaused else { notice = "Finish or reset the current timer first."; return }
        var item = data.sessions.first(where: { $0.id == session.id }) ?? session
        item.starts.append(Date())
        guard change({ state in
            state.sessions.removeAll { $0.id == item.id }
            state.sessions.insert(item, at: 0)
            state.active = item.id
        }) else { return }
        sessionID = item.id
        for url in item.resources {
            if !Self.supported(url) || !NSWorkspace.shared.open(url) { notice = "Couldn’t open " + url.lastPathComponent }
        }
        if draft == nil, let first = item.cards.lazy.compactMap({ self.card(id: $0) }).first { show(first) }
        timer.beginFocus(item.minutes)
    }

    static func supported(_ url: URL) -> Bool {
        if url.isFileURL {
            return ["pdf","docx","pptx","xlsx","txt","md","csv","pages","numbers","key","rtf","png","jpg"].contains(url.pathExtension.lowercased())
        }
        return ["https","http"].contains(url.scheme?.lowercased()) && url.host != nil
    }

    func export(_ items: [MemoryCard], includeSessions: Bool = false) {
        guard !exporting else { notice = "Export already in progress"; return }
        let panel = NSOpenPanel()
        panel.prompt = "Export Markdown"
        panel.message = "Choose a folder or an Obsidian vault. Existing files stay untouched."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let root = panel.url else { return }
        exporting = true
        notice = "Exporting \(items.count) cards…"
        let annotations = data.annotations
        let sessions = includeSessions ? data.sessions : []
        Task {
            defer { exporting = false }
            do {
                let dir = try await Task.detached(priority: .utility) {
                    try Self.writeMarkdown(items, annotations: annotations, sessions: sessions, into: root)
                }.value
                notice = "Exported \(items.count) to \(dir.lastPathComponent)"
            } catch { problem = "Export incomplete. " + error.localizedDescription }
        }
    }

    nonisolated static func writeMarkdown(_ items: [MemoryCard], annotations: [String: String],
                                          sessions: [WorkSession], into root: URL) throws -> URL {
        let dir = root.appendingPathComponent("NotchDock " + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        for (i, card) in items.enumerated() {
            var name = String(card.title.prefix(65)).components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }.joined(separator: " ")
            while name.utf8.count > 220 { name.removeLast() }
            let text = card.markdown + "\n\n" + (annotations[card.id] ?? "")
            try Data(text.utf8).write(to: dir.appendingPathComponent("\(i + 1) \(name).md"), options: .withoutOverwriting)
        }
        if !sessions.isEmpty {
            let titles = Dictionary(items.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
            let sections = sessions.map { session in
                let names = session.cards.compactMap { titles[$0] }
                return (["## " + session.name, session.next] + session.resources.map(\.absoluteString) + names).joined(separator: "\n\n")
            }
            try Data(sections.joined(separator: "\n\n").utf8).write(to: dir.appendingPathComponent("Focus sessions.md"), options: .withoutOverwriting)
        }
        return dir
    }

    func restoreBackup() {
        guard data.active == nil, draft == nil else { notice = "Finish your session and capture first."; return }
        let picker = NSOpenPanel()
        picker.directoryURL = folder
        picker.prompt = "Restore"
        picker.message = "Choose a local Before backup. Your current library will be preserved alongside it."
        picker.allowedContentTypes = [.json]
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do { try restore(url) } catch { problem = error.localizedDescription }
    }

    func restore(_ url: URL) throws {
        guard url.isFileURL, url.lastPathComponent.hasPrefix("Before-"), url.pathExtension == "json",
              url.resolvingSymlinksInPath().deletingLastPathComponent().path == folder.resolvingSymlinksInPath().path else {
            throw CocoaError(.fileReadNoPermission)
        }
        let metadata = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard metadata.isRegularFile == true, metadata.isSymbolicLink != true else { throw CocoaError(.fileReadNoPermission) }
        var backup = try JSONDecoder().decode(MemoryData.self, from: Data(contentsOf: url))
        backup.active = nil
        try backup.validate()
        guard flushText() else { throw CocoaError(.fileWriteUnknown) }
        try persist(backup, restoring: true)
        locked = false
        selected = nil
        sessionID = nil
        reviewing = false
        revealed = false
        lab = false
        response = ""
        filter = ""
        problem = ""
        notice = "Library restored"
    }

    func revealBackups() { NSWorkspace.shared.open(folder) }

    func matches(_ input: String) -> [MemoryCard] {
        let q = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return cards }
        if let cachedSearch, cachedSearch.query == q { return cachedSearch.cards }
        let results = search(q)
        cachedSearch = (q, results)
        return results
    }

    private func search(_ q: String) -> [MemoryCard] {
        if q == "words i struggle with" {
            return cards.filter { $0.kind == "Word" && (data.practice[$0.id]?.misses ?? 0) > 0 }
        }
        let words = q.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var titleHits = [MemoryCard]()
        var otherHits = [MemoryCard]()
        for item in cards {
            let text = item.searchable + " " + (data.annotations[item.id] ?? "")
            guard words.allSatisfy({ text.localizedStandardContains($0) }) else { continue }
            if item.title.localizedStandardContains(q) { titleHits.append(item) }
            else { otherHits.append(item) }
        }
        return titleHits + otherHits
    }
}

enum Connections {
    static func rank(_ query: String, among cards: [MemoryCard], suggesting: Bool = false) async -> [MemoryCard] {
        guard !Task.isCancelled, !cards.isEmpty else { return [] }
        let task = Task.detached(priority: .utility) { () -> [MemoryCard] in
            let embedding = NLEmbedding.sentenceEmbedding(for: .english)
            func terms(_ text: String) -> Set<String> {
                Set(text.lowercased().split { !$0.isLetter }.filter { $0.count > 3 }.map(String.init))
                    .subtracting(["that","this","with","from","have","your","what","when","then","into","each","reading","noun","verb","adjective","adverb","their","they","there","would","could","which","will","about","more","than","where","some","were","example","only","these","that","other","also","value"])
            }
            let keys = terms(query)
            var ranked = [(MemoryCard, Double)]()
            for card in cards {
                guard !Task.isCancelled else { return [] }
                let text = card.connectionText
                let shared = keys.intersection(terms(text)).count
                let score = autoreleasepool { 1 - (embedding?.distance(between: query, and: text) ?? 1) }
                if suggesting {
                    let titleMatch = !keys.isDisjoint(with: terms(card.title))
                    guard titleMatch || shared >= 2 || score > 0.79 || (shared > 0 && score > 0.58) else { continue }
                } else if shared == 0 && score < 0.64 { continue }
                ranked.append((card, Double(shared) + score))
            }
            return ranked.sorted { $0.1 > $1.1 }.prefix(5).map(\.0)
        }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }
}
