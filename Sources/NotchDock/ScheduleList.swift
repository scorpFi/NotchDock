import SwiftUI

/// Native List rows give macOS control of swipe direction, momentum and cancellation.
struct ScheduleList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let canEdit: (Item) -> Bool
    let edit: (Item) -> Void
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        List(items) { item in
            row(item)
                .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 2))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if canEdit(item) {
                        Button { edit(item) } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .buttonStyle(.automatic)
                        .tint(.blue)
                    }
                }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.colorScheme, .dark)
    }
}
