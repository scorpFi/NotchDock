import SwiftUI

// Keep the two expensive views alive only between switches in this drawer opening.
// Editors with their own command shortcuts must leave the hierarchy when inactive.
struct ToolContent<Other: View>: View {
    let module: NotchModule?
    @ObservedObject var calendar: CalendarStore
    let notes: NotesStore
    @ViewBuilder var other: () -> Other
    @State private var visitedCalendar = false
    @State private var visitedNotes = false

    var body: some View {
        ZStack {
            if module == .calendar || (visitedCalendar && calendar.draft == nil) {
                CalendarModuleView(store: calendar).toolVisibility(module == .calendar)
            }
            // A scratchpad may edit the same note. Recreate the cached editor afterwards.
            if module == .notes || (visitedNotes && module != nil) {
                NotesModuleView(store: notes).toolVisibility(module == .notes)
            }
            if module != .calendar && module != .notes { other() }
        }
        .onChange(of: module, initial: true) { _, next in
            if next == .calendar { visitedCalendar = true }
            if next == .notes { visitedNotes = true }
        }
    }
}

private extension View {
    func toolVisibility(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible)
            .disabled(!visible).transaction { $0.animation = nil }
    }
}

struct ToolPicker: View {
    let pinned: [DrawerTab]
    var managing = false
    let open: (NotchModule) -> Void

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 9) {
            ForEach(Array(stride(from: 0, to: NotchModule.tools.count, by: 3)), id: \.self) { start in
                GridRow {
                    ForEach(NotchModule.tools.dropFirst(start).prefix(3)) { tool in
                        let action = pinned.contains(.tool(tool)) ? (managing ? "Remove " : "Open ") : "Add "
                        Button { open(tool) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tool.systemImage).font(.system(size: 14))
                                    .foregroundStyle(tool.tint).frame(width: 18)
                                Text(tool.title).font(.drawerLabel).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: pinned.contains(.tool(tool)) ? "checkmark" : "plus")
                                    .font(.drawerCaption).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(pinned.contains(.tool(tool)) ? tool.tint.opacity(0.14) : .white.opacity(0.055),
                                        in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }.buttonStyle(DrawerButtonStyle())
                        .help(action + tool.title)
                        .accessibilityLabel(action + tool.title)
                    }
                }
            }
        }
    }
}
