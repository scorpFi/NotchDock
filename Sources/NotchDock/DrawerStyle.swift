import SwiftUI

// Keep the AppKit note editor and SwiftUI text on the same type scale.
enum DrawerType {
    static var body: NSFont { NSFont(name: "AvenirNext-Regular", size: 13) ?? .systemFont(ofSize: 13) }

    static func serif(_ size: CGFloat) -> Font {
        if let face = NSFont(name: "Baskerville", size: size) { return Font(face) }
        return .system(size: size, design: .serif)
    }
}

extension Font {
    static let drawerTab = DrawerType.serif(15.5)
    static let drawerHeading = DrawerType.serif(17)
    static let drawerTitle = DrawerType.serif(20)
    static let drawerLabel = Font.custom("AvenirNext-Medium", fixedSize: 12.5)
    static let drawerBody = Font(DrawerType.body)
    static let drawerCaption = Font.custom("AvenirNext-Regular", fixedSize: 11.5)
    static let drawerSmallLabel = Font.custom("AvenirNext-Medium", fixedSize: 11.5)
    static let drawerEyebrow = Font.custom("AvenirNext-DemiBold", fixedSize: 10)
}

enum DrawerControl {
    case standard, compact, transport

    var height: CGFloat {
        switch self {
        case .standard: 28
        case .compact: 24
        case .transport: 40
        }
    }

    var font: Font {
        switch self {
        case .standard: .drawerLabel
        case .compact: .drawerSmallLabel
        case .transport: .custom("AvenirNext-DemiBold", fixedSize: 14)
        }
    }
}

extension View {
    func drawerPill(_ size: DrawerControl = .standard) -> some View {
        font(size.font)
            .lineLimit(1)
            .padding(.horizontal, size == .compact ? 9 : 12)
            .frame(height: size.height)
            .contentShape(Capsule())
    }

    func drawerIcon(_ size: DrawerControl = .standard) -> some View {
        font(.system(size: size == .transport ? 14 : 12, weight: .medium))
            .frame(width: size.height, height: size.height)
            .contentShape(Rectangle())
    }
}

extension NotchModule {
    var tint: Color {
        switch self {
        case .today: Color(red: 0.62, green: 0.88, blue: 0.99)
        case .calendar: Color(red: 1, green: 0.43, blue: 0.42)
        case .reminders: Color(red: 0.36, green: 0.71, blue: 1)
        case .notes: Color(red: 1, green: 0.83, blue: 0.35)
        case .shelf: Color(red: 0.64, green: 0.57, blue: 1)
        case .timer: Color(red: 1, green: 0.65, blue: 0.26)
        case .music: Color(red: 1, green: 0.37, blue: 0.54)
        case .coding: Color(red: 0.52, green: 0.91, blue: 0.64)
        case .maths: Color(red: 0.68, green: 0.83, blue: 1)
        case .pronunciation: Color(red: 0.31, green: 0.86, blue: 0.8)
        }
    }
}

struct DrawerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Highlight(configuration: configuration)
    }

    private struct Highlight: View {
        let configuration: ButtonStyle.Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .background(Color.white.opacity(hovering && enabled ? 0.12 : 0), in: Capsule())
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.7 : (enabled ? 1 : 0.5))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct DrawerEmptyState: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(tint.opacity(0.12), in: Circle())
                .padding(.bottom, 4)
            Text(title).font(.drawerHeading).foregroundStyle(.white)
            Text(detail).font(.drawerBody).foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
