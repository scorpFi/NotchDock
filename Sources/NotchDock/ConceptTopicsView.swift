import SwiftUI

enum TopicEdit: Equatable {
    case create(assignCurrent: Bool)
    case rename(UUID, String)
}

struct ConceptTopicMenu: View {
    @ObservedObject var store: ConceptStore
    let item: StudyConcept
    let accent: Color
    let create: () -> Void

    var body: some View {
        let selected = store.topic(for: item)
        Menu {
            Button("New topic…", action: create)
            Divider()
            ForEach(store.topics) { topic in
                Button { store.assignTopic(topic.id) } label: {
                    Label(topic.name, systemImage: topic.id == selected.id ? "checkmark" : "folder")
                }
            }
        } label: {
            Label(selected.name, systemImage: "folder").lineLimit(1)
        }
        .menuStyle(.borderlessButton).menuIndicator(.visible)
        .font(.drawerSmallLabel).tint(accent)
        .frame(maxWidth: 140, alignment: .trailing)
        .accessibilityLabel("Topic, " + selected.name)
        .help("Change topic · " + selected.name)
    }
}

struct ConceptSidebar: View {
    @ObservedObject var store: ConceptStore
    let accent: Color
    @Binding var edit: TopicEdit?
    @State private var browseTopics = false
    @State private var name = ""
    @State private var error: String?
    @FocusState private var naming: Bool

    private var adding: Bool { store.draft != nil && store.draft?.id != store.concepts.first?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                if adding {
                    Picker("Show", selection: $browseTopics) {
                        Text("Quick fill").tag(false)
                        Text("Topics").tag(true)
                    }.labelsHidden().pickerStyle(.segmented)
                } else {
                    Text("Topics").font(.drawerHeading)
                    Spacer()
                }
                Button { edit = .create(assignCurrent: store.draft != nil) } label: {
                    if adding {
                        Image(systemName: "plus").drawerIcon(.compact)
                            .foregroundStyle(accent).background(accent.opacity(0.13), in: Circle())
                    } else {
                        Label("New topic", systemImage: "plus").drawerPill(.compact)
                            .foregroundStyle(accent).background(accent.opacity(0.13), in: Capsule())
                    }
                }.help("New topic").accessibilityLabel("New topic")
            }.frame(height: 28)
            if edit != nil { topicField }
            if store.draft == nil && !store.message.isEmpty {
                Text(store.message).font(.drawerCaption).foregroundStyle(.orange)
            }
            if adding && !browseTopics {
                quickFill
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(store.topics) { topic in
                                group(topic).id(topic.id)
                            }
                        }
                    }
                    .onChange(of: store.topics.map(\.id)) { old, new in
                        if new.count > old.count, let first = store.topics.first {
                            proxy.scrollTo(first.id, anchor: .top)
                        }
                    }
                    .onChange(of: store.concepts.first?.topicID) {
                        if let item = store.concepts.first { proxy.scrollTo(item.id) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: store.draft?.id) { browseTopics = false; edit = nil }
        .onChange(of: edit, initial: true) { _, value in
            error = nil
            if case .rename(_, let previous) = value { name = previous } else { name = "" }
        }
    }

    private var topicField: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 1) {
                TextField("Topic name", text: $name)
                    .textFieldStyle(.plain).font(.drawerBody).focused($naming)
                    .onSubmit(commit).onChange(of: name) { error = nil }
                    .task(id: edit) {
                        // The previous field can still own the editor until this field is mounted.
                        await Task.yield()
                        guard !Task.isCancelled, edit != nil else { return }
                        NSApp.windows.first { $0 is NotchPanel }?.makeKey()
                        naming = true
                    }
                Button(action: commit) {
                    Image(systemName: "checkmark").drawerIcon(.compact).foregroundStyle(accent)
                }.accessibilityLabel("Save topic")
                Button { edit = nil } label: {
                    Image(systemName: "xmark").drawerIcon(.compact)
                }.accessibilityLabel("Cancel topic")
            }
            .padding(.leading, 8).padding(3)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            if let error { Text(error).font(.drawerCaption).foregroundStyle(.orange) }
        }
    }

    private func commit() {
        switch edit {
        case .create(let assign): error = store.saveTopic(name, assignCurrent: assign)
        case .rename(let id, _): error = store.saveTopic(name, renaming: id)
        case nil: return
        }
        if error == nil {
            if adding { browseTopics = true }
            edit = nil
        }
    }

    private func group(_ topic: ConceptTopic) -> some View {
        let items = store.members(of: topic)
        let selected = (store.draft ?? store.concepts.first)?.topicID == topic.id
        return LazyVStack(spacing: 2) {
            HStack(spacing: 2) {
                Button { store.toggleTopic(topic) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: topic.collapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 10, weight: .medium)).frame(width: 12)
                        Text(topic.name).font(.drawerLabel).lineLimit(2)
                        Spacer(minLength: 0)
                        Text(String(items.count)).font(.drawerCaption).foregroundStyle(.secondary)
                    }.padding(.leading, 6).padding(.trailing, 3).frame(minHeight: 29).contentShape(Rectangle())
                }
                .foregroundStyle(selected ? accent : .white)
                .accessibilityLabel((topic.collapsed ? "Expand " : "Collapse ") + topic.name)
                .accessibilityValue(items.count == 1 ? "1 concept" : "\(items.count) concepts")
                .help(topic.name)
                if store.draft == nil {
                    Button { store.draft = StudyConcept(topicID: topic.id) } label: {
                        Image(systemName: "plus").drawerIcon(.compact)
                    }.help("New concept in " + topic.name).accessibilityLabel("New concept in " + topic.name)
                } else {
                    Button { store.assignTopic(topic.id) } label: {
                        Image(systemName: selected ? "checkmark" : "arrow.turn.down.left").drawerIcon(.compact)
                    }.help("Save under " + topic.name).accessibilityLabel("Use " + topic.name)
                }
                if let id = topic.id {
                    Menu {
                        Button("Rename topic…") { edit = .rename(id, topic.name) }
                        Button("Remove topic and keep concepts") { store.removeTopic(id) }
                    } label: {
                        Image(systemName: "ellipsis").drawerIcon(.compact)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Manage " + topic.name)
                }
            }
            .padding(.trailing, 3)
            .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
            if !topic.collapsed {
                ForEach(items) { item in
                    conceptRow(item, starter: false).padding(.leading, 12).id(item.id)
                }
                if items.isEmpty && store.draft == nil {
                    Text("Use + to add a concept").font(.drawerCaption).foregroundStyle(.secondary).padding(4)
                }
            }
        }
    }

    @ViewBuilder private var quickFill: some View {
        let query = store.draft?.key ?? ""
        let starters = store.starters.filter {
            query.isEmpty || $0.key.contains(query) || ($0.language ?? "").lowercased().contains(query)
        }
        if starters.isEmpty {
            Text("Enter your own concept and press Return to save.").font(.drawerBody).foregroundStyle(.secondary)
        } else {
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(starters) { item in conceptRow(item, starter: true) }
                }
            }
        }
    }

    private func conceptRow(_ item: StudyConcept, starter: Bool) -> some View {
        let active = !starter && item.id == store.concepts.first?.id
        return Button {
            if starter { store.rename(item.name) } else { store.select(item) }
        } label: {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.drawerLabel).lineLimit(2)
                    if let language = item.language, !language.isEmpty,
                       starter || store.topic(for: item).name.localizedCaseInsensitiveCompare(language) != .orderedSame {
                        Text(language).font(.drawerCaption).foregroundStyle(accent).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if item.hasAnimation {
                    Image(systemName: "play.circle.fill").foregroundStyle(accent).accessibilityLabel("Saved animation")
                }
                if starter { Image(systemName: "arrow.up.left").font(.drawerCaption).foregroundStyle(accent) }
            }
            .padding(.horizontal, 8).padding(.vertical, starter ? 8 : 5)
            .background(active ? accent.opacity(0.16) : .white.opacity(starter ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .disabled(!starter && store.draft != nil)
    }
}
