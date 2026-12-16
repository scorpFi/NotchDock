import SwiftUI

struct RemindersModuleView: View {
    @ObservedObject var store: RemindersStore
    @State private var completingIDs: Set<String> = []

    var body: some View {
        if store.authState == .authorized, let draft = $store.draft.activeEditor {
            ScheduleEditor(module: .reminders, draft: draft, destinations: store.destinations,
                           cancel: { store.draft = nil }, save: store.saveReminder)
        } else {
            overview
        }
    }

    private var overview: some View {
        HStack(spacing: 16) {
            sidebarSection
                .frame(width: 186)

            Divider()
                .background(Color.white.opacity(0.12))
                .padding(.vertical, 4)

            remindersListSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .padding(.top, 6)
    }

    // MARK: - Sidebar

    private var sidebarSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            smartFilterRow(
                filter: .today,
                title: "Today",
                icon: "sun.max.fill",
                tint: .blue,
                count: store.todayCount
            )
            smartFilterRow(
                filter: .scheduled,
                title: "Scheduled",
                icon: "calendar",
                tint: .red,
                count: store.scheduledCount
            )
            smartFilterRow(
                filter: .all,
                title: "All",
                icon: "tray.fill",
                tint: .gray,
                count: store.allIncomplete.count
            )

            if !store.lists.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.1))
                    .padding(.vertical, 4)

                Text("MY LISTS")
                    .font(.drawerEyebrow)
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 8)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        ForEach(store.lists) { list in
                            listRow(list)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func smartFilterRow(
        filter: ReminderFilter,
        title: String,
        icon: String,
        tint: Color,
        count: Int
    ) -> some View {
        let isSelected = store.selectedFilter == filter
        return Button {
            store.selectedFilter = filter
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.drawerSmallLabel)
                    .foregroundStyle(isSelected ? .black : tint)
                    .frame(width: 20, height: 20)
                    .background(
                        isSelected ? Color.white : tint.opacity(0.18),
                        in: Circle()
                    )

                Text(title)
                    .font(.drawerLabel)
                    .foregroundStyle(isSelected ? .black : .white.opacity(0.9))
                    .lineLimit(1)

                Spacer()

                Text("\(count)")
                    .font(.drawerSmallLabel)
                    .foregroundStyle(isSelected ? .black.opacity(0.75) : .white.opacity(0.45))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isSelected ? Color.white : Color.white.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    private func listRow(_ list: ReminderListSummary) -> some View {
        let filter = ReminderFilter.list(list.id)
        let isSelected = store.selectedFilter == filter
        return Button {
            store.selectedFilter = filter
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(list.swiftUIColor)
                    .frame(width: 8, height: 8)
                    .frame(width: 20, height: 20)

                Text(list.title)
                    .font(.drawerLabel)
                    .foregroundStyle(isSelected ? .black : .white.opacity(0.85))
                    .lineLimit(1)

                Spacer()

                Text("\(list.incompleteCount)")
                    .font(.drawerSmallLabel)
                    .foregroundStyle(isSelected ? .black.opacity(0.7) : .white.opacity(0.4))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                isSelected ? Color.white : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Reminders List

    private var remindersListSection: some View {
        let visible = store.filteredReminders
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.selectedFilterTitle)
                        .font(.drawerHeading)
                        .foregroundStyle(.white)
                    Text("\(visible.count) remaining")
                        .font(.drawerCaption)
                        .foregroundStyle(.white.opacity(0.62))
                }

                Spacer()

                if store.authState == .authorized {
                    Button {
                        store.actionError = nil
                        store.draft = store.newReminder()
                    } label: {
                        Label("New reminder", systemImage: "plus")
                            .foregroundStyle(.black)
                            .drawerPill()
                            .background(NotchModule.reminders.tint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    store.openAppleRemindersApp()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .foregroundStyle(.white.opacity(0.7))
                        .drawerIcon()
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Open Apple Reminders")
            }

            switch store.authState {
            case .notDetermined:
                permissionCard(
                    title: "Connect Apple Reminders",
                    subtitle: "Grant access to view, add, edit and complete reminders right from the notch.",
                    buttonTitle: "Allow Reminders Access",
                    action: { store.requestAccess() }
                )

            case .denied:
                permissionCard(
                    title: "Reminders Access Disabled",
                    subtitle: "Enable NotchDock in System Settings > Privacy & Security > Reminders to sync your lists.",
                    buttonTitle: "Open Privacy Settings",
                    action: { store.openSystemRemindersSettings() }
                )

            case .authorized:
                if let error = store.actionError {
                    Button(error + "  ×") { store.actionError = nil }
                        .buttonStyle(.plain).font(.drawerCaption).foregroundStyle(.orange).lineLimit(2)
                }
                quickAddBar
                    .environment(\.colorScheme, .dark)

                if store.isLoading && visible.isEmpty {
                    ProgressView().controlSize(.small)
                } else if visible.isEmpty {
                    DrawerEmptyState(
                        symbol: "checkmark.circle", tint: NotchModule.reminders.tint,
                        title: "All caught up", detail: "Type above to add a reminder."
                    )
                } else {
                    ScheduleList(items: visible, canEdit: { $0.editable && !completingIDs.contains($0.id) },
                                 edit: { store.editReminder($0.id) }, row: reminderRow)
                }
            }
        }
    }

    private var quickAddBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.62))

            TextField(
                "",
                text: $store.quickTitle,
                prompt: Text(store.selectedFilter == .scheduled || store.selectedFilter == .today ? "Quick add for today..." : "Quick add reminder...").foregroundStyle(.white.opacity(0.62))
            )
            .textFieldStyle(.plain)
            .font(.drawerBody)
            .foregroundStyle(.white)
            .onSubmit {
                submitNewReminder()
            }

            if !store.quickTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    submitNewReminder()
                } label: {
                    Text("Add")
                        .foregroundStyle(.black)
                        .drawerPill(.compact)
                        .background(Color.white, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func submitNewReminder() {
        let text = store.quickTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let value = store.newReminder()
        if case .list(let id) = store.selectedFilter, value.destination != id {
            store.actionError = "This list is read-only. Choose another list."
            return
        }
        store.actionError = store.saveReminder(value)
    }

    private func reminderRow(_ item: ReminderItem) -> some View {
        let isCompleting = completingIDs.contains(item.id)
        return HStack(spacing: 6) {
            Button {
                guard completingIDs.insert(item.id).inserted else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    store.completeReminder(item)
                    completingIDs.remove(item.id)
                }
            } label: {
                ZStack {
                    Circle()
                        .stroke(item.swiftUIColor, lineWidth: 1.5)
                        .frame(width: 16, height: 16)
                    if isCompleting {
                        Circle()
                            .fill(item.swiftUIColor)
                            .frame(width: 10, height: 10)
                    }
                }
                .drawerIcon(.compact)
            }
            .buttonStyle(.plain)
            .disabled(!item.editable || isCompleting)
            .help(item.editable ? "Complete " + item.title : "Read-only reminder")

            Button { store.editReminder(item.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.drawerLabel)
                        .foregroundStyle(isCompleting ? .white.opacity(0.45) : .white)
                        .strikethrough(isCompleting)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        if item.repeats {
                            Image(systemName: "repeat").font(.drawerCaption).foregroundStyle(.white.opacity(0.7))
                                .help("Repeating reminder")
                        }
                        if let dueLabel = item.dueLabel {
                            TimelineView(.everyMinute) { context in
                                Text(dueLabel)
                                    .font(.drawerCaption)
                                    .foregroundStyle(item.isOverdue(at: context.date) ? Color.red : Color.white.opacity(0.6))
                            }
                            Text("•")
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.62))
                        }

                        Text(item.listTitle)
                            .font(.drawerCaption)
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!item.editable || isCompleting)
            .help(item.editable ? "Edit reminder" : "Read-only reminder")

            if item.priority > 0 {
                Text(item.priority < 5 ? "!!!" : item.priority == 5 ? "!!" : "!")
                    .foregroundStyle(.orange).font(.caption.bold())
            }
            if item.editable {
                Button { store.editReminder(item.id) } label: {
                    Image(systemName: "pencil").drawerIcon(.compact)
                }
                .buttonStyle(.plain).disabled(isCompleting).help("Edit reminder")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func permissionCard(
        title: String,
        subtitle: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.orange)
                Text(title)
                    .font(.drawerHeading)
                    .foregroundStyle(.white)
            }
            Text(subtitle)
                .font(.drawerBody)
                .foregroundStyle(.white.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)

            Button(action: action) {
                Text(buttonTitle)
                    .foregroundStyle(.black)
                    .drawerPill()
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 4)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
