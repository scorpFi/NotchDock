import SwiftUI

struct TabBar: View {
    @ObservedObject var tabs: DrawerTabs
    let notes: [QuickNote]
    let width: CGFloat
    let editing: Bool
    let obscured: Bool
    let open: (DrawerTab) -> Void
    let edit: () -> Void

    var body: some View {
        let trailing = tabs.trailing(in: width)
        let visible = tabs.visible(in: width - 90, excluding: trailing)
        HStack(spacing: 0) {
            DrawerTabButton(tabs: tabs, notes: notes, tab: .tool(.today), obscured: obscured, open: open).frame(width: 60)
            ForEach(visible) { tab in
                DrawerTabButton(tabs: tabs, notes: notes, tab: tab, obscured: obscured, open: open)
                    .frame(width: tab.width(in: width - 90))
            }
            if visible.count + trailing.count < tabs.pinned.count {
                Menu {
                    ForEach(tabs.pinned) { tab in
                        Button { open(tab) } label: {
                            Label(tab.title(in: notes), systemImage: tab.module?.systemImage ?? "square.and.pencil")
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down").drawerIcon()
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 28).help("All tabs").accessibilityLabel("All tabs")
            }
            Button(action: edit) {
                Image(systemName: editing ? "xmark" : "plus")
                    .drawerIcon().foregroundStyle(editing ? .black : .white)
                    .background(editing ? Color.mint : .white.opacity(0.1), in: Circle())
            }
            .frame(width: 30)
            .help(editing ? "Close tab editor" : "Add or remove tabs")
            .accessibilityLabel(editing ? "Close tab editor" : "Add tab")
        }
        .buttonStyle(DrawerButtonStyle())
        .frame(width: width, alignment: .leading)
    }
}

struct DrawerTabButton: View {
    @ObservedObject var tabs: DrawerTabs
    let notes: [QuickNote]
    let tab: DrawerTab
    let obscured: Bool
    let open: (DrawerTab) -> Void

    var body: some View {
        let active = !obscured && tabs.selected == tab
        let title = tab.title(in: notes)
        return Button { open(tab) } label: {
            Group {
                if let module = tab.module, module != .today {
                    Image(systemName: module.systemImage).drawerIcon()
                } else {
                    Text(title).font(.drawerTab).lineLimit(1).padding(.horizontal, 6)
                        .frame(maxWidth: .infinity).frame(height: 26)
                }
            }
            .foregroundStyle(active ? tab.tint : .white.opacity(0.8))
            .background(active ? tab.tint.opacity(0.16) : .clear, in: Capsule())
        }
        .buttonStyle(DrawerButtonStyle())
        .contextMenu {
            if tab != .tool(.today) {
                Button("Remove Tab") { tabs.remove(tab) }
            }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(title + (tab.module.map { " (⌘" + $0.shortcut + ")" } ?? ""))
    }
}

struct TabEditor: View {
    @ObservedObject var tabs: DrawerTabs
    @ObservedObject var notes: NotesStore
    var managing = false
    let open: (DrawerTab) -> Void
    @State private var name = ""
    @State private var failed = false
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your tabs").font(.drawerHeading)
                if managing && tabs.pinned.isEmpty {
                    Text("Only Today is visible.").foregroundStyle(.secondary)
                }
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(tabs.pinned) { tab in
                            let title = tab.title(in: notes.notes)
                            HStack(spacing: 6) {
                                Button { open(tab) } label: {
                                    HStack {
                                        Image(systemName: tab.module?.systemImage ?? "square.and.pencil")
                                            .foregroundStyle(tab.tint).frame(width: 18)
                                        Text(title).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }
                                Button { tabs.remove(tab) } label: {
                                    Image(systemName: "minus.circle").drawerIcon(.compact).foregroundStyle(.secondary)
                                }.help("Remove tab").accessibilityLabel("Remove " + title + " tab")
                            }
                            .padding(.leading, 8).padding(.trailing, 4).frame(height: 32)
                            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                Text("Removing a tab keeps its notes.").font(.drawerCaption).foregroundStyle(.secondary)
            }.frame(width: 202)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("New scratchpad").font(.drawerHeading)
                    Spacer()
                    Menu("From Notes") {
                        ForEach(notes.sortedNotes) { note in
                            Button(String(note.displayTitle.prefix(48))) { add(.scratchpad(note.id)) }
                        }
                    }.fixedSize().menuStyle(.borderlessButton)
                }
                HStack(spacing: 10) {
                    TextField("Scratchpad name", text: $name)
                        .textFieldStyle(.plain).focused($focused).onSubmit(create)
                        .onChange(of: name) { failed = false }
                        .padding(.horizontal, 12).frame(height: 34)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                    Button(action: create) {
                        Text("Add tab").drawerPill().foregroundStyle(.black)
                            .background(Color.mint, in: Capsule())
                    }.disabled(trimmed.isEmpty)
                }
                if failed { Text("Couldn’t save this scratchpad. Try again.").foregroundStyle(.orange) }
                Text(managing ? "Choose your tools" : "Add a tool").font(.drawerHeading).padding(.top, 5)
                ToolPicker(pinned: tabs.pinned, managing: managing) { tool in
                    if managing && tabs.pinned.contains(.tool(tool)) {
                        tabs.remove(.tool(tool))
                    } else {
                        add(.tool(tool))
                    }
                }
            }
        }
        .font(.drawerBody).buttonStyle(.plain)
        .foregroundStyle(.white).padding(18).background(Color(white: 0.035))
        .onAppear { focused = !managing }
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        guard let note = notes.createScratchpad(named: trimmed) else { failed = true; return }
        add(.scratchpad(note.id))
    }

    private func add(_ tab: DrawerTab) {
        tabs.add(tab)
        if !managing { open(tab) }
        else if tab.module == nil { name = "" }
    }
}
