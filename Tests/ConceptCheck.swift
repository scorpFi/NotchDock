import Foundation

private final class BrowsingDefaults: UserDefaults {
    var values = [String: Any]()
    var historyWrites = 0

    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func set(_ value: Any?, forKey key: String) {
        if key == "Maths.concepts.v1" { historyWrites += 1 }
        values[key] = value
    }
}

@main struct ConceptCheck {
    @MainActor static func main() throws {
        let defaults = UserDefaults(suiteName: "ConceptCheck.\(UUID())")!
        let store = ConceptStore(defaults: defaults)
        for starter in StudyConcept.maths {
            store.rename(starter.name)
            precondition(store.draft?.example == starter.example)
            store.rename("")
            precondition(store.draft?.meaning == "" && store.draft?.formula == "")
        }
        store.rename("  ")
        store.save()
        precondition(store.concepts.isEmpty)
        store.rename("Chain rule")
        store.draft?.example = "My example"
        store.rename("Chain Rule ")
        store.save()
        precondition(store.concepts.first?.example == "My example")
        store.draft = StudyConcept()
        store.rename("chain  rule")
        store.save()
        precondition(!store.message.isEmpty && store.draft != nil)
        store.rename("Taylor series")
        store.save()
        let restored = ConceptStore(defaults: defaults)
        precondition(restored.concepts.map(\.name) == ["Taylor series", "Chain Rule"])
        restored.select(restored.concepts[1])
        restored.draft = restored.concepts.first
        restored.draft?.formula = "dy/dx = dy/du × du/dx"
        restored.save()
        precondition(restored.concepts.count == 2 && restored.concepts[0].formula.contains("dy/du"))
        let coding = ConceptStore(.coding, defaults: defaults)
        precondition(coding.concepts.isEmpty)
        for starter in coding.starters {
            coding.rename(starter.name)
            precondition(coding.draft?.language == starter.language && coding.draft?.example == starter.example)
        }
        coding.save()
        coding.draft = StudyConcept(name: "Array map", example: "[1, 2].map { $0 * 2 }", language: "Swift")
        coding.save()
        let loaded = ConceptStore(.coding, defaults: defaults)
        precondition(loaded.concepts.map(\.language) == ["Swift", "JavaScript"])
        precondition(ConceptStore(defaults: defaults).concepts == restored.concepts)
        let original = loaded.concepts[1]
        let bytesBeforeSelection = defaults.data(forKey: "Coding.concepts.v1")
        loaded.select(original)
        precondition(defaults.data(forKey: "Coding.concepts.v1") == bytesBeforeSelection)
        precondition(ConceptStore(.coding, defaults: defaults).concepts.first == original)
        precondition(loaded.members(of: .unsorted).contains(original))
        loaded.draft = original
        loaded.rename("My map example")
        loaded.save()
        precondition(loaded.concepts.first?.example == original.example)
        precondition(loaded.concepts.first?.language == original.language)
        precondition(!loaded.members(of: .unsorted).contains(original))

        let damaged = UserDefaults(suiteName: "DamagedConceptCheck.\(UUID())")!
        let repeated = try JSONEncoder().encode([original, original])
        for bytes in [Data("unreadable".utf8), repeated] {
            damaged.set(bytes, forKey: "Maths.concepts.v1")
            let library = ConceptStore(defaults: damaged)
            precondition(library.loadError != nil)
            library.draft = StudyConcept(name: "Do not overwrite")
            library.save()
            precondition(library.draft != nil && damaged.data(forKey: "Maths.concepts.v1") == bytes)
        }
        let topics = try JSONEncoder().encode([ConceptTopic.unsorted, .unsorted])
        damaged.set(topics, forKey: "Coding.topics.v1")
        let brokenTopics = ConceptStore(.coding, defaults: damaged)
        precondition(brokenTopics.loadError != nil && brokenTopics.saveTopic("New") != nil)
        precondition(damaged.data(forKey: "Coding.topics.v1") == topics)
        print("Damaged histories preserved and saved code kept on rename")

        let bulk = BrowsingDefaults()
        let items = (0..<10_000).map { StudyConcept(name: String(10_000 - $0), example: "Example") }
        bulk.values["Maths.concepts.v1"] = try JSONEncoder().encode(items)
        let large = ConceptStore(defaults: bulk)
        let elapsed = ContinuousClock().measure {
            for _ in 0..<10 {
                precondition(large.select(large.concepts.last!))
                let group = large.members(of: .unsorted)
                precondition(group.count == items.count && group.first?.name == "1")
            }
        }
        precondition(bulk.historyWrites == 0)
        precondition(ConceptStore(defaults: bulk).concepts.first == large.concepts.first)
        print("10 selections across 10,000 concepts with zero history writes in", elapsed)
        print("Coding checks passed for \(coding.starters.count) starters and independent histories")
        print("Maths checks passed for \(StudyConcept.maths.count) starters, custom entries, duplicates, persistence and editing")
    }
}
