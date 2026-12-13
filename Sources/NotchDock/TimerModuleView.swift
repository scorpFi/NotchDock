import SwiftUI

struct TimerModuleView: View {
    @ObservedObject var store: TimerStore

    var body: some View {
        HStack(spacing: 24) {
            ringSection
                .frame(width: 200)

            Divider()
                .background(Color.white.opacity(0.12))
                .padding(.vertical, 6)

            controlsSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
        .padding(.top, 8)
    }

    // MARK: - Ring Display

    private var ringSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.1), lineWidth: 9)

                Circle()
                    .trim(from: 0, to: store.didFinish ? 1.0 : store.progress)
                    .stroke(
                        store.didFinish ? Color.green : store.mode.accentColor,
                        style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: store.progress)

                VStack(spacing: 4) {
                    Text(store.didFinish ? "DONE" : store.mode.title.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle((store.didFinish ? Color.green : store.mode.accentColor).opacity(0.92))

                    Text(store.formattedRemaining)
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())

                    if store.isPaused {
                        Text("PAUSED")
                            .font(.system(size: 9.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(.white.opacity(0.62))
                    } else if store.completedFocusSessions > 0 {
                        Text("\(store.completedFocusSessions) \(store.completedFocusSessions == 1 ? "session" : "sessions") today")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.62))
                    }
                }
            }
            .frame(width: 170, height: 170)

            Text(store.isPillVisible ? "Visible on notch while collapsed" : "Stays on notch once started")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.62))
        }
    }

    // MARK: - Controls & Presets

    private var controlsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("PRESETS")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.white.opacity(0.62))

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 7),
                        GridItem(.flexible(), spacing: 7),
                        GridItem(.flexible(), spacing: 7)
                    ],
                    spacing: 7
                ) {
                    ForEach(TimerPreset.all) { preset in
                        presetButton(preset)
                    }
                }
            }

            // Fine time adjust
            HStack(spacing: 8) {
                Button {
                    store.adjustMinutes(by: -1)
                } label: {
                    Text("-1m")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(DrawerButtonStyle())

                Button {
                    store.adjustMinutes(by: 5)
                } label: {
                    Text("+5m")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(DrawerButtonStyle())

                Spacer()
            }

            Spacer(minLength: 4)

            // Primary transport controls
            HStack(spacing: 12) {
                Button {
                    store.toggleStartPause()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: store.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(store.isRunning ? "Pause" : (store.isPaused ? "Resume" : "Start"))
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(store.mode.accentColor, in: Capsule())
                }
                .buttonStyle(DrawerButtonStyle())

                Button {
                    store.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 38, height: 38)
                        .background(Color.white.opacity(0.09), in: Circle())
                }
                .buttonStyle(DrawerButtonStyle())
                .help("Reset Timer")
            }
        }
        .padding(.vertical, 6)
    }

    private func presetButton(_ preset: TimerPreset) -> some View {
        let isSelected = store.mode == preset.mode && store.totalSeconds == preset.minutes * 60
        return Button {
            store.selectPreset(preset)
        } label: {
            Text(preset.label)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isSelected ? .black : .white.opacity(0.82))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    isSelected ? store.mode.accentColor : Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }
}
