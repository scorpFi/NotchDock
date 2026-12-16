import SwiftUI
@testable import NotchDock

@main struct TopicCheck {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: "TopicCheck." + UUID().uuidString)!
        let oldJSON = #"[{"id":"BCB029F5-AE01-42E6-B4C5-844703F18A24","name":"Probability","meaning":"Chance","formula":"p","example":"Coin toss"}]"#
        defaults.set(Data(oldJSON.utf8), forKey: "Maths.concepts.v1")
        let maths = ConceptStore(defaults: defaults)
        let coding = ConceptStore(.coding, defaults: defaults)
        let original = maths.concepts[0]
        precondition(maths.members(of: .unsorted) == [original])
        precondition(maths.saveTopic("  ") != nil && maths.saveTopic("unsorted") != nil)
        precondition(maths.saveTopic("  Probability  theory ") == nil)
        let probability = maths.topics[0]
        precondition(maths.saveTopic("probability   Theory") != nil)
        maths.assignTopic(probability.id)
        precondition(maths.concepts[0].topicID == probability.id && maths.concepts[0].id == original.id)
        precondition(maths.saveTopic("Calculus") == nil)
        let calculus = maths.topics[0]
        precondition(coding.topics == [.unsorted])
        for name in ["Integral", "Chain rule", "Derivative"] {
            maths.draft = StudyConcept(topicID: calculus.id)
            maths.rename(name)
            maths.save()
        }
        precondition(maths.members(of: calculus).map(\.name) == ["Chain rule", "Derivative", "Integral"])
        let saved = maths.concepts[0]
        let scene = MathsScene.example("derivative")!
        precondition(maths.saveAnimation(scene, for: saved, imported: true) == nil)
        maths.toggleTopic(probability)
        maths.toggleTopic(.unsorted)
        let reopened = ConceptStore(defaults: defaults)
        precondition(reopened.topics == maths.topics && reopened.concepts == maths.concepts)
        precondition(reopened.topics[1].collapsed && reopened.topics[2].collapsed)
        precondition(reopened.concepts[0].animation == scene && reopened.concepts[0].topicID == calculus.id)
        reopened.draft = reopened.concepts.first
        reopened.assignTopic(nil)
        reopened.draft = nil
        precondition(reopened.concepts[0].topicID == calculus.id)
        reopened.assignTopic(probability.id)
        precondition(!reopened.topics[1].collapsed && reopened.concepts[0].animation == scene)
        precondition(reopened.saveTopic("Statistics", renaming: probability.id) == nil)
        precondition(reopened.topic(for: reopened.concepts[0]).name == "Statistics")
        reopened.assignTopic(calculus.id)
        reopened.toggleTopic(reopened.topics[1])
        precondition(coding.saveTopic("Calculus") == nil)
        coding.removeTopic(coding.topics[0].id!)
        precondition(coding.saveTopic("SQL", assignCurrent: true) == nil)
        coding.rename("GROUP BY")
        coding.save()
        precondition(coding.saveTopic("Python", assignCurrent: false) == nil)
        let python = coding.topics[0]
        for name in ["Variable", "For loop"] {
            coding.draft = StudyConcept(topicID: python.id)
            coding.rename(name)
            coding.save()
        }
        let loaded = ConceptStore(.coding, defaults: defaults)
        precondition(loaded.topics.count == 3 && loaded.members(of: python).count == 2)
        precondition(CodeWalkthrough.starter(loaded.concepts[0]) == "for loop")
        let code = loaded.concepts[0].example
        loaded.draft = loaded.concepts[0]
        loaded.assignTopic(nil)
        loaded.save()
        precondition(loaded.concepts[0].example == code && loaded.concepts[0].topicID == nil)
        loaded.assignTopic(python.id)
        precondition(loaded.concepts == coding.concepts)
        if CommandLine.arguments.contains("--render") {
            try render(reopened, "maths")
            try render(loaded, "coding")
            loaded.draft = StudyConcept(topicID: python.id)
            try render(loaded, "draft")
            loaded.draft = nil
            reopened.draft = reopened.concepts[0]
            try render(reopened, "edit")
            reopened.draft = nil
        }
        loaded.removeTopic(python.id!)
        let final = ConceptStore(.coding, defaults: defaults)
        precondition(final.concepts.count == 3 && final.members(of: .unsorted).count == 2)
        precondition(final.concepts[0].example == code && final.topics.count == 2)
        precondition(ConceptStore(defaults: defaults).concepts == reopened.concepts)
        print("Topics passed for existing cards, drafts, assignment, disclosure, persistence, renaming, removal, animation and code")
    }

    @MainActor static func render(_ store: ConceptStore, _ name: String) throws {
        let view = ConceptModuleView(store: store).font(.drawerBody).environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view.frame(width: 756, height: 304).background(.black))
        host.frame = NSRect(x: 0, y: 0, width: 756, height: 304)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/QA-topic-\(name).png"))
    }
}
