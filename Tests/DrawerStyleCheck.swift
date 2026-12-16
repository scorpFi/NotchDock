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
        // Test the fixed spaces around the notch and inside the timer ring.
        let tab = NSHostingView(rootView: Text("Today").font(.drawerTab).padding(.horizontal, 6))
        precondition(tab.fittingSize.width <= 60 && tab.fittingSize.height <= 26)
        let timer = NSHostingView(rootView: Text("2:59:59").font(DrawerType.serif(35)).monospacedDigit())
        precondition(timer.fittingSize.width <= 150)
        let month = NSHostingView(rootView: Text("September 2027").font(.drawerHeading))
        let today = NSHostingView(rootView: Text("Today").drawerPill(.compact))
        precondition(month.fittingSize.width * 0.85 + today.fittingSize.width + 2 * 24 + 4 * 6 <= 244)
        print("Drawer controls, tab labels, timer and month heading fit")
    }
}
