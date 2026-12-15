import Foundation

@main struct TimerRestorationCheck {
    @MainActor static func main() {
        let defaults = UserDefaults(suiteName: "NotchDock.test." + UUID().uuidString)!
        let timer = TimerStore(defaults: defaults)
        timer.selectPreset(TimerPreset.all[0])
        timer.start()
        timer.adjustMinutes(by: 5)
        let restored = TimerStore(defaults: defaults)
        precondition(restored.isRunning && (1198...1200).contains(restored.remainingSeconds))
        restored.pause()
        let paused = TimerStore(defaults: defaults)
        precondition(paused.isPaused && !paused.isRunning)
        paused.reset()
        let reset = TimerStore(defaults: defaults)
        precondition(!reset.isPillVisible && reset.remainingSeconds == 1200)
        let key = "NotchDock.focus.v1"
        var state = try! JSONSerialization.jsonObject(with: defaults.data(forKey: key)!) as! [String: Any]
        state["deadline"] = Date().addingTimeInterval(-1).timeIntervalSinceReferenceDate
        defaults.set(try! JSONSerialization.data(withJSONObject: state), forKey: key)
        let done = TimerStore(defaults: defaults)
        let again = TimerStore(defaults: defaults)
        precondition(done.completedFocusSessions == 1 && again.completedFocusSessions == 1)
        precondition(!again.isRunning)
        print("Running, paused, reset and expired timer restoration passed")
    }
}
