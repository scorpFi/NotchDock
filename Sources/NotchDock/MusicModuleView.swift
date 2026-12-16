import SwiftUI

struct MusicModuleView: View {
    @ObservedObject var store: MusicStore
    @State private var isDraggingScrubber: Bool = false
    @State private var dragProgress: Double = 0

    var body: some View {
        Group {
            if let track = store.nowPlaying {
                nowPlayingLayout(track)
            } else if store.connectionIssue == .automationDenied {
                issueCard(
                    title: "Allow Browser Automation",
                    subtitle: "Enable your browser (Aside, Chrome, etc.) under System Settings > Privacy & Security > Automation > NotchDock so YouTube Music playback can sync.",
                    buttonTitle: "Open Automation Settings",
                    action: { store.openAutomationSettings() }
                )
            } else if store.connectionIssue == .jsFromAppleEventsDisabled {
                issueCard(
                    title: "Enable Apple Events in Your Browser",
                    subtitle: "In your browser's menu bar (Aside or Chrome), enable View > Developer > Allow JavaScript from Apple Events, then click Refresh.",
                    buttonTitle: "Retry Connection",
                    action: { store.refresh() }
                )
            } else {
                emptyStateView
            }
        }
        .onChange(of: store.nowPlaying?.tabURL) { isDraggingScrubber = false }
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .padding(.top, 8)
    }

    private func nowPlayingLayout(_ track: NowPlayingSnapshot) -> some View {
        HStack(spacing: 22) {
            artworkView(isPlaying: track.isPlaying, source: track.source)

            VStack(alignment: .leading, spacing: 10) {
                // Status pill + Open YouTube Music button
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(track.isPlaying ? Color.red : Color.white.opacity(0.4))
                            .frame(width: 6, height: 6)
                        Text(track.isPlaying ? "PLAYING" : "PAUSED")
                            .font(.drawerEyebrow)
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.08), in: Capsule())

                    Spacer()

                    Button {
                        store.openCurrentSource()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.circle.fill")
                                .foregroundStyle(.red)
                            Text(track.source.badgeLabel)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .drawerPill()
                        .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Open \(track.source.badgeLabel)")
                }

                // Track metadata
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title)
                        .font(.drawerTitle)
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    if !track.artist.isEmpty {
                        Text(track.artist)
                            .font(.drawerBody)
                            .foregroundStyle(.white.opacity(0.7))
                            .lineLimit(1)
                    }

                    if !track.album.isEmpty && track.album != track.title {
                        Text(track.album)
                            .font(.drawerCaption)
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                // Progress bar
                if track.duration > 0 {
                    progressBar(track: track)
                }

                // Transport controls
                HStack(spacing: 26) {
                    Spacer()

                    Button {
                        store.previousTrack()
                    } label: {
                        Image(systemName: "backward.fill")
                            .foregroundStyle(.white.opacity(0.85))
                            .drawerIcon()
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Previous Track")

                    Button {
                        store.togglePlayPause()
                    } label: {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                            .foregroundStyle(.black)
                            .offset(x: track.isPlaying ? 0 : 1.5)
                            .drawerIcon(.transport)
                            .background(Color.white, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help(track.isPlaying ? "Pause" : "Play")

                    Button {
                        store.nextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                            .foregroundStyle(.white.opacity(0.85))
                            .drawerIcon()
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Next Track")

                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func artworkView(isPlaying: Bool, source: MusicSource) -> some View {
        ZStack {
            if let image = store.artworkImage {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 156, height: 156)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.72, green: 0.08, blue: 0.16),
                            Color(red: 0.14, green: 0.10, blue: 0.24)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    VStack(spacing: 10) {
                        Image(systemName: isPlaying ? "waveform" : "music.note")
                            .font(.system(size: 42, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .symbolEffect(.variableColor.iterative, isActive: isPlaying)

                        Text(source.placeholderLabel)
                            .font(.drawerEyebrow)
                            .tracking(1.4)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .frame(width: 156, height: 156)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.45), radius: 14, x: 0, y: 6)
    }

    private func progressBar(track: NowPlayingSnapshot) -> some View {
        let ratio = isDraggingScrubber
            ? dragProgress
            : min(max(0, store.currentTime / max(track.duration, 1)), 1)
        let displayedTime = isDraggingScrubber ? (dragProgress * track.duration) : store.currentTime

        return VStack(spacing: 5) {
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.16))
                        .frame(height: 5)

                    Capsule()
                        .fill(Color.white)
                        .frame(width: width * ratio, height: 5)
                }
                .frame(height: 14)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isDraggingScrubber = true
                            dragProgress = min(max(0, value.location.x / width), 1)
                        }
                        .onEnded { value in
                            let finalRatio = min(max(0, value.location.x / width), 1)
                            isDraggingScrubber = false
                            store.seek(to: finalRatio * track.duration)
                        }
                )
            }
            .frame(height: 14)

            HStack {
                Text(formatTime(displayedTime))
                    .font(.drawerCaption).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                Text(formatTime(track.duration))
                    .font(.drawerCaption).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()

            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.16))
                    .frame(width: 56, height: 56)
                Image(systemName: "music.note")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.red)
            }

            Text("Nothing Playing")
                .font(.drawerHeading)
                .foregroundStyle(.white)

            Text("Play a song or video in YouTube or YouTube Music (in Aside, Chrome, Brave, Edge or Arc) and controls will appear here automatically.")
                .font(.drawerBody)
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            Button {
                store.openYouTubeMusic()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.circle.fill")
                    Text("Open YouTube Music")
                }
                .foregroundStyle(.black)
                .drawerPill()
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func issueCard(
        title: String,
        subtitle: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "lock.shield")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.red)
            Text(title)
                .font(.drawerHeading)
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.drawerBody)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button(action: action) {
                Text(buttonTitle)
                    .foregroundStyle(.black)
                    .drawerPill()
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard (0...Double(Int32.max)).contains(seconds) else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
