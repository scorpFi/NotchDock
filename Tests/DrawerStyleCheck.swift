// swiftc -swift-version 6 Sources/NotchDock/{DrawerStyle,UpcomingModulesView}.swift Tests/DrawerStyleCheck.swift -o build/check-style && build/check-style
import SwiftUI

@main struct DrawerStyleCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let sizes: [(DrawerControl, CGFloat)] = [(.standard, 28), (.compact, 24), (.transport, 40)]
        for (size, height) in sizes {
            let icon = NSHostingView(rootView: Button(action: {}) {
                Image(systemName: "plus").drawerIcon(size)
            }.buttonStyle(.plain))
            precondition(icon.fittingSize == NSSize(width: height, height: height))
            for title in ["Add", "New reminder", "Save changes"] {
                let button = NSHostingView(rootView: Button(action: {}) {
                    Text(title).drawerPill(size)
                }.buttonStyle(DrawerButtonStyle()))
                precondition(button.fittingSize.height == height)
            }
        }
        print("Drawer icon and text button sizes passed")
    }
}
