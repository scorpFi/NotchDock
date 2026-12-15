import SwiftUI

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
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
