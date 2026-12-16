import AppKit
import Combine
import Foundation
import SwiftUI

extension NotificationCenter {
    // Foundation can post the midnight notification from a worker thread.
    func observeDayChange(_ action: @escaping @MainActor @Sendable () -> Void) -> NSObjectProtocol {
        addObserver(forName: .NSCalendarDayChanged, object: nil, queue: nil) { @Sendable _ in
            Task { @MainActor in action() }
        }
    }
}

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

    private struct Snapshot: Codable {
        let mode: String
        let total: Int
        let remaining: Int
        let deadline: Date?
        let paused: Bool
        let day: Date
        let sessions: Int
    }

    private let defaults: UserDefaults
    private let key = "NotchDock.focus.v1"
    private var sessionDay = Calendar.current.startOfDay(for: Date())
    private var endDate: Date?
    var restoredCompletion = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: key),
              let state = try? JSONDecoder().decode(Snapshot.self, from: data),
              let savedMode = TimerMode(rawValue: state.mode),
              (1...10800).contains(state.total), (0...state.total).contains(state.remaining),
              (0...86400).contains(state.sessions),
              !state.paused || (state.deadline == nil && state.remaining > 0) else { return }
        mode = savedMode
        totalSeconds = state.total
        remainingSeconds = state.remaining
        isPaused = state.paused
        if Calendar.current.isDateInToday(state.day) { completedFocusSessions = state.sessions }
        if let deadline = state.deadline {
            if deadline > Date() {
                endDate = min(deadline, Date().addingTimeInterval(Double(totalSeconds)))
                isRunning = true
                updateRemainingFromClock()
                startTicker()
            } else {
                restoredCompletion = mode == .focus
                if mode == .focus && Calendar.current.isDateInToday(deadline) { completedFocusSessions += 1 }
                remainingSeconds = totalSeconds
                persist()
            }
        }
    }

    func refreshDay() {
        guard !Calendar.current.isDateInToday(sessionDay) else { return }
        sessionDay = Calendar.current.startOfDay(for: Date())
        completedFocusSessions = 0
        persist()
    }

    // Save the deadline only on user actions and transitions, never on each tick.
    private func persist() {
        let state = Snapshot(mode: mode.rawValue, total: totalSeconds,
                             remaining: didFinish ? totalSeconds : remainingSeconds,
                             deadline: endDate, paused: isPaused, day: sessionDay, sessions: completedFocusSessions)
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: key) }
    }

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
        guard (1...180).contains(preset.minutes) else { return }
        defer { persist() }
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
        guard !isRunning else { return }
        defer { persist() }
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
        defer { persist() }
        guard isRunning else { return }
        handleTick()
        guard isRunning else { return }
        stopTicker()
        isPaused = true
    }

    func reset() {
        defer { persist() }
        stopTicker()
        finishResetWorkItem?.cancel()
        didFinish = false
        isPaused = false
        remainingSeconds = totalSeconds
    }

    func adjustMinutes(by delta: Int) {
        defer { persist() }
        if isRunning {
            handleTick()
            guard isRunning else { return }
        }
        let deltaSeconds = max(-180, min(180, delta)) * 60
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
        let updated = Int(min(Double(totalSeconds), max(0, ceil(endDate.timeIntervalSinceNow))))
        if updated != remainingSeconds { remainingSeconds = updated }
    }

    private func completeSession() {
        let completedToday = endDate.map { Calendar.current.isDateInToday($0) } ?? false
        refreshDay()
        stopTicker()
        remainingSeconds = 0
        didFinish = true
        if mode == .focus && completedToday {
            completedFocusSessions += 1
        }
        persist()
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

extension TimerStore {
    func beginFocus(_ minutes: Int) {
        guard !isRunning, !isPaused, (1...180).contains(minutes) else { return }
        restoredCompletion = false
        selectPreset(TimerPreset(id: "session", label: "\(minutes)m", minutes: minutes, mode: .focus))
        start()
    }
}
