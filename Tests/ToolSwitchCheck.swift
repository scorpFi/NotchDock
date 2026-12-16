import SwiftUI
@testable import NotchDock

// Compare the same SwiftUI view swaps without menu tracking or mouse delays.
private struct SwitchFixture: View {
    @ObservedObject var hover: HoverController
    let calendar: CalendarStore
    let notes: NotesStore
    var body: some View {
        ToolContent(module: hover.requestedModule ?? .notes, calendar: calendar, notes: notes) {
            EmptyView()
        }.frame(width: 756, height: 304).environment(\.colorScheme, .dark)
    }
}

@main struct ToolSwitchCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let hover = HoverController()
        let calendar = CalendarStore(automaticRefresh: false)
        let notes = NotesStore(storageURL: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json"))
        let host = NSHostingView(rootView: SwitchFixture(hover: hover, calendar: calendar, notes: notes))
        host.frame = NSRect(x: 0, y: 0, width: 756, height: 304)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        var timings = [NotchModule: [Double]]()
        for _ in 0..<26 {
            for module in [NotchModule.calendar, .notes] {
                autoreleasepool {
                    let start = CACurrentMediaTime()
                    hover.requestedModule = module
                    host.layoutSubtreeIfNeeded()
                    let elapsed = (CACurrentMediaTime() - start) * 1000
                    timings[module, default: []].append(elapsed)
                }
            }
        }
        for (module, times) in timings {
            let sorted = times.dropFirst().sorted()
            print(module.title, String(format: "first %.2f ms, median %.2f ms, p95 %.2f ms", times[0], sorted[12], sorted[23]))
        }
    }
}
