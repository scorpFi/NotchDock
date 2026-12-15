import SwiftUI

@main struct ScheduleEditorCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        var draft: ScheduleDraft?
        let source = Binding<ScheduleDraft?>(get: { draft }, set: { draft = $0 })
        for iteration in 0..<24 {
            draft = ScheduleDraft(id: "1", title: "Test", destination: "test", scheduled: true,
                                  repeatingReminder: iteration.isMultiple(of: 2))
            let binding = source.activeEditor!
            let view = ScheduleEditor(module: iteration.isMultiple(of: 2) ? .reminders : .calendar,
                                      draft: binding, destinations: [.init(id: "test", name: "Test")],
                                      cancel: { draft = nil }, save: { _ in nil })
            let host = NSHostingView(rootView: view.frame(width: 756, height: 304))
            host.frame = NSRect(x: 0, y: 0, width: 756, height: 304)
            host.layoutSubtreeIfNeeded()
            binding.title.wrappedValue = "Changed"
            precondition(draft?.title == "Changed")
            draft = nil
            host.layoutSubtreeIfNeeded()
            _ = binding.title.wrappedValue
            binding.title.wrappedValue = "Stale"
            precondition(draft == nil)
            draft = ScheduleDraft(title: "Next")
            binding.title.wrappedValue = "Stale"
            precondition(draft?.title == "Next")
        }
        print("24 editor dismissals and stale field updates passed")
    }
}
