import Foundation

struct CodeStep: Codable, Sendable {
    let line: Int
    let note: String
    let values: [String]
    let output: String

    init(_ line: Int, _ note: String, _ values: [String], _ output: String = "") {
        self.line = line
        self.note = note
        self.values = values
        self.output = output
    }
}

enum CodeWalkthrough {
    static func language(_ item: StudyConcept) -> String {
        let name = (item.language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch name {
        case "py", "python3": return "python"
        case "js", "node", "node.js": return "javascript"
        case "sqlite", "sqlite3": return "sql"
        default: return name
        }
    }

    // Match the actual source so renaming a card is safe and edits never play a stale lesson.
    static func starter(_ item: StudyConcept) -> String? {
        StudyConcept.coding.first {
            language($0) == language(item) && $0.example == item.example
        }?.key
    }

    static func lesson(_ key: String) -> [CodeStep] {
        typealias S = CodeStep
        switch key {
        case "variable":
            return [
                S(1,"Assign 12 to the name price.",["price = 12"]),
                S(2,"Read price and multiply it by three.",["12 × 3","36"]),
                S(2,"Print the result. The original price stays the same.",["price = 12"],"36")
            ]
        case "for loop":
            var steps = [S]()
            var output = [String]()
            for x in 1...3 {
                steps.append(S(1,"Take item \(x) from the list and assign it to x.",["x = \(x)"],output.joined(separator: "\n")))
                output.append(String(x*x))
                steps.append(S(2,x == 3 ? "Print the last square. The list is exhausted." : "Square x and print the result. Return to the loop.",
                               ["\(x) ** 2","\(x*x)"],output.joined(separator: "\n")))
            }
            return steps
        case "function":
            return [
                S(1,"Define square. Its body waits until the function is called.",["square(x)"]),
                S(4,"Call square with 5 before print can run.",["square(5)","x = 5"]),
                S(2,"Square the argument and return the result to the caller.",["5 ** 2","25"]),
                S(4,"Back at the call site, print the returned value.",["print(25)"],"25")
            ]
        case "if statement":
            return [
                S(1,"Store the score.",["score = 72"]),
                S(2,"Compare the score with the threshold.",["72 >= 70","True"]),
                S(3,"The condition is true, so Python runs the indented line.",["print('First')"],"First")
            ]
        case "list":
            return [
                S(1,"Build an ordered list of three prices.",["8","12","15"]),
                S(2,"Index zero selects the first price.",["prices[0]","8"]),
                S(2,"Print the selected value.",["8"],"8")
            ]
        case "dictionary":
            return [
                S(1,"Associate each day with a sales figure.",["Mon = 30","Tue = 45"]),
                S(2,"Look up the value stored under Tue.",["sales['Tue']","45"]),
                S(2,"Print Tuesday’s sales.",["45"],"45")
            ]
        case "list comprehension":
            var steps = [S]()
            var squares = [Int]()
            for x in 0..<4 {
                squares.append(x*x)
                steps.append(S(1,"Take \(x) from range(4), square it and append \(x*x).",["x = \(x)","\(squares)"]))
            }
            return steps + [S(2,"The list is complete. Print all four squares.",["squares","\(squares)"],"\(squares)")]
        case "numerical derivative":
            return [
                S(1,"Choose a point and a small distance on either side.",["x = 3","h = 0.001"]),
                S(2,"Square the point just to the right of 3.",["3.001²","9.006001"]),
                S(2,"Square the point just to the left of 3.",["2.999²","8.994001"]),
                S(2,"Divide the change in height by the full distance between the points.",["0.012 ÷ 0.002","≈ 6"]),
                S(3,"Round the slope to three decimal places and print it.",["round(slope, 3)"],"6.0")
            ]
        case "select":
            return [
                S(2,"Start with the three rows in products.",["products","3 rows"]),
                S(1,"Select the name and price from each row.",["name","price"]),
                S(1,"Return both columns for all three products.",["3 rows","2 columns"],"name  |  price\nNotebook  |  8.0\nPen  |  2.0\nBag  |  30.0")
            ]
        case "where":
            return [
                S(1,"Read the three products.",["Notebook 8","Pen 2","Bag 30"]),
                S(2,"Keep Notebook because its price is below 20.",["8 < 20","Keep"]),
                S(2,"Keep Pen for the same reason.",["2 < 20","Keep"]),
                S(2,"Exclude Bag because its price is too high.",["30 < 20","Skip"]),
                S(1,"Return only the names of the two matching rows.",["2 matches"],"name\nNotebook\nPen")
            ]
        case "group by":
            return [
                S(2,"Read three orders from the sample table.",["North 30","South 20","North 15"]),
                S(3,"Group orders that have the same region.",["North [30, 15]","South [20]"]),
                S(1,"Add the two amounts for North.",["30 + 15","45"]),
                S(1,"South has one order. Return one total per region.",["North 45","South 20"],"region  |  sales\nNorth  |  45.0\nSouth  |  20.0")
            ]
        case "arrow function":
            return [
                S(1,"Store the arrow function in double.",["double","x => x * 2"]),
                S(2,"Call double with the number 4.",["double(4)","x = 4"]),
                S(1,"The expression returns twice its input.",["4 × 2","8"]),
                S(2,"Log the returned value.",["console.log(8)"],"8")
            ]
        case "array map":
            return [
                S(1,"Create the original array.",["prices","[10, 20]"]),
                S(2,"Apply the callback to the first element.",["10 × 2","[20]"]),
                S(2,"Append the second result to the new array.",["20 × 2","[20, 40]"]),
                S(2,"Log the new array. The original prices stay unchanged.",["prices","[10, 20]"],"[ 20, 40 ]")
            ]
        default: return []
        }
    }
}

extension CodeWalkthrough {
    static let traceSourceLimit = 20_000

    struct Trace: Decodable, Sendable {
        var steps: [CodeStep]
        var message: String
    }

    // Use the same isolated interpreter, time limit and output limit as Run.
    static func tracePython(_ source: String) async -> Trace {
        guard source.utf8.count <= traceSourceLimit else {
            return Trace(steps: [], message: "Trace supports up to 20 KB of Python.")
        }
        let encoded = Data(source.utf8).base64EncodedString()
        let script = #"""
        import base64, contextlib, json, sys, reprlib
        source = base64.b64decode('\#(encoded)').decode()
        steps, pending = [], {}
        message = ''
        class Output:
            text = ''
            def write(self, text):
                self.text = (self.text + text)[-120:]
                return len(text)
            def flush(self): pass
        output = Output()
        class Limit(BaseException): pass
        def record(frame, event, arg):
            if frame.f_code.co_filename != '<example>': return None
            if event not in ('line', 'return', 'exception'): return record
            old = pending.pop(id(frame), None)
            if old:
                scope = frame.f_code.co_name
                note = 'After line ' + str(old)
                if scope != '<module>': note += ' in ' + scope
                if event == 'exception': note = 'Exception on line ' + str(old)
                if event == 'return' and arg is not None: note += '  →  ' + reprlib.repr(arg)[:36]
                values = []
                for k, v in frame.f_locals.items():
                    if isinstance(k,str) and not k.startswith('__'):
                        values.append(k[:16] + ' = ' + reprlib.repr(v)[:40])
                step = dict(line=old, note=note, values=values[-5:], output=output.text.rstrip('\n'))
                if len(steps) >= 60 or len(json.dumps(steps + [step])) > 15000: raise Limit
                steps.append(step)
            if event == 'line': pending[id(frame)] = frame.f_lineno
            return record
        try:
            program = compile(source, '<example>', 'exec')
            with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
                sys.settrace(record)
                try: exec(program, {'__name__':'__main__'})
                finally: sys.settrace(None)
        except Limit: message = 'Trace limit reached. Showing the first steps.'
        except BaseException as e: message = type(e).__name__ + ': ' + str(e)[:150]
        print(json.dumps(dict(steps=steps, message=message)))
        """#
        let result = await SnippetRunner.run(script, language: "python")
        guard !result.failed, let trace = try? JSONDecoder().decode(Trace.self, from: Data(result.text.utf8)) else {
            return Trace(steps: [], message: result.failed ? result.text : "Could not trace this code. Try Run for details.")
        }
        return trace
    }
}
