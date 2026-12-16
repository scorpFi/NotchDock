import AppKit
@testable import NotchDock

@main struct ReliabilityCheck {
    @MainActor static func main() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent("NotchDock-fixtures-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "NotchDock.test." + UUID().uuidString)!
        try await midnight()
        try notes(in: root)
        try await shelf(in: root)
        try await vocabulary(defaults, in: root)
        try timer(defaults)
        print("Day rollover, notes, shelf, vocabulary and timer resilience passed")
    }

    @MainActor static func midnight() async throws {
        let center = NotificationCenter()
        var changes = 0
        let token = center.observeDayChange {
            MainActor.preconditionIsolated()
            changes += 1
        }
        defer { center.removeObserver(token) }
        await Task.detached {
            dispatchPrecondition(condition: .notOnQueue(.main))
            for _ in 0..<100 { center.post(name: .NSCalendarDayChanged, object: nil) }
        }.value
        for _ in 0..<100 where changes < 100 { try await Task.sleep(for: .milliseconds(5)) }
        precondition(changes == 100)
        print("100 background midnight notifications delivered on the main actor")
    }

    @MainActor static func notes(in root: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let same = QuickNote(body: "Keep me")
        for data in [Data("broken".utf8), try encoder.encode([same, same])] {
            let path = root.appendingPathComponent(UUID().uuidString)
            try data.write(to: path)
            let notes = NotesStore(storageURL: path)
            precondition(notes.loadFailed && notes.problem != nil && notes.createNote() == nil)
            precondition(!notes.capture("different") && notes.createScratchpad(named: "New") == nil)
            notes.flushPendingSave()
            let after = try Data(contentsOf: path)
            precondition(after == data)
        }
        let file = root.appendingPathComponent("notes.json")
        let items = (0..<10000).map { QuickNote(title: "Test \($0)", body: "Body") }
        try encoder.encode(items).write(to: file)
        let clock = ContinuousClock()
        let start = clock.now
        let notes = NotesStore(storageURL: file)
        let loaded = clock.now
        precondition(notes.noteIDs.count == 10000)
        for _ in 0..<1000 { precondition(notes.sortedNotes.count == 10000) }
        let sorted = clock.now
        let id = items[123].id
        notes.togglePin(id: id)
        notes.updateTitle(id: id, title: "Saved")
        precondition(notes.sortedNotes.first?.title == "Saved")
        notes.flushPendingSave()
        let reopened = NotesStore(storageURL: file)
        precondition(reopened.notes.count == items.count && reopened.sortedNotes.first?.title == "Saved")
        reopened.updateTitle(id: id, title: "Newer edit")
        precondition(reopened.flushPendingSave())
        notes.updateTitle(id: id, title: "Stale edit")
        precondition(!notes.flushPendingSave() && notes.problem != nil)
        precondition(NotesStore(storageURL: file).sortedNotes.first?.title == "Newer edit")
        print("10,000 notes loaded in", start.duration(to: loaded), "1,000 sorted reads in", loaded.duration(to: sorted))
    }

    @MainActor static func shelf(in root: URL) async throws {
        let broken = root.appendingPathComponent("broken-shelf")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        let index = broken.appendingPathComponent("shelf.json")
        let bytes = Data("not JSON".utf8)
        try bytes.write(to: index)
        let unreadable = ShelfStore(directory: broken)
        precondition(unreadable.problem != nil)
        unreadable.addFiles([index])
        let after = try Data(contentsOf: index)
        precondition(after == bytes && !unreadable.importing)

        let folder = root.appendingPathComponent("shelf")
        let shelf = ShelfStore(directory: folder)
        let file = root.appendingPathComponent("original.txt")
        try bytes.write(to: file)
        shelf.addFiles([file, file, root])
        for _ in 0..<500 where shelf.importing { try await Task.sleep(for: .milliseconds(10)) }
        precondition(!shelf.importing && shelf.items.count == 1 && shelf.problem != nil)
        let copy = shelf.items[0].url
        let copied = try Data(contentsOf: copy)
        precondition(copied == bytes && copy != file)
        let vault = folder.appendingPathComponent("ShelfFiles")
        shelf.addFiles([copy, vault])
        for _ in 0..<500 where shelf.importing { try await Task.sleep(for: .milliseconds(10)) }
        let restored = ShelfStore(directory: folder)
        precondition(!shelf.importing && shelf.items.count == 1 && restored.items.map(\.id) == shelf.items.map(\.id) && restored.items[0].url == copy)
        print("Shelf rejects recursive folder copies and preserves damaged indexes")
    }

    @MainActor static func vocabulary(_ defaults: UserDefaults, in directory: URL) async throws {
        let words = PronunciationStore(defaults: defaults, imagesDirectory: directory)
        precondition(words.imageURL(for: "../notes.json") == nil)
        precondition(words.imageURL(for: UUID().uuidString + ".jpg") != nil)
        words.saveDailyWord(word: "First", meaning: "1", sentence: "")
        words.saveDailyWord(word: "Second", meaning: "2", sentence: "")
        precondition(words.currentWord?.word == "Second" && words.pastWords.first?.word == "First")
        words.selectPastWord(words.pastWords[0])
        await Task.yield()
        let restored = PronunciationStore(defaults: defaults, imagesDirectory: directory)
        precondition(restored.currentWord?.word == "First" && restored.pastWords.first?.word == "Second")
        let broken = Data("invalid".utf8)
        defaults.set(broken, forKey: "Pronunciation.DailyWord.Past")
        let locked = PronunciationStore(defaults: defaults, imagesDirectory: directory)
        locked.refreshDayRollover()
        locked.saveDailyWord(word: "New", meaning: "New", sentence: "")
        precondition(locked.loadError != nil && defaults.data(forKey: "Pronunciation.DailyWord.Past") == broken)
    }

    @MainActor static func timer(_ defaults: UserDefaults) throws {
        let key = "NotchDock.focus.v1"
        let store = TimerStore(defaults: defaults)
        store.adjustMinutes(by: .max)
        precondition(store.remainingSeconds == 10800)
        store.adjustMinutes(by: .min)
        precondition(store.remainingSeconds == 60)
        var snapshot = try JSONSerialization.jsonObject(with: defaults.data(forKey: key)!) as! [String: Any]
        snapshot["deadline"] = 1e100
        defaults.set(try JSONSerialization.data(withJSONObject: snapshot), forKey: key)
        let future = TimerStore(defaults: defaults)
        precondition(future.isRunning && future.remainingSeconds <= 60)
        future.reset()
        snapshot["sessions"] = Int.max
        defaults.set(try JSONSerialization.data(withJSONObject: snapshot), forKey: key)
        precondition(!TimerStore(defaults: defaults).isRunning)
    }
}
