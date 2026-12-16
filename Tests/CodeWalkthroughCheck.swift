import Foundation

@main struct CodeWalkthroughCheck {
    static func main() async {
        for card in StudyConcept.coding {
            let key = CodeWalkthrough.starter(card)!
            let steps = CodeWalkthrough.lesson(key)
            let count = card.example.components(separatedBy: "\n").count
            precondition(steps.count >= 3 && steps.allSatisfy { (1...count).contains($0.line) })
            let result = await SnippetRunner.run(card.example, language: card.language!)
            precondition(!result.failed && steps.last?.output == result.text, key + " " + result.text)
            var edited = card
            edited.example += "\n"
            precondition(CodeWalkthrough.starter(edited) == nil)
            print(key, "passed")
        }
        let loop = await CodeWalkthrough.tracePython("for x in [2, 5]:\n    print(x * 3)")
        print(loop.message, loop.steps)
        precondition(loop.steps.last?.output == "6\n15")
        let function = await CodeWalkthrough.tracePython("def plus(x):\n    return x+1\nprint(plus(7))")
        precondition(function.steps.contains { $0.line == 2 && $0.values.contains("x = 7") })
        precondition(function.steps.last?.output == "8")
        let error = await CodeWalkthrough.tracePython("print(1 / 0)")
        precondition(error.message.contains("ZeroDivisionError"))
        let long = await CodeWalkthrough.tracePython("for i in range(500):\n    print(i)")
        precondition(long.message.contains("limit") && long.steps.count <= 60)
        print("Custom Python checks passed")
    }
}
