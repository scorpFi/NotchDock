import SwiftUI

// Shared by the drawer tabs. Large content such as the clock and featured word
// keeps its own typeface and size.
enum DrawerType {
    static let bodySize: CGFloat = 12
}

extension Font {
    static let drawerHeading = Font.system(size: 14, weight: .semibold)
    static let drawerLabel = Font.system(size: DrawerType.bodySize, weight: .semibold)
    static let drawerBody = Font.system(size: DrawerType.bodySize)
    static let drawerCaption = Font.system(size: 11)
    static let drawerSmallLabel = Font.system(size: 11, weight: .semibold)
    static let drawerEyebrow = Font.system(size: 10, weight: .bold)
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
        case .transport: .drawerHeading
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
        font(size.font)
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
