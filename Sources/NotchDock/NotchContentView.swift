import SwiftUI

struct NotchContentView: View {
    @ObservedObject var hoverController: HoverController
    @ObservedObject var calendarStore: CalendarStore
    @ObservedObject var remindersStore: RemindersStore
    @ObservedObject var musicStore: MusicStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    let onQuit: () -> Void

    @State private var selectedModule: NotchModule = .calendar

    private var metrics: NotchLayoutMetrics { hoverController.metrics }
    private var isExpanded: Bool { hoverController.isExpanded }

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear

            notchDrawer
                .frame(
                    width: isExpanded ? metrics.expandedWidth : collapsedWidth,
                    height: isExpanded ? metrics.expandedHeight : collapsedHeight,
                    alignment: .top
                )
                .background(
                    NotchShape(
                        topCornerRadius: isExpanded ? 18 : 8,
                        bottomCornerRadius: isExpanded ? 24 : 10
                    )
                    .fill(Color.black)
                    .shadow(
                        color: Color.black.opacity(isExpanded ? 0.45 : 0.0),
                        radius: isExpanded ? 18 : 0,
                        x: 0,
                        y: isExpanded ? 10 : 0
                    )
                )
                .overlay(
                    NotchShape(
                        topCornerRadius: isExpanded ? 18 : 8,
                        bottomCornerRadius: isExpanded ? 24 : 10
                    )
                    .stroke(Color.white.opacity(isExpanded ? 0.12 : 0.0), lineWidth: 0.75)
                )
                .clipShape(
                    NotchShape(
                        topCornerRadius: isExpanded ? 18 : 8,
                        bottomCornerRadius: isExpanded ? 24 : 10
                    )
                )
                .opacity(isExpanded ? 1.0 : 0.0)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: isExpanded)
        }
        .frame(
            width: metrics.windowFrame.width,
            height: metrics.windowFrame.height,
            alignment: .top
        )
    }

    private var collapsedWidth: CGFloat {
        metrics.hasPhysicalNotch ? metrics.notchWidth : 180
    }

    private var collapsedHeight: CGFloat {
        metrics.hasPhysicalNotch ? metrics.notchHeight : 4
    }

    private var notchDrawer: some View {
        VStack(spacing: 0) {
            if isExpanded {
                headerBar
                    .transition(.opacity.combined(with: .move(edge: .top)))

                moduleBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
    }

    private var headerBar: some View {
        let topBarHeight = max(metrics.notchHeight, 36)
        let centerGap = metrics.hasPhysicalNotch ? (metrics.notchWidth + 16) : 24

        return HStack(spacing: 0) {
            // Left wing: modular tabs
            HStack(spacing: 4) {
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
                    musicStore.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Refresh Calendar & Reminders")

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
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    private func moduleTabButton(_ module: NotchModule) -> some View {
        let isSelected = selectedModule == module
        let showLiveMusicDot = module == .music && (musicStore.nowPlaying?.isPlaying == true)
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedModule = module
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: module.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                if isSelected {
                    Text(module.title)
                        .font(.system(size: 11, weight: .semibold))
                }
                if showLiveMusicDot {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(isSelected ? Color.black : Color.white.opacity(0.68))
            .padding(.horizontal, isSelected ? 9 : 7)
            .padding(.vertical, 5)
            .background(
                isSelected ? Color.white : Color.white.opacity(0.08),
                in: Capsule()
            )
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
        case .music:
            MusicModuleView(store: musicStore)
        }
    }
}
