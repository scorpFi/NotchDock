import SwiftUI
@testable import NotchDock

@main struct TabCheck {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "NotchDock.test." + UUID().uuidString)!
        let root = URL.temporaryDirectory.appendingPathComponent("TabCheck-" + UUID().uuidString)
        let path = root.appendingPathComponent("notes.json")
        let notes = NotesStore(storageURL: path)
        let original = notes.selectedNoteID
        for old in ["library", "focus"] {
            defaults.set(old, forKey: "startTab")
            precondition(DrawerTabs(defaults: defaults).selected == .tool(.today))
            precondition(defaults.string(forKey: "startTab") == "today")
            precondition(DrawerTab(id: old) == nil)
        }
        precondition(NotchModule.allCases.map(\.shortcut) == Array("1234567890").map(String.init))
        let tabs = DrawerTabs(defaults: defaults)
        precondition(tabs.pinned == [.tool(.calendar), .tool(.reminders), .tool(.notes)])
        tabs.add(.tool(.today))
        tabs.add(.tool(.notes))
        precondition(tabs.pinned.count == 3)
        precondition(notes.createScratchpad(named: "   ") == nil)
        let first = notes.createScratchpad(named: "  Project  ")!
        let second = notes.createScratchpad(named: "Project")!
        precondition(first.title == "Project" && second.id != first.id && notes.selectedNoteID == original)
        let pad = DrawerTab.scratchpad(first.id)
        tabs.add(pad)
        tabs.add(.scratchpad(second.id))
        tabs.add(.tool(.maths))
        tabs.start = pad
        notes.updateTitle(id: first.id, title: "Work")
        notes.updateRichBody(id: first.id, plain: "First draft", rich: nil)
        notes.flushPendingSave()
        let restored = DrawerTabs(defaults: defaults)
        let loaded = NotesStore(storageURL: path)
        precondition(restored.pinned == tabs.pinned && restored.selected == pad)
        precondition(pad.title(in: loaded.notes) == "Work")
        precondition(loaded.notes.first(where: { $0.id == first.id })?.body == "First draft")
        precondition(loaded.notes.first(where: { $0.id == second.id })?.body == "")
        for tab in tabs.pinned {
            tabs.selected = tab
            for wing: CGFloat in [174, 245, 256, 350] {
                let trailing = tabs.trailing(in: wing)
                let leading = tabs.visible(in: wing - 90, excluding: trailing)
                precondition(Set(leading).isDisjoint(with: trailing))
                precondition((leading + trailing).contains(tab))
                let overflow: CGFloat = leading.count + trailing.count < tabs.pinned.count ? 28 : 0
                precondition(leading.reduce(overflow) { $0 + $1.width(in: wing - 90) } <= wing - 90)
            }
            for width: CGFloat in [150, 175, 260, 400] {
                let visible = tabs.visible(in: width)
                precondition(visible.contains(tab))
                let overflow: CGFloat = visible.count < tabs.pinned.count ? 28 : 0
                precondition(visible.reduce(overflow) { $0 + $1.width(in: width) } <= width)
            }
        }
        restored.remove(pad)
        precondition(restored.selected == .tool(.today) && restored.start == .tool(.today))
        precondition(NotesStore(storageURL: path).notes.contains(where: { $0.id == first.id }))
        restored.add(pad)
        restored.reconcile(noteIDs: [first.id])
        precondition(restored.pinned.contains(pad) && !restored.pinned.contains(.scratchpad(second.id)))
        for tab in restored.pinned { restored.remove(tab) }
        precondition(DrawerTabs(defaults: defaults).pinned.isEmpty)
        print("Tab shortcuts, migration, persistence, overflow, editing and removal passed")
        guard CommandLine.arguments.contains("--render") else { return }
        for tab in tabs.pinned { restored.add(tab) }
        restored.start = pad
        let hover = HoverController()
        hover.toggleManual()
        let view = NotchContentView(hoverController: hover, calendarStore: CalendarStore(automaticRefresh: false),
            remindersStore: RemindersStore(automaticRefresh: false), notesStore: loaded, shelfStore: ShelfStore(directory: root),
            timerStore: TimerStore(defaults: defaults), musicStore: MusicStore(automaticRefresh: false),
            pronunciationStore: PronunciationStore(defaults: defaults, imagesDirectory: root), launchAtLogin: LaunchAtLoginManager(),
            memory: MemoryStore(folder: root), tabs: tabs, onQuit: {}).defaultAppStorage(defaults)
        tabs.selected = pad
        try render(view, "scratchpad")
        hover.picking = true
        try render(view, "tabs")
        hover.showSettings()
        precondition(hover.showingSettings && !hover.picking)
        try render(view, "settings")
        defaults.set(true, forKey: "showMeetings")
        defaults.set(false, forKey: "compactProgress")
        defaults.set("Relaxed", forKey: "hoverSpeed")
        tabs.start = .scratchpad(second.id)
        loaded.updateTitle(id: second.id, title: String(repeating: "Long title ", count: 8))
        try render(view, "settings-long")
        precondition(DrawerTabs(defaults: defaults).start == .scratchpad(second.id))
        hover.overlay = .settingsTabs
        try render(view, "settings-tabs")
        hover.dismissOverlay()
        precondition(hover.overlay == .settings)
        hover.dismissOverlay()
        precondition(hover.overlay == nil && tabs.selected == pad && !hover.isPinned)
        hover.showSettings()
        hover.searching = true
        precondition(!hover.picking)
        hover.collapseImmediately()
        precondition(hover.overlay == nil)
        hover.showSettings()
        precondition(hover.isExpanded && hover.showingSettings)
        hover.collapseImmediately()
        precondition(hover.overlay == nil)
        print("Rendered scratchpad, tab manager and settings. Settings navigation passed")

        hover.toggleManual()
        tabs.selected = .tool(.notes)
        loaded.selectedNoteID = first.id
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 836, height: 380)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        func editor() -> LinkTextView {
            host.layoutSubtreeIfNeeded()
            func find(_ root: NSView) -> [LinkTextView] {
                if let editor = root as? LinkTextView { return [editor] }
                return root.subviews.flatMap(find)
            }
            let views = find(host)
            precondition(views.count == 1)
            return views[0]
        }
        precondition(editor().string == "First draft")
        tabs.selected = pad
        let text = editor()
        text.insertText(" updated", replacementRange: NSRange(location: text.string.utf16.count, length: 0))
        hover.showSettings()
        host.layoutSubtreeIfNeeded()
        hover.dismissOverlay()
        precondition(editor() === text && editor().string == "First draft updated")
        tabs.selected = .tool(.notes)
        precondition(editor().string == "First draft updated")
        print("Notes refreshed after editing the same scratchpad")
    }

    @MainActor static func render<V: View>(_ view: V, _ name: String) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark)
            .frame(width: 836, height: 380).background(Color.black))
        host.frame = NSRect(x: 0, y: 0, width: 836, height: 380)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/QA-\(name).png"))
    }
}
