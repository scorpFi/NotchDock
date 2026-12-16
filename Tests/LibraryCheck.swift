import AppKit
@testable import NotchDock

@main struct LibraryCheck {
    @MainActor static func main() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent("LibraryCheck-" + UUID().uuidString, isDirectory: true)
        let first = MemoryCard(title: "First", answer: "First explanation")
        let second = MemoryCard(title: "Second", answer: "Second explanation")
        let live = MemoryStore(folder: root)
        live.save(first)
        precondition(live.cards == [first], "First save failed: \(live.problem)")
        let stale = MemoryStore(folder: root)
        live.save(second)
        stale.draft = MemoryCard(title: "Third")
        stale.save(stale.draft!)
        precondition(stale.draft != nil && !stale.problem.isEmpty)
        precondition(MemoryStore(folder: root).cards == [second, first])

        let session = WorkSession(name: "Study")
        precondition(live.update(session))
        precondition(live.editSession(session.id) { $0.completed += 1 })
        precondition(live.editSession(session.id) { $0.cards.append(first.id) })
        precondition(live.session?.completed == 1 && live.session?.cards == [first.id])
        live.editNextStep("Begin here", for: session.id)
        live.editAnnotation("Draft", for: first.id)
        live.editAnnotation("Final", for: first.id)
        precondition(live.matches("Final") == [first])
        precondition(MemoryStore(folder: root).data.annotations.isEmpty)
        precondition(live.flushText())
        let flushed = MemoryStore(folder: root)
        precondition(flushed.session?.next == "Begin here" && flushed.data.annotations[first.id] == "Final")
        live.editAnnotation("After quit", for: second.id)
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        precondition(MemoryStore(folder: root).data.annotations[second.id] == "After quit")
        let wide = MemoryCard(title: String(repeating: "𐐀", count: 65))
        let export = try MemoryStore.writeMarkdown([first, wide], annotations: flushed.data.annotations,
                                                    sessions: flushed.data.sessions, into: root)
        let names = try FileManager.default.contentsOfDirectory(atPath: export.path)
        precondition(names.count == 3 && names.allSatisfy { $0.utf8.count <= 255 })
        let content = try String(contentsOf: export.appendingPathComponent("1 First.md"), encoding: .utf8)
        let history = try String(contentsOf: export.appendingPathComponent("Focus sessions.md"), encoding: .utf8)
        precondition(content.hasSuffix("Final") && history.contains("First") && history.contains("Begin here"))

        let file = root.appendingPathComponent("Library-v1.json")
        let valid = try Data(contentsOf: file)
        let backup = root.appendingPathComponent("Before-test.json")
        try valid.write(to: backup)
        let malformed = [
            MemoryData(cards: [first, first]),
            MemoryData(sessions: [session, session]),
            MemoryData(sessions: [WorkSession(minutes: 181)]),
            MemoryData(sessions: [WorkSession(completed: Int.max)]),
            MemoryData(practice: [first.id: Practice(days: Int.max)]),
            MemoryData(practice: [first.id: Practice(attempts: Int.max)])
        ]
        for (i, state) in malformed.enumerated() {
            let bytes = try JSONEncoder().encode(state)
            let badBackup = root.appendingPathComponent("Before-bad-\(i).json")
            try bytes.write(to: badBackup)
            do {
                try live.restore(badBackup)
                preconditionFailure("Accepted invalid backup \(i)")
            } catch {}
            let unchanged = try Data(contentsOf: file)
            precondition(unchanged == valid)
            let directory = root.appendingPathComponent("Invalid-\(i)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let invalid = directory.appendingPathComponent("Library-v1.json")
            try bytes.write(to: invalid)
            let locked = MemoryStore(folder: directory)
            locked.save(second)
            let preserved = try Data(contentsOf: invalid)
            precondition(!locked.problem.isEmpty && locked.cards.isEmpty && preserved == bytes)
            let recovery = directory.appendingPathComponent("Before-good.json")
            try valid.write(to: recovery)
            try locked.restore(recovery)
            precondition(locked.cards == [second, first] && locked.problem.isEmpty)
            let copies = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("Before-restore-") }
            let saved = try Data(contentsOf: copies[0])
            precondition(copies.count == 1 && saved == bytes)
        }
        let symlink = root.appendingPathComponent("Before-link.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: backup)
        do {
            try live.restore(symlink)
            preconditionFailure("Accepted symlink as a local backup")
        } catch {}

        let items = (0..<10_000).map { MemoryCard(title: "Example \($0)", answer: "Calculus lecture") }
        precondition(live.change { $0.cards = items })
        let full = MemoryStore(folder: root)
        precondition(full.cards == items)
        full.selected = items.last?.id
        let elapsed = ContinuousClock().measure {
            for item in items {
                precondition(full.card(id: item.id) == item && full.current?.id == items.last?.id)
            }
        }
        precondition(full.nextReview == full.upcoming.first)
        precondition(full.matches("lecture").count == 10_000 && full.matches("lecture\t9999") == [items[9999]])
        precondition(full.matches("annotation").isEmpty)
        precondition(full.change {
            $0.annotations[items[500].id] = "Annotation"
            $0.practice[items[800].id] = Practice(due: .distantPast)
        })
        precondition(full.matches("annotation") == [items[500]] && full.nextReview == items[800])
        precondition(full.change { $0.archived = [items[800].id] })
        precondition(full.card(id: items[800].id) == nil && full.nextReview == items[0])
        var reads = 0
        for _ in 1...100 {
            full.loadOriginals { reads += 1; return [first, first, items[0]] }
        }
        precondition(reads == 0)
        precondition(full.cards.count == 10_000 && full.card(id: first.id) == first)
        precondition(reads == 1)
        full.loadOriginals { [] }
        precondition(full.card(id: first.id) == nil)
        let cancelled = Task { await Connections.rank("calculus", among: items) }
        cancelled.cancel()
        let results = await cancelled.value
        precondition(results.isEmpty)
        full.editAnnotation("Pending at restore", for: items[0].id)
        try full.restore(backup)
        precondition(full.cards == [second, first] && full.selected == nil && full.matches("annotation").isEmpty)
        let savedCopies = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("Before-restore-") }
        precondition(savedCopies.count == 1)
        let previous = try JSONDecoder().decode(MemoryData.self, from: Data(contentsOf: savedCopies[0]))
        precondition(previous.annotations[items[0].id] == "Pending at restore")
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let notes = NotesStore(storageURL: root.appendingPathComponent("Notes.json"))
        let maths = ConceptStore(defaults: defaults)
        let coding = ConceptStore(.coding, defaults: defaults)
        let speech = PronunciationStore(defaults: defaults, imagesDirectory: root)
        full.connect(notes, maths, coding, speech)
        let id = notes.notes[0].id
        precondition(full.card(id: id.uuidString)?.kind == "Note")
        for i in 0..<100 { notes.updateTitle(id: id, title: "Version \(i)") }
        notes.flushPendingSave()
        for _ in 0..<100 where full.card(id: id.uuidString)?.title != "Version 99" {
            try await Task.sleep(for: .milliseconds(5))
        }
        precondition(full.card(id: id.uuidString)?.title == "Version 99")
        print("Library checks passed: stale saves, recovery, integrity, cancellation and 10,000 indexed card lookups in \(elapsed)")
    }
}
