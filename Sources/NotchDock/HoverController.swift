import AppKit
import Combine

@MainActor
final class HoverController: ObservableObject {
    @Published private(set) var isExpanded: Bool = false
    @Published var isPinned: Bool = false
    @Published private(set) var metrics: NotchLayoutMetrics
    @Published var requestedModule: NotchModule?

    var onMetricsChanged: ((NotchLayoutMetrics) -> Void)?
    var onExpansionChanged: ((Bool) -> Void)?
    var isEditingText: (() -> Bool)?

    private let openDelay: TimeInterval = 0.15
    private let closeDelay: TimeInterval = 0.28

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
        let initialScreen = NotchLayoutMetrics.screenContaining(point: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first!
        self.metrics = NotchLayoutMetrics.forScreen(initialScreen)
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
                guard let self, self.isExpanded, !self.isPinned else { return }
                let point = NSEvent.mouseLocation
                if !self.metrics.expandedActiveRect.contains(point) {
                    self.collapseImmediately()
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53, let self, self.isExpanded {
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
        openWorkItem?.cancel()
        closeWorkItem?.cancel()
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
        openWorkItem?.cancel()
        closeWorkItem?.cancel()
        if isExpanded {
            isPinned = false
            setExpanded(false)
        } else {
            refreshMetricsForCurrentPointer()
            setExpanded(true)
        }
    }

    func collapseImmediately() {
        openWorkItem?.cancel()
        closeWorkItem?.cancel()
        setExpanded(false)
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

    private func evaluatePointer() {
        let point = NSEvent.mouseLocation

        if !isExpanded {
            // Track whichever display the cursor is currently on when collapsed
            if let screen = NotchLayoutMetrics.screenContaining(point: point) {
                let candidate = NotchLayoutMetrics.forScreen(screen)
                if candidate != metrics {
                    metrics = candidate
                    onMetricsChanged?(candidate)
                }
            }

            if metrics.triggerRect.contains(point) {
                if isDraggingFiles() {
                    openWorkItem?.cancel()
                    openWorkItem = nil
                    requestedModule = .shelf
                    setExpanded(true)
                } else {
                    scheduleOpenIfNeeded()
                }
            } else {
                openWorkItem?.cancel()
                openWorkItem = nil
            }
        } else {
            openWorkItem?.cancel()
            openWorkItem = nil

            if isPinned || (isEditingText?() == true) {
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
            if self.metrics.triggerRect.contains(point) {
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
            guard !self.isPinned, self.isEditingText?() != true else { return }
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
        isExpanded = expanded
        onExpansionChanged?(expanded)
    }
}
