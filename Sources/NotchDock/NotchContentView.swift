import Combine
import SwiftUI
import UniformTypeIdentifiers

struct NotchContentView: View {
    @ObservedObject var hoverController: HoverController
    @ObservedObject var calendarStore: CalendarStore
    @ObservedObject var remindersStore: RemindersStore
    @ObservedObject var notesStore: NotesStore
    @ObservedObject var shelfStore: ShelfStore
    @ObservedObject var timerStore: TimerStore
    @ObservedObject var musicStore: MusicStore
    @StateObject private var coding = ConceptStore(.coding)
    @StateObject private var maths = ConceptStore()
    @ObservedObject var pronunciationStore: PronunciationStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    @ObservedObject var memory: MemoryStore
    @ObservedObject var tabs: DrawerTabs
    let onQuit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showMusic") private var showMusic = false
    @AppStorage("showMeetings") private var showMeetings = false
    @AppStorage("compactProgress") private var compactProgress = true
    @State private var now = Date()
    @State private var capture = ""

    private var metrics: NotchLayoutMetrics { hoverController.metrics }
    private var isExpanded: Bool { hoverController.isExpanded }
    private var showCollapsedTimerPill: Bool { !isExpanded && !HoverController.quiet && (timerStore.isPillVisible || ambient != nil) }
    private var isDrawerVisible: Bool { isExpanded || showCollapsedTimerPill }

    private var ambient: String? {
        if showMeetings && calendarStore.todayEvents.contains(where: { !$0.isAllDay && (0...300).contains($0.startDate.timeIntervalSince(now)) }) { return "calendar" }
        return showMusic && musicStore.nowPlaying?.isPlaying == true ? "waveform" : nil
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear

            notchDrawer
                .frame(
                    width: currentDrawerWidth,
                    height: currentDrawerHeight,
                    alignment: .top
                )
                .background {
                    drawerShape.fill(Color.black)
                    if isExpanded {
                        drawerShape.fill(LinearGradient(
                            stops: [.init(color: .clear, location: 0.1),
                                    .init(color: Color(white: 0.065), location: 1)],
                            startPoint: .top, endPoint: .bottom
                        ))
                    }
                }
                .clipShape(drawerShape)
                .overlay(drawerShape.stroke(Color.white.opacity(isDrawerVisible ? 0.17 : 0), lineWidth: 0.8))
                .background {
                    drawerShape.fill(.black)
                        .shadow(color: .black.opacity(isExpanded ? 0.4 : 0.22),
                                radius: isExpanded ? 14 : 6, y: isExpanded ? 8 : 3)
                }
                .opacity(isDrawerVisible ? 1.0 : 0.0)
                .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.84), value: isExpanded)
                .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.85), value: showCollapsedTimerPill)
                .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                    let handled = shelfStore.handleDrop(providers: providers)
                    if handled {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                            show(.shelf)
                        }
                    }
                    return handled
                }
        }
        .frame(
            width: metrics.windowFrame.width,
            height: metrics.windowFrame.height,
            alignment: .top
        )
        .font(.drawerBody)
        .environmentObject(memory)
        .preferredColorScheme(.dark)
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        .onChange(of: hoverController.incoming) { _, value in
            guard let value else { return }
            if memory.draft == nil { memory.draft = value }
            else { memory.notice = "Finish your open capture first" }
            hoverController.overlay = .cards
            hoverController.incoming = nil
        }
        .onChange(of: notesStore.noteIDs, initial: true) { _, ids in
            if !notesStore.loadFailed { tabs.reconcile(noteIDs: ids) }
        }
        .onChange(of: timerStore.isRunning) { _, running in
            if !running && !timerStore.isPaused { finishFocus() }
        }
        .onChange(of: timerStore.isPaused) { _, paused in
            if !paused && !timerStore.isRunning { finishFocus() }
        }
        .onAppear {
            memory.connect(notesStore, maths, coding, pronunciationStore)
            if !timerStore.isRunning && !timerStore.isPaused { finishFocus() }
        }
        .onChange(of: hoverController.requestedModule) { _, requested in
            guard let requested else { return }
            show(requested)
            hoverController.requestedModule = nil
        }
    }

    private func finishFocus() {
        guard let id = memory.data.active else { return }
        memory.change { data in
            if timerStore.didFinish || timerStore.restoredCompletion, let index = data.sessions.firstIndex(where: { $0.id == id }) {
                data.sessions[index].completed += 1
            }
            data.active = nil
        }
        timerStore.restoredCompletion = false
    }

    private var drawerShape: NotchShape {
        NotchShape(
            topCornerRadius: isExpanded ? 18 : (showCollapsedTimerPill ? 10 : 8),
            bottomCornerRadius: isExpanded ? 24 : (showCollapsedTimerPill ? 14 : 10)
        )
    }

    private var currentDrawerWidth: CGFloat {
        if isExpanded {
            return metrics.expandedWidth
        }
        if showCollapsedTimerPill {
            return metrics.hasPhysicalNotch ? (metrics.notchWidth + 148) : 136
        }
        return metrics.hasPhysicalNotch ? metrics.notchWidth : 180
    }

    private var currentDrawerHeight: CGFloat {
        if isExpanded {
            return metrics.expandedHeight
        }
        if showCollapsedTimerPill {
            return metrics.hasPhysicalNotch ? metrics.notchHeight : 28
        }
        return metrics.hasPhysicalNotch ? metrics.notchHeight : 4
    }

    private var notchDrawer: some View {
        VStack(spacing: 0) {
            if isExpanded {
                headerBar
                    .transition(.opacity.combined(with: .move(edge: .top)))

                moduleBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .disabled(hoverController.picking)
                    .allowsHitTesting(!hoverController.picking)
                    .accessibilityHidden(hoverController.picking)
                    .overlay {
                        if hoverController.picking { TabEditor(tabs: tabs, notes: notesStore, open: openTab) }
                    }
                    .overlay(alignment: .bottom) { MemoryNotice() }
                    .transition(.opacity)
            } else if showCollapsedTimerPill {
                if !timerStore.isPillVisible, let ambient {
                    HStack {
                        Spacer()
                        Image(systemName: ambient).foregroundStyle(.mint).padding(.trailing, 30)
                    }.frame(maxHeight: .infinity)
                } else if compactProgress && timerStore.isRunning {
                    HStack {
                        ProgressView(value: timerStore.progress).tint(.orange).frame(width: 46)
                        Spacer()
                        Text(timerStore.formattedRemaining).font(.caption.monospacedDigit())
                    }.padding(.horizontal, 12).frame(maxHeight: .infinity)
                } else { collapsedTimerPill }
            }
        }
        .opacity(hoverController.showingSettings ? 0 : 1)
        .disabled(hoverController.showingSettings)
        .allowsHitTesting(!hoverController.showingSettings)
        .accessibilityHidden(hoverController.showingSettings)
        .overlay {
            if hoverController.showingSettings {
                DrawerSettings(hover: hoverController, tabs: tabs, notes: notesStore, login: launchAtLogin,
                               calendar: calendarStore, showMusic: $showMusic, showMeetings: $showMeetings,
                               compactProgress: $compactProgress, open: openTab) {
                    Button("Refresh All") {
                        calendarStore.refreshAuthorizationStatus()
                        remindersStore.refreshAuthorizationStatus()
                        shelfStore.pruneMissingFiles()
                        musicStore.refresh()
                    }
                    Divider()
                    Button("Open Apple Calendar") { calendarStore.openAppleCalendarApp() }
                    Button("Open Apple Reminders") { remindersStore.openAppleRemindersApp() }
                    Button("Open YouTube Music") { musicStore.openYouTubeMusic() }
                    Divider()
                    Button("Quit NotchDock", action: onQuit)
                }
            }
        }
        .padding(.horizontal, isExpanded ? 12 : 0)
    }

    // MARK: - Collapsed Live Timer Pill

    private var collapsedTimerPill: some View {
        let accent = timerStore.didFinish ? Color.green : timerStore.mode.accentColor
        return Group {
            if metrics.hasPhysicalNotch {
                HStack(spacing: 0) {
                    // Left wing next to physical camera notch
                    HStack(spacing: 5) {
                        miniProgressRing(accent: accent)
                        Text(timerStore.didFinish ? "DONE" : (timerStore.isPaused ? "PAUSE" : timerStore.mode.title.uppercased()))
                            .font(.system(size: 8.5, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(accent.opacity(0.95))
                    }
                    .frame(width: 74, alignment: .center)

                    // Center dead zone behind physical camera
                    Spacer()
                        .frame(width: metrics.notchWidth)

                    // Right wing: live countdown
                    Text(timerStore.didFinish ? "00:00" : timerStore.formattedRemaining)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(timerStore.didFinish ? Color.green : Color.white)
                        .contentTransition(.numericText())
                        .frame(width: 74, alignment: .center)
                }
                .frame(height: metrics.notchHeight)
            } else {
                HStack(spacing: 7) {
                    miniProgressRing(accent: accent)
                    Text(timerStore.didFinish ? "Done" : timerStore.formattedRemaining)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(timerStore.didFinish ? Color.green : Color.white)
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
            }
        }
    }

    private func miniProgressRing(accent: Color) -> some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 2)
            Circle()
                .trim(from: 0, to: timerStore.didFinish ? 1.0 : timerStore.progress)
                .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 12, height: 12)
    }

    // MARK: - Expanded Header Bar

    private var headerBar: some View {
        let topBarHeight = max(metrics.notchHeight, 36)
        let centerGap = metrics.hasPhysicalNotch ? (metrics.notchWidth + 16) : 24

        let wing = (metrics.expandedWidth - 56 - centerGap) / 2
        let trailing = tabs.trailing(in: wing)
        return HStack(spacing: 0) {
            TabBar(tabs: tabs, notes: notesStore.notes, width: wing, editing: hoverController.picking,
                   obscured: hoverController.overlay != nil, open: openTab) {
                let panel = NSApp.windows.first(where: { $0 is NotchPanel })
                panel?.makeFirstResponder(nil)
                panel?.makeKey()
                hoverController.picking.toggle()
            }

            // Dead-center spacer so nothing overlaps the physical camera notch
            Spacer()
                .frame(width: centerGap)

            // Right wing: utility controls
            HStack(spacing: 4) {
                if hoverController.overlay == .cards {
                    Button("Done") { hoverController.overlay = nil }
                        .buttonStyle(.plain).font(.drawerLabel).foregroundStyle(.mint)
                } else {
                    HStack(spacing: 2) {
                        ForEach(trailing) { tab in
                            DrawerTabButton(tabs: tabs, notes: notesStore.notes, tab: tab,
                                            obscured: hoverController.overlay != nil, open: openTab)
                        }
                    }
                }
                Menu {
                    ForEach(NotchModule.tools) { tool in
                        Button { show(tool) } label: {
                            Label(tool.title + "  ⌘" + tool.shortcut, systemImage: tool.systemImage)
                        }
                    }
                } label: {
                    Image(systemName: "square.grid.2x2").drawerIcon()
                        .foregroundStyle(hoverController.overlay == nil && tabs.selected != .tool(.today)
                                         && !tabs.pinned.contains(tabs.selected) ? tabs.selected.tint : .white)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("All tools").help("Open a tool without adding a tab")
                Button {
                    hoverController.searching.toggle()
                    if hoverController.searching { NSApp.windows.first(where: { $0 is NotchPanel })?.makeKey() }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(hoverController.searching ? .black : .white)
                        .drawerIcon()
                        .background(hoverController.searching ? Color.white : .white.opacity(0.08), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())
                .help("Search NotchDock (⇧⌘F)")

                Button {
                    hoverController.isPinned.toggle()
                } label: {
                    Image(systemName: hoverController.isPinned ? "pin.fill" : "pin")
                        .foregroundStyle(hoverController.isPinned ? .black : .white.opacity(0.72))
                        .drawerIcon()
                        .background(
                            hoverController.isPinned ? Color.white : Color.white.opacity(0.08),
                            in: Circle()
                        )
                }
                .buttonStyle(DrawerButtonStyle())
                .help(hoverController.isPinned ? "Unpin Drawer" : "Keep Drawer Open")

                Button(action: hoverController.showSettings) {
                    Image(systemName: "gearshape")
                        .foregroundStyle(.white)
                        .drawerIcon()
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())
                .accessibilityLabel("Settings")
                .help("Settings (⌘,)")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: topBarHeight)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5).padding(.horizontal, 18)
        }
    }

    private func show(_ module: NotchModule) {
        openTab(.tool(module))
    }

    private func openTab(_ tab: DrawerTab) {
        let panel = NSApp.windows.first(where: { $0 is NotchPanel })
        if tabs.selected != tab || hoverController.overlay != nil {
            panel?.makeFirstResponder(nil)
        }
        hoverController.overlay = nil
        tabs.selected = tab
        panel?.makeKey()
    }

    @ViewBuilder
    private var moduleBody: some View {
        if hoverController.searching {
            DockSearch(tabs: tabs, openTab: openTab, calendar: calendarStore, reminders: remindersStore,
                       notes: notesStore, shelf: shelfStore, timer: timerStore, open: show,
                       close: { hoverController.searching = false })
        } else if hoverController.overlay == .cards {
            LibraryView(speech: pronunciationStore, reminders: remindersStore, maths: maths, coding: coding, notes: notesStore, open: show)
        } else {
            ToolContent(module: tabs.selected.module, calendar: calendarStore, notes: notesStore) {
                switch tabs.selected {
                case .scratchpad(let id):
                    NotesModuleView(store: notesStore, scratchpadID: id).id(id)
                case .tool(let module):
                    selectedContent(module)
                }
            }
        }
    }

    @ViewBuilder
    private func selectedContent(_ module: NotchModule) -> some View {
        switch module {
        case .today:
            TodayView(calendar: calendarStore, reminders: remindersStore, timer: timerStore,
                      music: musicStore, notes: notesStore, capture: $capture, open: show)
        case .calendar, .notes: EmptyView()
        case .reminders:
            RemindersModuleView(store: remindersStore)
        case .shelf:
            ShelfModuleView(store: shelfStore)
        case .timer:
            TimerModuleView(store: timerStore)
        case .music:
            MusicModuleView(store: musicStore)
        case .coding:
            ConceptModuleView(store: coding)
        case .maths:
            ConceptModuleView(store: maths)
        case .pronunciation:
            PronunciationModuleView(store: pronunciationStore)
        }
    }
}
