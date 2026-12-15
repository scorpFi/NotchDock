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
    @ObservedObject var pronunciationStore: PronunciationStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    let onQuit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("startTab") private var startTab = NotchModule.today.rawValue
    @AppStorage("hoverSpeed") private var hoverSpeed = "Standard"
    @State private var selectedModule = NotchModule(rawValue: UserDefaults.standard.string(forKey: "startTab") ?? "") ?? .today
    @State private var capture = ""

    private var metrics: NotchLayoutMetrics { hoverController.metrics }
    private var isExpanded: Bool { hoverController.isExpanded }
    private var showCollapsedTimerPill: Bool { !isExpanded && timerStore.isPillVisible }
    private var isDrawerVisible: Bool { isExpanded || showCollapsedTimerPill }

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
        .onChange(of: hoverController.requestedModule) { _, requested in
            guard let requested else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                show(requested)
            }
            hoverController.requestedModule = nil
        }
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
            return metrics.hasPhysicalNotch ? (metrics.notchWidth + 148) : 118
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
                    .transition(.opacity)
            } else if showCollapsedTimerPill {
                collapsedTimerPill
                    .transition(.opacity)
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

        return HStack(spacing: 0) {
            // Left wing: modular tabs
            HStack(spacing: metrics.notchWidth > 245 ? 0 : 3) {
                ForEach(NotchModule.allCases) { module in
                    moduleTabButton(module)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Dead-center spacer so nothing overlaps the physical camera notch
            Spacer()
                .frame(width: centerGap)

            // Right wing: utility controls
            HStack(spacing: 6) {
                Text(hoverController.searching ? "Search" : selectedModule.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selectedModule.tint)
                    .lineLimit(1)
                    .padding(.trailing, 6)
                    .accessibilityHidden(true)
                Divider().frame(height: 14).background(.white.opacity(0.14)).padding(.trailing, 5)

                Button {
                    hoverController.searching.toggle()
                    if hoverController.searching { NSApp.windows.first(where: { $0 is NotchPanel })?.makeKey() }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(hoverController.searching ? .black : .white)
                        .frame(width: 27, height: 27)
                        .background(hoverController.searching ? Color.white : .white.opacity(0.08), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())
                .help("Search NotchDock (⇧⌘F)")

                Button {
                    calendarStore.refreshAuthorizationStatus()
                    remindersStore.refreshAuthorizationStatus()
                    shelfStore.pruneMissingFiles()
                    musicStore.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 27, height: 27)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())
                .help("Refresh All")

                Button {
                    hoverController.isPinned.toggle()
                } label: {
                    Image(systemName: hoverController.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hoverController.isPinned ? .black : .white.opacity(0.72))
                        .frame(width: 27, height: 27)
                        .background(
                            hoverController.isPinned ? Color.white : Color.white.opacity(0.08),
                            in: Circle()
                        )
                }
                .buttonStyle(DrawerButtonStyle())
                .help(hoverController.isPinned ? "Unpin Drawer" : "Keep Drawer Open")

                Menu {
                    Picker("Start on launch", selection: $startTab) {
                        ForEach(NotchModule.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Picker("Hover speed", selection: $hoverSpeed) {
                        ForEach(["Fast", "Standard", "Relaxed"], id: \.self) { Text($0) }
                    }
                    Divider()
                    Button("Open Apple Calendar") {
                        calendarStore.openAppleCalendarApp()
                    }
                    Button("Open Apple Reminders") {
                        remindersStore.openAppleRemindersApp()
                    }
                    Button("Open YouTube Music") {
                        musicStore.openYouTubeMusic()
                    }
                    Button("Refresh All") {
                        calendarStore.refreshAuthorizationStatus()
                        remindersStore.refreshAuthorizationStatus()
                        shelfStore.pruneMissingFiles()
                        musicStore.refresh()
                    }
                    Divider()
                    Button {
                        launchAtLogin.toggle()
                    } label: {
                        Label(
                            launchAtLogin.isEnabled ? "Launch at Login (On)" : "Launch at Login",
                            systemImage: launchAtLogin.isEnabled ? "checkmark" : ""
                        )
                    }
                    Divider()
                    Button("Quit NotchDock") {
                        onQuit()
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 27, height: 27)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("NotchDock Options")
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

    private func activityColor(for module: NotchModule) -> Color? {
        switch module {
        case .music where musicStore.nowPlaying?.isPlaying == true: .red
        case .timer where timerStore.isRunning: timerStore.mode.accentColor
        case .shelf where !shelfStore.items.isEmpty && selectedModule != module: .blue
        case .pronunciation where pronunciationStore.isBusy: .teal
        default: nil
        }
    }

    private func moduleTabButton(_ module: NotchModule) -> some View {
        let selected = selectedModule == module && !hoverController.searching
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                show(module)
            }
        } label: {
            Image(systemName: module.systemImage)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 27, height: 27)
                .overlay(alignment: .topTrailing) {
                    if let color = activityColor(for: module) {
                        Circle().fill(color).frame(width: 6, height: 6)
                            .overlay(Circle().stroke(.black, lineWidth: 1))
                            .padding(1)
                    }
                }
                .foregroundStyle(selected ? module.tint : Color.white.opacity(0.76))
                .background(selected ? module.tint.opacity(0.17) : Color.clear, in: Capsule())
        }
        .buttonStyle(DrawerButtonStyle())
        .accessibilityLabel(module.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(module.title + " (⌘" + String((NotchModule.allCases.firstIndex(of: module) ?? 0) + 1) + ")")
    }

    private func show(_ module: NotchModule) {
        hoverController.searching = false
        selectedModule = module
    }

    @ViewBuilder
    private var moduleBody: some View {
        if hoverController.searching {
            DockSearch(calendar: calendarStore, reminders: remindersStore, notes: notesStore,
                       shelf: shelfStore, timer: timerStore, open: show, close: { hoverController.searching = false })
        } else {
            selectedContent
        }
    }

    @ViewBuilder
    private var selectedContent: some View {
        switch selectedModule {
        case .today:
            TodayView(calendar: calendarStore, reminders: remindersStore, timer: timerStore,
                      music: musicStore, notes: notesStore, capture: $capture, open: show)
        case .calendar:
            CalendarModuleView(store: calendarStore)
        case .reminders:
            RemindersModuleView(store: remindersStore)
        case .notes:
            NotesModuleView(store: notesStore)
        case .shelf:
            ShelfModuleView(store: shelfStore)
        case .timer:
            TimerModuleView(store: timerStore)
        case .music:
            MusicModuleView(store: musicStore)
        case .pronunciation:
            PronunciationModuleView(store: pronunciationStore)
        }
    }
}
