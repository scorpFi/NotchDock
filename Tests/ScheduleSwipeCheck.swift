// swiftc -swift-version 6 Sources/NotchDock/ScheduleList.swift Tests/ScheduleSwipeCheck.swift -o build/check-swipe && build/check-swipe
import SwiftUI

@main struct ScheduleSwipeCheck {
    struct Sample: Identifiable {
        let id: Int
        let editable: Bool
    }

    @MainActor static func table(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView { return table }
        for child in view.subviews {
            if let table = table(in: child) { return table }
        }
        return nil
    }

    @MainActor static func main() {
        _ = NSApplication.shared
        let samples = [Sample(id: 1, editable: true), Sample(id: 2, editable: false)]
        let list = ScheduleList(items: samples, canEdit: { $0.editable }, edit: { _ in
            preconditionFailure("Revealing the action should not edit a record")
        }) { item in
            Text("Item \(item.id)")
        }
        let host = NSHostingView(rootView: list.buttonStyle(.plain).frame(width: 230, height: 180))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 230, height: 180),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        guard let table = table(in: host), let delegate = table.delegate else {
            preconditionFailure("Missing native table")
        }
        precondition(table.numberOfRows == 2)
        let actions = delegate.tableView?(table, rowActionsForRow: 0, edge: .trailing)
        precondition(actions?.map { $0.title } == ["Edit"])
        let protected = delegate.tableView?(table, rowActionsForRow: 1, edge: .trailing)
        precondition(protected?.isEmpty != false)
        print("Native Edit action and protected row checks passed")
    }
}
