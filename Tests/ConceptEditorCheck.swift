import SwiftUI

// Keep the editor mounted while its draft disappears, as it does in the drawer.
@main struct ConceptEditorCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "ConceptEditorCheck.\(UUID())")!
        for item in StudyConcept.coding {
            let player = NSHostingView(rootView: CodePlaybackView(item: item, close: {}))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 282),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = player
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
            player.layoutSubtreeIfNeeded()
            let bitmap = player.bitmapImageRepForCachingDisplay(in: player.bounds)!
            player.cacheDisplay(in: player.bounds, to: bitmap)
            window.orderOut(nil)
        }
        print("Rendered all coding walkthroughs")
        for subject in [ConceptStore.Subject.maths, .coding] {
            let store = ConceptStore(subject, defaults: defaults)
            let host = NSHostingView(rootView: ConceptModuleView(store: store))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 756, height: 304),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
            func render() {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
                host.layoutSubtreeIfNeeded()
            }
            render()
            store.rename(subject == .maths ? "Second derivative" : "Function")
            render()
            store.save()
            render()
            precondition(store.draft == nil && store.concepts.count == 1)
            store.draft = store.concepts.first
            render()
            store.draft?.meaning = "Edited"
            render()
            store.save()
            render()
            store.draft = StudyConcept(name: "Unsaved")
            render()
            store.draft = nil
            render()
            precondition(ConceptStore(subject, defaults: defaults).concepts.first?.meaning == "Edited")
            window.orderOut(nil)
            print(subject.rawValue, "editor save, edit and cancel passed")
        }
    }
}
