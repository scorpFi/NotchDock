import AppKit
import Combine

@MainActor
final class HoverController: ObservableObject {
    @Published private(set) var isExpanded: Bool = false
    @Published var isPinned: Bool = false
    @Published private(set) var metrics: NotchLayoutMetrics
    @Published var incoming: MemoryCard?
    enum Overlay { case tabs, search, cards, settings, settingsTabs }
    @Published var overlay: Overlay?
    var showingSettings: Bool { overlay == .settings || overlay == .settingsTabs }

    func showSettings() {
        if !isExpanded { toggleManual() }
        let panel = NSApp.windows.first { $0 is NotchPanel }
        panel?.makeFirstResponder(nil)
        overlay = .settings
        panel?.makeKey()
    }

    func dismissOverlay() {
        overlay = overlay == .settingsTabs ? .settings : nil
    }

    var picking: Bool {
        get { overlay == .tabs }
        set { if newValue { overlay = .tabs } else if picking { overlay = nil } }
    }
    var searching: Bool {
        get { overlay == .search }
        set { if newValue { overlay = .search } else if searching { overlay = nil } }
    }
    @Published var requestedModule: NotchModule?

    var onCapture: (() -> Void)?
    var onMetricsChanged: ((NotchLayoutMetrics) -> Void)?
    var onExpansionChanged: ((Bool) -> Void)?
    var isEditingText: (() -> Bool)?

    private var openDelay: TimeInterval {
        switch UserDefaults.standard.string(forKey: "hoverSpeed") {
        case "Fast": return 0.12
        case "Relaxed": return 0.5
        default: return 0.28
        }
    }
    private let closeDelay: TimeInterval = 0.28

    private var waitingForTriggerExit = false
    private var waitingForDrawerEntry = false
    private var openWorkItem: DispatchWorkItem?
    private var closeWorkItem: DispatchWorkItem?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var pollTimer: Timer?
    private var screenObserver: Any?
    private var appNapActivity: NSObjectProtocol?

    init() {
        // Display reconfiguration can temporarily leave the screen list empty.
        self.metrics = NotchLayoutMetrics.screenContaining(point: NSEvent.mouseLocation)
            .map(NotchLayoutMetrics.forScreen)
            ?? NotchLayoutMetrics(screenFrame: .zero, hasPhysicalNotch: false, notchWidth: 200, notchHeight: 30)
    }

    func start() {
        stop()

        // Prevent macOS App Nap from throttling hover detection while allowing normal system sleep
        appNapActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Monitor top-notch hover trigger"
        )

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        ) { [weak self] _ in
            Task { @MainActor in
                self?.evaluatePointer()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] event in
            self?.evaluatePointer()
            return event
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isExpanded, !self.isPinned, NSApp.modalWindow == nil else { return }
                let point = NSEvent.mouseLocation
                if !self.metrics.expandedActiveRect.contains(point) {
                    self.collapseImmediately()
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, NSApp.modalWindow == nil else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let key = event.charactersIgnoringModifiers?.lowercased()
            if modifiers == [.option, .command], key == "k" {
                if !event.isARepeat { self.onCapture?() }
                return nil
            }
            guard self.isExpanded else { return event }
            if (modifiers == [.command, .shift] && key == "f") || (modifiers == .command && key == "k" && !(NSApp.keyWindow?.firstResponder is LinkTextView)) {
                self.searching.toggle()
                return nil
            }
            if modifiers == .command, let key, let module = NotchModule.allCases.first(where: { $0.shortcut == key }) {
                self.searching = false
                self.requestedModule = module
                return nil
            }
            if event.keyCode == 53 {
                if self.overlay != nil { self.dismissOverlay(); return nil }
                self.isPinned = false
                self.collapseImmediately()
                return nil
            }
            return event
        }

        // Lightweight fallback poll so hover stays responsive even across full-screen spaces
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluatePointer()
            }
        }
        if let pollTimer {
            RunLoop.main.add(pollTimer, forMode: .common)
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshMetricsForCurrentPointer()
            }
        }
    }

    func stop() {
        cancelPendingTransitions()
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localMouseMonitor { NSEvent.removeMonitor(localMouseMonitor) }
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        pollTimer?.invalidate()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let appNapActivity { ProcessInfo.processInfo.endActivity(appNapActivity) }

        globalMouseMonitor = nil
        localMouseMonitor = nil
        globalClickMonitor = nil
        localKeyMonitor = nil
        pollTimer = nil
        screenObserver = nil
        appNapActivity = nil
    }

    func toggleManual() {
        if isExpanded {
            isPinned = false
            collapseImmediately()
        } else {
            cancelPendingTransitions()
            waitingForTriggerExit = false
            refreshMetricsForCurrentPointer()
            // Give the pointer time to travel from the status menu.
            waitingForDrawerEntry = !metrics.expandedActiveRect.contains(NSEvent.mouseLocation)
            setExpanded(true)
        }
    }

    func collapseImmediately() {
        searching = false
        cancelPendingTransitions()
        waitingForDrawerEntry = false
        waitingForTriggerExit = metrics.triggerRect.contains(NSEvent.mouseLocation)
        setExpanded(false)
    }

    private func cancelPendingTransitions() {
        openWorkItem?.cancel()
        openWorkItem = nil
        closeWorkItem?.cancel()
        closeWorkItem = nil
    }

    private func refreshMetricsForCurrentPointer() {
        let point = NSEvent.mouseLocation
        guard let screen = NotchLayoutMetrics.screenContaining(point: point) else { return }
        let updated = NotchLayoutMetrics.forScreen(screen)
        if updated != metrics {
            metrics = updated
            onMetricsChanged?(updated)
        }
    }

    static var quiet: Bool {
        !UserDefaults.standard.bool(forKey: "allowFullscreen") &&
            NSApp.currentSystemPresentationOptions.intersection([.fullScreen, .hideMenuBar]).isEmpty == false
    }

    private func evaluatePointer() {
        let point = NSEvent.mouseLocation

        if !isExpanded {
            // Track whichever display the cursor is currently on when collapsed
            if !metrics.screenFrame.contains(point), let screen = NotchLayoutMetrics.screenContaining(point: point) {
                let candidate = NotchLayoutMetrics.forScreen(screen)
                if candidate != metrics {
                    metrics = candidate
                    onMetricsChanged?(candidate)
                }
            }

            if metrics.triggerRect.contains(point) && !Self.quiet {
                if isDraggingFiles() {
                    openWorkItem?.cancel()
                    openWorkItem = nil
                    requestedModule = .shelf
                    setExpanded(true)
                } else if !waitingForTriggerExit {
                    scheduleOpenIfNeeded()
                }
            } else {
                waitingForTriggerExit = false
                openWorkItem?.cancel()
                openWorkItem = nil
            }
        } else {
            openWorkItem?.cancel()
            openWorkItem = nil

            if waitingForDrawerEntry {
                guard metrics.expandedActiveRect.contains(point) else { return }
                waitingForDrawerEntry = false
            }

            if showingSettings || isPinned || (isEditingText?() == true) || NSApp.modalWindow != nil {
                closeWorkItem?.cancel()
                closeWorkItem = nil
                return
            }

            if metrics.expandedActiveRect.contains(point) || metrics.triggerRect.contains(point) {
                closeWorkItem?.cancel()
                closeWorkItem = nil
            } else {
                scheduleCloseIfNeeded()
            }
        }
    }

    private func scheduleOpenIfNeeded() {
        guard openWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.openWorkItem = nil
            let point = NSEvent.mouseLocation
            if self.metrics.triggerRect.contains(point) && !Self.quiet {
                self.setExpanded(true)
            }
        }
        openWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + openDelay, execute: work)
    }

    private func scheduleCloseIfNeeded() {
        guard closeWorkItem == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.closeWorkItem = nil
            guard !self.showingSettings, !self.isPinned, self.isEditingText?() != true, NSApp.modalWindow == nil else { return }
            let point = NSEvent.mouseLocation
            if !self.metrics.expandedActiveRect.contains(point) && !self.metrics.triggerRect.contains(point) {
                self.setExpanded(false)
            }
        }
        closeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay, execute: work)
    }

    private func isDraggingFiles() -> Bool {
        guard (NSEvent.pressedMouseButtons & 1) != 0 else { return false }
        let dragPB = NSPasteboard(name: .drag)
        return dragPB.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    private func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        if expanded { waitingForTriggerExit = false } else { overlay = nil }
        isExpanded = expanded
        onExpansionChanged?(expanded)
    }
}
