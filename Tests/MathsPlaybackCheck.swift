import SwiftUI

@main struct MathsPlaybackCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 282),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        for item in StudyConcept.maths {
            let player = MathsAnimationView(item: item, editing: false, close: {}, save: { _,_ in nil })
            let host = NSHostingView(rootView: player)
            window.contentView = host
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
            host.layoutSubtreeIfNeeded()
            precondition(host.bounds.width >= 700 && host.bounds.height >= 260)
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
        }
        window.orderOut(nil)
        print("Rendered all \(StudyConcept.maths.count) Maths players in SwiftUI")
    }
}
