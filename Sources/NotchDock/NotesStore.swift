import AppKit
import Combine
import Foundation

struct QuickNote: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var body: String
    /// Rich text (RTF) of the body, holding embedded links. `body` stays the plain-text
    /// mirror used for search, previews and copying. Nil for notes written before links.
    var richBody: Data?
    var isPinned: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "",
        body: String = "",
        richBody: Data? = nil,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.richBody = richBody
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var displayTitle: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty {
            return trimmedTitle
        }
        let lines = nonEmptyBodyLines
        if let first = lines.first {
            return first
        }
        return "New Note"
    }

    var previewLine: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = nonEmptyBodyLines
        if !trimmedTitle.isEmpty {
            return lines.first ?? "No text"
        }
        if lines.count > 1 {
            return lines[1]
        }
        return "No additional text"
    }

    var plainTextForClipboard: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty && !trimmedBody.isEmpty {
            return "\(trimmedTitle)\n\n\(trimmedBody)"
        }
        if !trimmedTitle.isEmpty {
            return trimmedTitle
        }
        return trimmedBody
    }

    var wordCount: Int {
        let combined = "\(title) \(body)"
        return combined.split { $0.isWhitespace || $0.isNewline }.count
    }

    private var nonEmptyBodyLines: [String] {
        body
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

@MainActor
final class NotesStore: ObservableObject {
    @Published private(set) var notes: [QuickNote] = [] {
        didSet {
            sortedCache = nil
            if oldValue.count != notes.count { noteIDs = Set(notes.map(\.id)) }
        }
    }
    private var sortedCache: [QuickNote]?
    private(set) var noteIDs = Set<UUID>()
    @Published private(set) var problem: String?
    private(set) var loadFailed = false
    private var needsSave = false
    @Published var selectedNoteID: UUID?
    @Published var searchText: String = ""
    @Published private(set) var recentlyDeleted: QuickNote?

    private var snapshot: LocalSnapshot
    private var saveWorkItem: DispatchWorkItem?
    private var undoClearWorkItem: DispatchWorkItem?

    init(storageURL: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("NotchDock", isDirectory: true)
        snapshot = LocalSnapshot(storageURL ?? dir.appendingPathComponent("notes.json"))

        loadNotes()

        if notes.isEmpty && !loadFailed {
            let starter = QuickNote()
            notes = [starter]
            selectedNoteID = starter.id
            persistNow()
        } else {
            selectedNoteID = sortedNotes.first?.id
        }
    }

    var sortedNotes: [QuickNote] {
        if let sortedCache { return sortedCache }
        let sorted = notes.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.updatedAt > rhs.updatedAt
        }
        sortedCache = sorted
        return sorted
    }

    var filteredNotes: [QuickNote] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sortedNotes }
        return sortedNotes.filter { note in
            note.title.localizedCaseInsensitiveContains(query)
                || note.body.localizedCaseInsensitiveContains(query)
        }
    }

    var selectedNote: QuickNote? {
        guard let selectedNoteID else { return nil }
        return notes.first(where: { $0.id == selectedNoteID })
    }

    @discardableResult
    func createNote() -> QuickNote? {
        guard !loadFailed else { return nil }
        // Reuse an already-empty note if the user just clicked + on a blank one
        if let existingEmpty = notes.first(where: {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) {
            selectedNoteID = existingEmpty.id
            searchText = ""
            return existingEmpty
        }

        let note = QuickNote()
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        searchText = ""
        persistNow()
        return note
    }

    func createScratchpad(named name: String) -> QuickNote? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let note = QuickNote(title: title)
        let next = [note] + notes
        guard write(next) else { return nil }
        notes = next
        return note
    }

    func updateTitle(id: UUID, title: String) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[idx].title != title else { return }
        var note = notes[idx]
        note.title = title
        note.updatedAt = Date()
        notes[idx] = note
        scheduleSave()
    }

    func updateRichBody(id: UUID, plain: String, rich: Data?) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[idx].body != plain || notes[idx].richBody != rich else { return }
        var note = notes[idx]
        note.body = plain
        note.richBody = rich
        note.updatedAt = Date()
        notes[idx] = note
        scheduleSave()
    }

    func togglePin(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[idx].isPinned.toggle()
        persistNow()
    }

    func deleteNote(id: UUID) {
        guard let idx = notes.firstIndex(where: { $0.id == id }) else { return }
        let removed = notes.remove(at: idx)
        recentlyDeleted = removed

        undoClearWorkItem?.cancel()
        let clearWork = DispatchWorkItem { [weak self] in
            self?.recentlyDeleted = nil
        }
        undoClearWorkItem = clearWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: clearWork)

        if selectedNoteID == id {
            selectedNoteID = sortedNotes.first?.id
        }
        persistNow()
    }

    func undoDelete() {
        guard let note = recentlyDeleted else { return }
        undoClearWorkItem?.cancel()
        undoClearWorkItem = nil
        recentlyDeleted = nil
        notes.insert(note, at: 0)
        selectedNoteID = note.id
        persistNow()
    }

    func copyToClipboard(id: UUID) {
        guard let note = notes.first(where: { $0.id == id }) else { return }
        let text = note.plainTextForClipboard
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @discardableResult
    func flushPendingSave() -> Bool {
        if needsSave { persistNow() }
        return !needsSave
    }

    private func scheduleSave() {
        needsSave = true
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.saveWorkItem = nil
            self.persistNow()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func loadNotes() {
        do {
            let data = try snapshot.load()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let loaded = try decoder.decode([QuickNote].self, from: data)
            guard Set(loaded.map(\.id)).count == loaded.count else { throw CocoaError(.fileReadCorruptFile) }
            notes = loaded
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            loadFailed = true
            problem = "Could not read notes.json. Your file is unchanged. Check the file and reopen NotchDock."
        }
    }

    // Capture without changing the open note or its search filter.
    func capture(_ body: String) -> Bool {
        let next = [QuickNote(body: body)] + notes
        guard write(next) else { return false }
        notes = next
        return true
    }

    private func persistNow() {
        needsSave = !write(notes)
    }

    private func write(_ contents: [QuickNote]) -> Bool {
        guard !loadFailed else { return false }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(contents)
            try snapshot.save(data)
            saveWorkItem?.cancel()
            saveWorkItem = nil
            needsSave = false
            if problem != nil { problem = nil }
            return true
        } catch CocoaError.fileWriteFileExists {
            problem = "Notes changed on disk. Copy your edits before reopening NotchDock."
            return false
        } catch {
            problem = "Could not save notes. Check available space and folder permissions."
            return false
        }
    }
}
