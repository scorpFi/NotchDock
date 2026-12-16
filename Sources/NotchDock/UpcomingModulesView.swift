import SwiftUI

enum NotchModule: String, CaseIterable, Identifiable {
    case today
    case calendar
    case reminders
    case notes
    case shelf
    case timer
    case music
    case pronunciation
    case maths
    case coding

    static let tools = allCases.filter { $0 != .today }

    var shortcut: String { String(((Self.allCases.firstIndex(of: self) ?? 0) + 1) % 10) }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today"
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .notes: return "Notes"
        case .shelf: return "Shelf"
        case .timer: return "Timer"
        case .music: return "Music"
        case .coding: return "Coding"
        case .maths: return "Maths"
        case .pronunciation: return "Word"
        }
    }

    var systemImage: String {
        switch self {
        case .today: return "square.grid.2x2.fill"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .notes: return "note.text"
        case .shelf: return "tray.and.arrow.down"
        case .timer: return "timer"
        case .music: return "music.note"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .maths: return "function"
        case .pronunciation: return "waveform"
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
        case .today: return "Your day at a glance."
        case .calendar:
            return "View your month grid and upcoming schedule."
        case .reminders:
            return "Apple Reminders integration will live here so you can check off tasks and add quick reminders right from the notch."
        case .notes:
            return "Quick local scratchpad and mini-notes right from the notch."
        case .shelf:
            return "Park files temporarily on the notch while switching apps or tabs."
        case .timer:
            return "Lightweight Focus and Pomodoro timer that stays visible on the notch."
        case .music:
            return "Now Playing artwork, track controls, and scrubbing for YouTube and YouTube Music will plug right into this slot."
        case .coding: return "Learn programming concepts with code examples."
        case .maths: return "Save concepts, formulas and worked examples."
        case .pronunciation:
            return "Hear words and sentences in British English right from the notch."
        }
    }
}
