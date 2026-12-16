import Foundation

@main struct MathsSceneCheck {
    @MainActor static func main() throws {
        let library = UserDefaults(suiteName: "MathsLibraryCheck.\(UUID())")!
        let cards = ConceptStore(defaults: library)
        let endpoints = [
            "mean": "5.00 + 5.00 + 5.00", "mode": "Mode = 3", "range": "7.00",
            "weighted mean": "76.0", "percentage change": "25.0%", "probability": "0.5",
            "compound interest": "110.25", "gradient": "6.00 ÷ 2.00 = 3",
            "variance": "4.000", "standard deviation": "2.00", "integration by parts": "-2.00"
        ]
        for card in StudyConcept.maths {
            let name = card.key
            guard let scene = MathsScene.example(name) else { fatalError(name) }
            precondition(scene.valid, name)
            let first = scene.frames.first!, last = scene.frames.last!
            precondition(first.lines != last.lines || first.dots != last.dots, name)
            if let expected = endpoints[name] { precondition(last.label.contains(expected), name) }
            if name == "median" { precondition(last.dots == [[6,1],[6,1]]) }
            if name == "expected value" { precondition(last.lines.allSatisfy { $0[1][1] == 2 }) }
            cards.draft = card
            cards.save()
            let json = String(decoding: try JSONEncoder().encode(scene), as: UTF8.self)
            precondition(json.utf8.count <= 262144, name)
            let copy = try MathsScene.parse(json)
            precondition(copy == scene)
        }
        let libraryCopy = ConceptStore(defaults: library)
        precondition(libraryCopy.concepts.count == StudyConcept.maths.count)
        precondition(libraryCopy.concepts.allSatisfy { $0.builtInAnimation == $0.key })
        print("Validated and restored \(libraryCopy.concepts.count) built-in animations")
        precondition(MathsScene.example("derivative")!.frames.last!.label.contains("6.00"))
        precondition(MathsScene.example("integral")!.frames.last!.label.contains("8.000"))
        let sample = #"{"title":"Rise","explanation":"Follow the point.","bounds":[-1,3,-1,3],"frames":[{"label":"Start","lines":[],"dots":[[0,0]]},{"label":"End","lines":[],"dots":[[2,2]]}]}"#
        let scene = try MathsScene.parse("```json\n" + sample + "\n```")
        for invalid in ["{}", "hello", sample.replacingOccurrences(of: "[2,2]",with: "[2]"),
                        sample.replacingOccurrences(of: "[2,2]",with: "[2,99999]"),
                        sample.replacingOccurrences(of: "[-1,3,-1,3]",with: "[0,0,0,1]"),
                        sample.replacingOccurrences(of: "[[2,2]]",with: "[]")] {
            precondition((try? MathsScene.parse(invalid)) == nil)
        }
        let defaults = UserDefaults(suiteName: "MathsSceneCheck.\(UUID())")!
        let store = ConceptStore(defaults: defaults)
        store.draft = StudyConcept(name: "Rise", animation: scene)
        store.save()
        precondition(ConceptStore(defaults: defaults).concepts.first?.animation == scene)
        store.draft = StudyConcept(name: "Second derivative")
        store.save()
        let restored = ConceptStore(defaults: defaults)
        let saved = restored.concepts[0]
        precondition(saved.builtInAnimation == "second derivative" && saved.hasAnimation)
        precondition(restored.saveAnimation(scene, for: saved, imported: true) == nil)
        let reopened = ConceptStore(defaults: defaults)
        precondition(reopened.concepts.count == 2 && reopened.concepts[0].id == saved.id)
        precondition(reopened.concepts[0].animation == scene && reopened.concepts[0].builtInAnimation == nil)
        precondition(reopened.saveAnimation(scene, for: StudyConcept(name: "Rise"), imported: true) != nil)
        precondition(reopened.concepts.count == 2)
        let legacy = StudyConcept(name: "Derivative")
        reopened.select(legacy)
        precondition(reopened.saveAnimation(MathsScene.example(legacy.key)!, for: legacy, imported: false) == nil)
        let relaunched = ConceptStore(defaults: defaults)
        precondition(relaunched.concepts[0].builtInAnimation == "derivative")
        precondition(relaunched.concepts[1].animation == scene)
        let draft = StudyConcept(name: "Work in progress")
        relaunched.draft = draft
        precondition(relaunched.saveAnimation(scene, for: legacy, imported: true) != nil)
        precondition(relaunched.draft == draft && relaunched.concepts.first?.animation == nil)
        relaunched.draft = StudyConcept(name: "Rise")
        precondition(relaunched.saveAnimation(scene, for: relaunched.draft!, imported: true) != nil)
        precondition(relaunched.draft?.animation == nil)
        relaunched.draft = relaunched.concepts.first
        relaunched.rename("Integral")
        relaunched.save()
        precondition(relaunched.concepts.first?.builtInAnimation == "integral")
        relaunched.draft = relaunched.concepts.first
        relaunched.rename("An unrelated concept")
        relaunched.save()
        precondition(relaunched.concepts.first?.hasAnimation == false)
        let stale = StudyConcept(name: "Integral", builtInAnimation: "derivative")
        defaults.set(try JSONEncoder().encode([stale]), forKey: "Maths.concepts.v1")
        precondition(ConceptStore(defaults: defaults).concepts.first?.builtInAnimation == "integral")
        let invalid = MathsScene(title: "Broken", explanation: "", bounds: [], frames: [])
        let corrupt = StudyConcept(name: "Malformed", animation: invalid)
        let bytes = try JSONEncoder().encode([corrupt])
        defaults.set(bytes, forKey: "Maths.concepts.v1")
        let damaged = ConceptStore(defaults: defaults)
        do {
            _ = try MathsScene.playback(for: damaged.concepts[0])
            preconditionFailure("Invalid saved geometry reached the player")
        } catch MathsScene.ImportError.invalid {}
        precondition(defaults.data(forKey: "Maths.concepts.v1") == bytes)
        precondition(damaged.saveAnimation(scene, for: corrupt, imported: true) == nil)
        let repaired = try MathsScene.playback(for: damaged.concepts[0])
        precondition(repaired == scene)
        print("Animation geometry, values, validation and persistence passed")
    }
}
