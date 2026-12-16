import Foundation
@testable import NotchDock

// Exercise per-install preference restoration without creating accounts or writing live preferences.
private final class ProfileDefaults: UserDefaults {
    var values = [String: Any]()

    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}

@main struct ProfileCheck {
    @MainActor static func main() {
        let modules = NotchModule.allCases
        let elapsed = ContinuousClock().measure {
            for i in 0..<10_000 {
                autoreleasepool {
                    let defaults = ProfileDefaults()
                    let id = UUID()
                    let stale = UUID()
                    let module = modules[i % modules.count]
                    let existing = i.isMultiple(of: 2)
                    let minutes = 1 + i % 180
                    defaults.values["drawerTabs.v1"] = [id.uuidString, stale.uuidString, module.id, "invalid", module.id, "today"]
                    defaults.values["startTab"] = existing ? id.uuidString : stale.uuidString
                    let tabs = DrawerTabs(defaults: defaults)
                    tabs.reconcile(noteIDs: [id])
                    let restored = DrawerTabs(defaults: defaults)
                    precondition(restored.selected == (existing ? .scratchpad(id) : .tool(.today)))
                    precondition(restored.pinned == (module == .today ? [.scratchpad(id)] : [.scratchpad(id), .tool(module)]))
                    let timer = TimerStore(defaults: defaults)
                    timer.selectPreset(.init(id: "test", label: "Test", minutes: minutes, mode: existing ? .focus : .breakTime))
                    let restoredTimer = TimerStore(defaults: defaults)
                    precondition(restoredTimer.totalSeconds == minutes * 60 && restoredTimer.mode == timer.mode)
                    let subject: ConceptStore.Subject = existing ? .coding : .maths
                    let concepts = ConceptStore(subject, defaults: defaults)
                    let title = "Concept \(i)"
                    concepts.draft = StudyConcept(name: title, example: "Sample")
                    concepts.save()
                    precondition(ConceptStore(subject, defaults: defaults).concepts.first?.name == title)
                    precondition(ConceptStore(existing ? .maths : .coding, defaults: defaults).concepts.isEmpty)
                }
            }
        }
        print("10,000 independent in-memory preference profiles restored tabs, timer presets and concept histories in", elapsed)
    }
}
