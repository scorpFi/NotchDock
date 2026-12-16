import Foundation

@main struct SnippetCheck {
    static func main() async {
        var failures = 0
        for item in StudyConcept.coding {
            let result = await SnippetRunner.run(item.example, language: item.language!)
            print(item.name, result.text.prefix(160))
            if result.failed || result.text.isEmpty { failures += 1 }
        }
        let exact = await SnippetRunner.run("print('x'*16383)", language: "py")
        if exact.failed || exact.text.utf8.count != 16_383 { failures += 1 }
        let overflow = await SnippetRunner.run("print('x'*16384)", language: "py")
        if !overflow.failed || !overflow.text.contains("Output limited") { failures += 1 }
        let outside = String(reflecting: URL(fileURLWithPath: "README.md").path)
        for (language, source, expected) in [
            ("py", "print(25)", "25"), ("js", "console.log(6 * 7)", "42"),
            ("sql", "SELECT 'a;b'; SELECT SUM(amount) FROM orders", "65"),
            ("python", "print(1/0)", "ZeroDivisionError"), ("SQL", "SELECT bad", "SQL error"),
            ("python", "print('x'*20000)", "Output limited"),
            ("python", "while True: pass", "Stopped after"),
            ("python", "open(\(outside))", "PermissionError"),
            ("javascript", "require('fs').readFileSync(\(outside))", "EPERM")
        ] {
            let result = await SnippetRunner.run(source, language: language)
            if !result.text.contains(expected) { print("Expected", expected, result.text.prefix(140)); failures += 1 }
        }
        let task = Task { await SnippetRunner.run("while(true) {}", language: "js") }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        if await task.value.text != "Stopped." { failures += 1 }
        print("Failures:", failures)
        if failures > 0 { exit(1) }
    }
}
