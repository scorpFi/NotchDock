import SwiftUI

struct DrawerSettings<Actions: View>: View {
    @ObservedObject var hover: HoverController
    @ObservedObject var tabs: DrawerTabs
    @ObservedObject var notes: NotesStore
    @ObservedObject var login: LaunchAtLoginManager
    @ObservedObject var calendar: CalendarStore
    @Binding var showMusic: Bool
    @Binding var showMeetings: Bool
    @Binding var compactProgress: Bool
    let open: (DrawerTab) -> Void
    @ViewBuilder var actions: () -> Actions

    @AppStorage("hoverSpeed") private var hoverSpeed = "Standard"
    @AppStorage("allowFullscreen") private var allowFullscreen = false
    @State private var loginFailed = false
    private var editingTabs: Bool { hover.overlay == .settingsTabs }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if editingTabs {
                    Button(action: hover.dismissOverlay) {
                        Label("Settings", systemImage: "chevron.left").font(.drawerHeading)
                    }
                } else {
                    Text("Settings").font(.drawerTitle)
                }
                Spacer()
                if !editingTabs {
                    Button { hover.overlay = .settingsTabs } label: {
                        Label("Customise tabs", systemImage: "rectangle.3.group")
                            .drawerPill().background(.white.opacity(0.1), in: Capsule())
                    }
                }
                Button { hover.overlay = nil } label: {
                    Text("Done").drawerPill().foregroundStyle(.black).background(Color.mint, in: Capsule())
                }
            }
            .buttonStyle(DrawerButtonStyle())
            .frame(height: max(36, hover.metrics.notchHeight) + 8)
            .padding(.horizontal, 18)
            Divider().padding(.horizontal, 18)
            if editingTabs {
                TabEditor(tabs: tabs, notes: notes, managing: true, open: open)
            } else {
                general
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { login.refresh() }
    }

    private var general: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Drawer").font(.drawerHeading).padding(.bottom, 5)
                    row("First tab on launch") {
                        Picker("First tab on launch", selection: $tabs.start) {
                            ForEach(NotchModule.allCases) { Text($0.title).tag(DrawerTab.tool($0)) }
                            ForEach(tabs.pinned.filter { $0.module == nil }) { tab in
                                Text(tab.title(in: notes.notes)).tag(tab)
                            }
                        }.labelsHidden().lineLimit(1).frame(width: 164, alignment: .trailing)
                    }
                    Divider()
                    row("Hover delay") {
                        Picker("Hover delay", selection: $hoverSpeed) {
                            ForEach(["Fast", "Standard", "Relaxed"], id: \.self) { Text($0) }
                        }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    Divider()
                    switchRow("Start NotchDock at login", isOn: Binding(get: { login.isEnabled }, set: { enabled in
                        login.setEnabled(enabled)
                        loginFailed = login.isEnabled != enabled
                    }))
                    Divider()
                    switchRow("Show in full screen", isOn: $allowFullscreen)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 0) {
                    Text("When the drawer is closed").font(.drawerHeading).padding(.bottom, 5)
                    row("Timer progress") {
                        Picker("Timer progress", selection: $compactProgress) {
                            Text("Bar").tag(true)
                            Text("Ring").tag(false)
                        }.labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    Divider()
                    switchRow("Show when music is playing", isOn: $showMusic)
                    Divider()
                    switchRow("Show meetings 5 minutes ahead", isOn: $showMeetings)
                    if showMeetings && calendar.authState != .authorized {
                        Button {
                            if calendar.authState == .notDetermined { calendar.requestAccess() }
                            else { calendar.openSystemCalendarSettings() }
                        } label: {
                            Label("Allow Calendar access for meetings", systemImage: "calendar")
                                .font(.drawerLabel).foregroundStyle(.mint)
                        }.buttonStyle(.plain).frame(height: 38)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
            .toggleStyle(.switch)
            .tint(.mint)
            Spacer(minLength: 4)
            Divider()
            HStack {
                if loginFailed {
                    Text("Check Login Items in System Settings to change this option.").foregroundStyle(.orange)
                } else {
                    Text("Changes save automatically.").foregroundStyle(.secondary)
                }
                Spacer()
                Menu("More", content: actions).menuStyle(.borderlessButton).fixedSize()
            }
            .font(.drawerCaption)
            .frame(height: 38)
        }
        .padding(.top, 18).padding(.horizontal, 20).padding(.bottom, 6)
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.drawerBody)
            Spacer(minLength: 0)
            control()
        }.frame(height: 48)
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        row(title) { Toggle(title, isOn: isOn).labelsHidden() }
    }
}
