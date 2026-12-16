import AppKit
@preconcurrency import EventKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let captureKey = CaptureKey()
    private var dayObserver: NSObjectProtocol?
    private var panel: NotchPanel?
    private var statusItem: NSStatusItem?
    private let hoverController = HoverController()
    private let sharedEventStore: EKEventStore
    private let calendarStore: CalendarStore
    private let remindersStore: RemindersStore
    private let notesStore = NotesStore()
    private let memory = MemoryStore()
    private let shelfStore = ShelfStore()
    private let timerStore = TimerStore()
    private let musicStore = MusicStore()
    private let pronunciationStore = PronunciationStore()
    private let launchAtLogin = LaunchAtLoginManager()

    override init() {
        let store = EKEventStore()
        self.sharedEventStore = store
        self.calendarStore = CalendarStore(eventStore: store)
        self.remindersStore = RemindersStore(eventStore: store)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()
        setupPanel()
        setupStatusItem()
        setupHoverCallbacks()

        hoverController.start()
        captureKey.action = { [weak self] in self?.captureSelection() }
        hoverController.onCapture = captureKey.action
        if !captureKey.register() {
            statusItem?.menu?.item(at: 1)?.title = "Capture (shortcut unavailable)"
        }
        dayObserver = NotificationCenter.default.observeDayChange { [weak self] in
            self?.dayChanged()
        }
        if CommandLine.arguments.contains("--pin-drawer") {
            hoverController.isPinned = true
            hoverController.toggleManual()
        }
        // `--module <name>` opens on a given tab, e.g. for README screenshots.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--module"), i + 1 < args.count,
           let module = NotchModule(rawValue: args[i + 1]) {
            DispatchQueue.main.async { [weak self] in
                self?.hoverController.requestedModule = module
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let notesSaved = notesStore.flushPendingSave()
        let cardsSaved = memory.flushText()
        guard !notesSaved || !cardsSaved || shelfStore.importing || memory.exporting || memory.draft != nil
        else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Some changes have not been saved"
        alert.informativeText = [
            notesSaved ? nil : notesStore.problem,
            cardsSaved ? nil : memory.problem,
            shelfStore.importing ? "The shelf is still copying files." : nil,
            memory.exporting ? "Your Markdown export is still running." : nil,
            memory.draft != nil ? "Your open capture will be lost." : nil
        ].compactMap { $0 }.joined(separator: "\n")
        alert.addButton(withTitle: "Keep Open")
        alert.addButton(withTitle: "Quit Anyway")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
        captureKey.unregister()
        pronunciationStore.stop()
        notesStore.flushPendingSave()
        hoverController.stop()
    }

    /// Accessory apps never show a menu bar, but AppKit still routes Cmd+V, Cmd+C,
    /// Cmd+X, Cmd+A and Cmd+Z to text fields through the main menu's key equivalents.
    /// Without this Edit menu, those shortcuts do nothing in the Notes editor.
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit NotchDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pastePlain = editMenu.addItem(
            withTitle: "Paste and Match Style",
            action: #selector(NSTextView.pasteAsPlainText(_:)),
            keyEquivalent: "v"
        )
        pastePlain.keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        // Handled by the Notes body text view (LinkTextView), found through the responder chain.
        editMenu.addItem(withTitle: "Add Link…", action: #selector(LinkTextView.addLink(_:)), keyEquivalent: "k")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupPanel() {
        let initialFrame = hoverController.metrics.windowFrame
        let panel = NotchPanel(contentRect: initialFrame)

        let rootView = NotchContentView(
            hoverController: hoverController,
            calendarStore: calendarStore,
            remindersStore: remindersStore,
            notesStore: notesStore,
            shelfStore: shelfStore,
            timerStore: timerStore,
            musicStore: musicStore,
            pronunciationStore: pronunciationStore,
            launchAtLogin: launchAtLogin,
            memory: memory,
            tabs: DrawerTabs(),
            onQuit: { NSApp.terminate(nil) }
        )

        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = CGRect(origin: .zero, size: initialFrame.size)
        hostingView.autoresizingMask = [.width, .height]
        panel.contentView = hostingView

        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func setupHoverCallbacks() {
        hoverController.onMetricsChanged = { [weak self] newMetrics in
            guard let self, let panel = self.panel else { return }
            panel.setFrame(newMetrics.windowFrame, display: true)
        }

        hoverController.isEditingText = { [weak self] in
            guard let panel = self?.panel, panel.isKeyWindow else { return false }
            return panel.firstResponder is NSTextView
        }

        hoverController.onExpansionChanged = { [weak self] isExpanded in
            guard let self, let panel = self.panel else { return }
            panel.ignoresMouseEvents = !isExpanded
            self.musicStore.drawerVisible = isExpanded
            if isExpanded {
                panel.setFrame(self.hoverController.metrics.windowFrame, display: false)
                panel.orderFrontRegardless()
                self.timerStore.refreshDay()
                self.calendarStore.refreshAuthorizationStatus(force: false)
                self.remindersStore.refreshAuthorizationStatus(force: false)
                self.shelfStore.pruneMissingFiles()
                self.musicStore.refresh()
            } else {
                panel.makeFirstResponder(nil)
                self.notesStore.flushPendingSave()
            }
        }
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "calendar.day.timeline.left",
                accessibilityDescription: "NotchDock"
            )
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Toggle Notch Drawer", action: #selector(toggleDrawer), keyEquivalent: "")
        menu.addItem(withTitle: "Capture…  ⌥⌘K", action: #selector(captureSelection), keyEquivalent: "")
        menu.addItem(withTitle: "Saved Cards", action: #selector(showCards), keyEquivalent: "")
        menu.addItem(withTitle: "Search NotchDock…", action: #selector(showSearch), keyEquivalent: "")
        menu.addItem(withTitle: "Refresh Calendars", action: #selector(refreshCalendars), keyEquivalent: "r")
        menu.addItem(withTitle: "Open Apple Calendar", action: #selector(openCalendarApp), keyEquivalent: "")
        menu.addItem(withTitle: "Open Apple Reminders", action: #selector(openRemindersApp), keyEquivalent: "")
        menu.addItem(withTitle: "Open YouTube Music", action: #selector(openYouTubeMusic), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit NotchDock", action: #selector(quitApp), keyEquivalent: "q")

        for menuItem in menu.items {
            menuItem.target = self
        }

        item.menu = menu
        self.statusItem = item
    }

    @objc private func captureSelection() {
        let card = CaptureKey.selection()
        if !hoverController.isExpanded { hoverController.toggleManual() }
        hoverController.searching = false
        hoverController.incoming = card
        panel?.makeKey()
    }

    @objc private func showCards() {
        if !hoverController.isExpanded { hoverController.toggleManual() }
        hoverController.overlay = .cards
        panel?.makeKey()
    }

    private func dayChanged() {
        timerStore.refreshDay()
        pronunciationStore.refreshDayRollover()
        calendarStore.refreshAuthorizationStatus()
        remindersStore.refreshAuthorizationStatus()
    }

    @objc private func toggleDrawer() {
        hoverController.toggleManual()
    }

    @objc private func showSearch() {
        if !hoverController.isExpanded { hoverController.toggleManual() }
        panel?.makeKey()
        hoverController.searching = true
    }

    @objc private func refreshCalendars() {
        calendarStore.refreshAuthorizationStatus()
        remindersStore.refreshAuthorizationStatus()
    }

    @objc private func openCalendarApp() {
        calendarStore.openAppleCalendarApp()
    }

    @objc private func openRemindersApp() {
        remindersStore.openAppleRemindersApp()
    }

    @objc private func openYouTubeMusic() {
        musicStore.openYouTubeMusic()
    }

    @objc private func showSettings() {
        hoverController.showSettings()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

@main
enum NotchDockMain {
    static func main() {
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.run()
        }
    }
}
