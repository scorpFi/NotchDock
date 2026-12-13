import AppKit
import Combine
import Foundation
import SwiftUI

enum TimerMode: String, Equatable, Sendable {
    case focus
    case breakTime

    var title: String {
        switch self {
        case .focus: return "Focus"
        case .breakTime: return "Break"
        }
    }

    var accentColor: Color {
        switch self {
        case .focus: return .orange
        case .breakTime: return .green
        }
    }
}

struct TimerPreset: Identifiable, Equatable {
    let id: String
    let label: String
    let minutes: Int
    let mode: TimerMode

    static let all: [TimerPreset] = [
        TimerPreset(id: "f15", label: "15m", minutes: 15, mode: .focus),
        TimerPreset(id: "f25", label: "25m", minutes: 25, mode: .focus),
        TimerPreset(id: "f45", label: "45m", minutes: 45, mode: .focus),
        TimerPreset(id: "f60", label: "60m", minutes: 60, mode: .focus),
        TimerPreset(id: "b5", label: "5m Break", minutes: 5, mode: .breakTime),
        TimerPreset(id: "b10", label: "10m Break", minutes: 10, mode: .breakTime)
    ]
}

@MainActor
final class TimerStore: ObservableObject {
    @Published private(set) var mode: TimerMode = .focus
    @Published private(set) var totalSeconds: Int = 25 * 60
    @Published private(set) var remainingSeconds: Int = 25 * 60
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var didFinish: Bool = false
    @Published private(set) var completedFocusSessions: Int = 0

    private var endDate: Date?
    private var tickTimer: Timer?
    private var finishResetWorkItem: DispatchWorkItem?

    @Published private(set) var isPaused = false

    /// Whether the compact timer pill should stay visible on the collapsed notch.
    var isPillVisible: Bool {
        isRunning || isPaused || didFinish
    }

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        let elapsed = Double(totalSeconds - remainingSeconds)
        return min(max(0, elapsed / Double(totalSeconds)), 1)
    }

    var formattedRemaining: String {
        let clamped = max(0, remainingSeconds)
        let hours = clamped / 3600
        let mins = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    func selectPreset(_ preset: TimerPreset) {
        stopTicker()
        finishResetWorkItem?.cancel()
        didFinish = false
        isPaused = false
        mode = preset.mode
        totalSeconds = preset.minutes * 60
        remainingSeconds = totalSeconds
    }

    func toggleStartPause() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    func start() {
        finishResetWorkItem?.cancel()
        didFinish = false
        isPaused = false
        if remainingSeconds <= 0 {
            remainingSeconds = totalSeconds
        }
        isRunning = true
        endDate = Date().addingTimeInterval(TimeInterval(remainingSeconds))
        startTicker()
    }

    func pause() {
        guard isRunning else { return }
        handleTick()
        guard isRunning else { return }
        stopTicker()
        isPaused = true
    }

    func reset() {
        stopTicker()
        finishResetWorkItem?.cancel()
        didFinish = false
        isPaused = false
        remainingSeconds = totalSeconds
    }

    func adjustMinutes(by delta: Int) {
        if isRunning {
            handleTick()
            guard isRunning else { return }
        }
        let deltaSeconds = delta * 60
        let newRemaining = max(60, min(180 * 60, remainingSeconds + deltaSeconds))
        guard newRemaining != remainingSeconds, delta >= 0 || newRemaining < remainingSeconds else { return }
        remainingSeconds = newRemaining
        if !isRunning && !isPaused {
            totalSeconds = newRemaining
        } else {
            totalSeconds = max(totalSeconds, newRemaining)
            if isRunning {
                endDate = Date().addingTimeInterval(TimeInterval(newRemaining))
            }
        }
        didFinish = false
    }

    private func startTicker() {
        tickTimer?.invalidate()
        let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.handleTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func stopTicker() {
        tickTimer?.invalidate()
        tickTimer = nil
        isRunning = false
        endDate = nil
    }

    private func handleTick() {
        guard isRunning else { return }
        updateRemainingFromClock()
        if remainingSeconds <= 0 {
            completeSession()
        }
    }

    private func updateRemainingFromClock() {
        guard let endDate else { return }
        let secs = Int(ceil(endDate.timeIntervalSinceNow))
        let updated = max(0, secs)
        if updated != remainingSeconds { remainingSeconds = updated }
    }

    private func completeSession() {
        stopTicker()
        remainingSeconds = 0
        didFinish = true
        if mode == .focus {
            completedFocusSessions += 1
        }
        NSSound(named: NSSound.Name("Glass"))?.play()

        finishResetWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.didFinish else { return }
            self.didFinish = false
            self.remainingSeconds = self.totalSeconds
        }
        finishResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: work)
    }
}
