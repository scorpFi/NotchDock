import SwiftUI

enum NotchModule: String, CaseIterable, Identifiable {
    case calendar
    case reminders
    case music

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .music: return "Music"
        }
    }

    var systemImage: String {
        switch self {
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .music: return "music.note"
        }
    }
}

struct UpcomingModulePlaceholderView: View {
    let module: NotchModule

    var body: some View {
        VStack(spacing: 12) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 52, height: 52)
                Image(systemName: module.systemImage)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
            }

            Text("\(module.title) Module")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)

            Text(descriptionText)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Text("Ready to wire up next")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.1), in: Capsule())

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    private var descriptionText: String {
        switch module {
        case .calendar:
            return "View your month grid and upcoming schedule."
        case .reminders:
            return "Apple Reminders integration will live here so you can check off tasks and add quick reminders right from the notch."
        case .music:
            return "Now Playing artwork, track controls, and scrubbing for Apple Music and Spotify will plug right into this slot."
        }
    }
}
