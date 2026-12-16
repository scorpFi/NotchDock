import SwiftUI
@testable import NotchDock

@main struct DrawerLifecycleCheck {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "NotchDock.test." + UUID().uuidString)!
        let root = URL.temporaryDirectory.appendingPathComponent("Drawer-" + UUID().uuidString)
        let hover = HoverController()
        let tabs = DrawerTabs(defaults: defaults)
        let notes = NotesStore(storageURL: root.appendingPathComponent("notes.json"))
        let memory = MemoryStore(folder: root)
        let timer = TimerStore(defaults: defaults)
        let speech = PronunciationStore(defaults: defaults, imagesDirectory: root)
        let drawer = NotchContentView(hoverController: hover,
            calendarStore: CalendarStore(automaticRefresh: false),
            remindersStore: RemindersStore(automaticRefresh: false),
            notesStore: notes, shelfStore: ShelfStore(directory: root), timerStore: timer,
            musicStore: MusicStore(automaticRefresh: false), pronunciationStore: speech,
            launchAtLogin: LaunchAtLoginManager(), memory: memory, tabs: tabs, onQuit: {})
            .defaultAppStorage(defaults).environment(\.colorScheme, .dark)
        let frame = CGRect(origin: .zero, size: hover.metrics.windowFrame.size)
        let host = NSHostingView(rootView: drawer)
        host.frame = frame
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        func draw() {
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                preconditionFailure("Drawer did not lay out")
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            precondition(rep.pixelsWide > 0 && rep.pixelsHigh > 0)
        }
        draw()
        let session = WorkSession(name: "Test session", minutes: 15)
        memory.update(session)
        memory.resume(session, timer: timer)
        draw()
        for round in 1...3 {
            hover.toggleManual()
            precondition(hover.isExpanded)
            for module in NotchModule.allCases {
                tabs.selected = .tool(module)
                autoreleasepool { draw() }
            }
            for overlay in [HoverController.Overlay.tabs, .settings, .settingsTabs, .search, .cards] {
                hover.overlay = overlay
                autoreleasepool { draw() }
            }
            memory.draft = MemoryCard(title: "Draft \(round)")
            draw()
            hover.collapseImmediately()
            draw()
            precondition(!hover.isExpanded && hover.overlay == nil && memory.draft?.title == "Draft \(round)")
        }
        timer.pause()
        draw()
        precondition(memory.data.active == session.id)
        timer.reset()
        draw()
        precondition(memory.data.active == nil && memory.session?.completed == 0)
        print("Off-screen drawer passed 30 tool views, 15 overlays, draft retention and timer transitions")
    }
}
