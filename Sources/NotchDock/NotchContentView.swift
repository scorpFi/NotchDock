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
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    let onQuit: () -> Void

    @State private var selectedModule: NotchModule = .calendar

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
                .background(
                    NotchShape(
                        topCornerRadius: isExpanded ? 18 : (showCollapsedTimerPill ? 10 : 8),
                        bottomCornerRadius: isExpanded ? 24 : (showCollapsedTimerPill ? 14 : 10)
                    )
                    .fill(Color.black)
                    .shadow(
                        color: Color.black.opacity(isExpanded ? 0.45 : (showCollapsedTimerPill ? 0.28 : 0.0)),
                        radius: isExpanded ? 18 : (showCollapsedTimerPill ? 8 : 0),
                        x: 0,
                        y: isExpanded ? 10 : (showCollapsedTimerPill ? 4 : 0)
                    )
                )
                .overlay(
                    NotchShape(
                        topCornerRadius: isExpanded ? 18 : (showCollapsedTimerPill ? 10 : 8),
                        bottomCornerRadius: isExpanded ? 24 : (showCollapsedTimerPill ? 14 : 10)
                    )
                    .stroke(
                        Color.white.opacity(isExpanded ? 0.12 : (showCollapsedTimerPill ? 0.14 : 0.0)),
                        lineWidth: 0.75
                    )
                )
                .clipShape(
                    NotchShape(
                        topCornerRadius: isExpanded ? 18 : (showCollapsedTimerPill ? 10 : 8),
                        bottomCornerRadius: isExpanded ? 24 : (showCollapsedTimerPill ? 14 : 10)
                    )
                )
                .opacity(isDrawerVisible ? 1.0 : 0.0)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: isExpanded)
                .animation(.spring(response: 0.28, dampingFraction: 0.85), value: showCollapsedTimerPill)
                .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                    let handled = shelfStore.handleDrop(providers: providers)
                    if handled {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedModule = .shelf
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
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedModule = requested
            }
            hoverController.requestedModule = nil
        }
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
            HStack(spacing: 3) {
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
                Button {
                    calendarStore.refreshAuthorizationStatus()
                    calendarStore.reloadEvents()
                    remindersStore.refreshAuthorizationStatus()
                    remindersStore.reloadReminders()
                    shelfStore.pruneMissingFiles()
                    musicStore.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Refresh All")

                Button {
                    hoverController.isPinned.toggle()
                } label: {
                    Image(systemName: hoverController.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(hoverController.isPinned ? .black : .white.opacity(0.72))
                        .frame(width: 24, height: 24)
                        .background(
                            hoverController.isPinned ? Color.white : Color.white.opacity(0.08),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .help(hoverController.isPinned ? "Unpin Drawer" : "Keep Drawer Open")

                Menu {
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
                        calendarStore.reloadEvents()
                        remindersStore.refreshAuthorizationStatus()
                        remindersStore.reloadReminders()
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
                        .frame(width: 24, height: 24)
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
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private func moduleTabButton(_ module: NotchModule) -> some View {
        let isSelected = selectedModule == module
        let showLiveMusicDot = module == .music && (musicStore.nowPlaying?.isPlaying == true)
        let showLiveTimerDot = module == .timer && timerStore.isRunning
        let showShelfDot = module == .shelf && !shelfStore.items.isEmpty && !isSelected

        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedModule = module
            }
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: module.systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                if isSelected {
                    Text(module.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                if showLiveMusicDot {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 4.5, height: 4.5)
                } else if showLiveTimerDot {
                    Circle()
                        .fill(timerStore.mode.accentColor)
                        .frame(width: 4.5, height: 4.5)
                } else if showShelfDot {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.68))
            .padding(.horizontal, isSelected ? 8 : 6.5)
            .padding(.vertical, 5)
            .background(
                isSelected ? Color.white : Color.white.opacity(0.08),
                in: Capsule()
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .help(module.title)
    }

    @ViewBuilder
    private var moduleBody: some View {
        switch selectedModule {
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
        }
    }
}
