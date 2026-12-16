import SwiftUI
import Carbon.HIToolbox
@testable import NotchDock

@main struct MemoryCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        checkGlobalCapture()
        let root = URL.temporaryDirectory.appendingPathComponent("MemoryTest-" + UUID().uuidString)
        let store = MemoryStore(folder: root)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let timer = TimerStore(defaults: defaults)
        let first = MemoryCard(kind: "Theory", title: "Economies of scale", answer: "As output grows, fixed costs can be spread across more units.", source: "Seminar 5", passage: "Average cost falls as production increases.", question: "What happens to fixed costs per unit?")
        store.save(first)
        let word = MemoryCard(kind: "Word", title: "Elasticity", answer: "Sensitivity to a change in another variable.")
        store.save(word)
        precondition(store.matches("seminar scale") == [first])
        store.show(word, quiz: true)
        store.response = "Price sensitivity"
        store.grade(.again, card: word)
        precondition(store.upcoming == [first] && store.matches("words i struggle with") == [word])
        var practice = Practice()
        for (grade, day) in [(Practice.Grade.almost,1),(.got,3),(.got,6),(.again,0)] {
            practice.mark(grade)
            precondition(practice.days == day && practice.due > Date())
        }
        let session = WorkSession(name: "Business analytics", next: "Compare the two cost curves", cards: [first.id], minutes: 45)
        store.update(session)
        store.resume(session, timer: timer)
        precondition(timer.isRunning && timer.totalSeconds == 2700)
        timer.pause()
        store.resume(session, timer: timer)
        precondition(timer.isPaused && store.session?.starts.count == 1)
        timer.reset()
        let restored = MemoryStore(folder: root)
        precondition(restored.data.cards == [word,first] && restored.data.attempts[word.id] == ["Price sensitivity"])
        precondition(restored.session?.cards == [first.id])
        let backups = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("Before") }
        precondition(backups.count == 1)
        let recovery = try JSONDecoder().decode(MemoryData.self, from: Data(contentsOf: backups[0]))
        precondition(recovery.cards == [first])
        try restored.restore(backups[0])
        precondition(restored.cards == [first] && restored.session == nil)
        store.draft = word
        store.show(first)
        precondition(store.draft == word)
        store.draft = nil
        precondition(!MemoryStore.supported(URL(fileURLWithPath: "/tmp/test.app")))
        precondition(MemoryStore.supported(URL(string:"https://example.org")!))
        let corrupt = root.appendingPathComponent("Invalid")
        try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
        let invalid = corrupt.appendingPathComponent("Library-v1.json")
        try Data([1]).write(to: invalid)
        let locked = MemoryStore(folder: corrupt)
        locked.save(first)
        let preserved = try Data(contentsOf: invalid)
        precondition(!locked.problem.isEmpty && preserved == Data([1]))
        let unrelated = MemoryCard(kind: "Word", title: "Pansies", answer: "noun. Flowers.")
        let query = MemoryCard(kind: "Word", title: "Tuxedo", answer: "noun. Dinner jacket.")
        let result = await Connections.rank(query.connectionText, among: [unrelated], suggesting: true)
        precondition(result.isEmpty)
        let related = await Connections.rank("Fixed costs and output", among: [first], suggesting: true)
        precondition(related == [first])
        print("Memory, recovery, timer, connections and recall checks passed")
        if CommandLine.arguments.contains("--render") {
            let store = restored
            store.save(word)
            precondition(store.update(session))
            store.show(first)
            store.notice = ""
            let speech = PronunciationStore(defaults: defaults, imagesDirectory: root)
            let reminders = RemindersStore(automaticRefresh: false)
            let library = LibraryView(speech: speech, reminders: reminders, maths: ConceptStore(defaults: defaults), coding: ConceptStore(.coding, defaults: defaults), notes: NotesStore(storageURL: root.appendingPathComponent("notes.json")), open: { _ in })
            let hover = HoverController()
            hover.toggleManual()
            let rootView = NotchContentView(hoverController: hover, calendarStore: CalendarStore(automaticRefresh: false), remindersStore: reminders, notesStore: NotesStore(storageURL: root.appendingPathComponent("notes.json")), shelfStore: ShelfStore(directory: root), timerStore: timer, musicStore: MusicStore(automaticRefresh: false), pronunciationStore: speech, launchAtLogin: LaunchAtLoginManager(), memory: store, tabs: DrawerTabs(defaults: defaults), onQuit: {})
            try render(rootView, store, "today", width: 836, height: 380)
            precondition(store.problem.isEmpty)
            hover.picking = true
            try render(rootView, store, "picker", width: 836, height: 380)
            hover.searching = true
            precondition(!hover.picking)
            hover.picking = true
            hover.collapseImmediately()
            precondition(!hover.picking && !hover.searching)
            try render(library, store, "library")
            store.show(first, quiz: true)
            try render(library, store, "review")
            store.draft = first
            try render(library, store, "capture")
            try render(SessionsView(timer: timer, open: { _ in }, openCard: { store.show($0) }), store, "focus")
            store.lesson = "Supply & demand"
            try render(LearningLab(), store, "lab")
        }
    }

    @MainActor static func checkGlobalCapture() {
        let shortcut = CaptureKey()
        var calls = 0
        shortcut.action = { calls += 1 }
        precondition(shortcut.installHandler())
        defer { shortcut.unregister() }
        // Exercise the global handler independently of the in-drawer key monitor.
        func deliver(_ number: UInt32) -> OSStatus {
            var event: EventRef?
            precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                     0, 0, &event) == noErr)
            defer { ReleaseEvent(event) }
            var id = EventHotKeyID(signature: CaptureKey.signature, id: number)
            precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id) == noErr)
            return SendEventToEventTarget(event, GetApplicationEventTarget())
        }
        _ = deliver(99)
        precondition(calls == 0)
        precondition(deliver(CaptureKey.captureID) == noErr && calls == 1)
        print("Global capture handled exactly once and unrelated shortcut ignored")
    }

    @MainActor static func render<V: View>(_ view: V, _ store: MemoryStore, _ name: String, width: CGFloat = 756, height: CGFloat = 304) throws {
        let host = NSHostingView(rootView: view.environmentObject(store).environment(\.colorScheme, .dark)
            .frame(width: width, height: height).background(Color.black))
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/QA-\(name).png"))
    }
}
