import SwiftUI
import Charts

struct LearningLab: View {
    @EnvironmentObject var memory: MemoryStore
    @State private var value = 5.0
    @State private var second = 4.0
    @State private var guess = ""
    @State private var revealed = false
    private var lesson: String { memory.lesson }
    private let lessons = ["Spread","Slope","Supply & demand","Break-even","Accounts","Decision tree","Python","Debug"]
    private var a: Int { Int(value) }
    private var b: Int { Int(second) }
    private var prompt: String {
        switch lesson {
        case "Spread": "What happens to the mean and population standard deviation as the dots move apart?"
        case "Slope": "For y = \(a)x², what is the slope at x = \(b)?"
        case "Supply & demand": "Supply price = Q + \(b). Demand price = \(20+a) − Q. Where do they meet?"
        case "Break-even": "Fixed costs are £100. Each sale contributes £\(a). How many whole sales cover costs?"
        case "Accounts": "Sell £\(b) of stock for £\(a) cash. What changes if there are no taxes or other costs?"
        case "Decision tree": "Invest £30 or keep it? Success pays £\(b*10), failure pays £0. Compare expected net gains."
        case "Python": "Predict the output.\n\nprice = \(a)\nunits = \(b)\nprint(price * units)"
        default: "Fix the line to print the total cost.\n\nprice = \(a)\nunits = \(b)\nprint(price + units)"
        }
    }
    private var answer: String {
        switch lesson {
        case "Spread": "Mean = (\(10-a) + \(10+a)) ÷ 2 = 10.\nVariance = (\(a*a) + \(a*a)) ÷ 2 = \(a*a).\nStandard deviation = √\(a*a) = \(a)."
        case "Slope": "Apply the power rule.\ny′ = 2 × \(a)x = \(2*a)x\ny′(\(b)) = \(2*a) × \(b) = \(2*a*b)."
        case "Supply & demand": "2Q = \(20+a-b). Quantity = \((20+value-second)/2). Price = \((20+value+second)/2)."
        case "Break-even": "100 ÷ \(a), rounded up, gives \((99+a)/a) sales. Profit at that volume is £\(((99+a)/a)*a-100)."
        case "Accounts": "Profit = £\(a-b). Cash rises £\(a), inventory falls £\(b). Net assets and retained earnings both change by £\(a-b). Operating cash inflow is £\(a)."
        case "Decision tree": "Invest → success (£\(b*10-30)) or failure (£-30).\nExpected gain = \(a*10)% × £\(b*10) − £30 = £\(a*b-30).\nKeep → £0 gain. This ignores risk preferences."
        default: "print(price * units)\n\(a) × \(b) = \(a*b). Addition would give \(a+b)."
        }
    }
    private var labels: [String] {
        switch lesson {
        case "Spread": ["Distance from 10"]
        case "Slope": ["Coefficient","Point x"]
        case "Supply & demand": ["Demand shift","Supply intercept"]
        case "Break-even": ["Contribution (£)"]
        case "Accounts": ["Selling price (£)","Cost (£)"]
        case "Decision tree": ["Chance (tenths)","Payout (£10s)"]
        default: ["Price","Units"]
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("‹ Library") { memory.lab = false }
                Spacer()
                Picker("Lesson", selection: $memory.lesson) {
                    ForEach(lessons, id: \.self) { Text($0) }
                }.frame(width: 210)
                Spacer()
                Button("Save for review") {
                    let card = MemoryCard(kind: "Lesson", title: "\(lesson) · \(a)" + (labels.count > 1 ? ", \(b)" : ""), answer: answer, question: prompt + context)
                    memory.save(card)
                    if memory.selected == card.id, revealed, let correct {
                        memory.response = guess
                        memory.grade(correct ? .got : .again, card: card)
                    }
                }
            }
            HStack(spacing: 26) {
                VStack {
                    graph.frame(height: 110)
                    control(labels[0], value: $value)
                    if labels.count > 1 { control(labels[1], value: $second) }
                }.frame(width: 310)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(prompt + context).font(.headline)
                        TextField("Your prediction", text: $guess).onSubmit(check)
                        Button("Check steps", action: check)
                        if revealed {
                            if let correct {
                                Text(correct ? "Correct" : "Check this step again").foregroundStyle(correct ? Color.mint : .orange)
                            }
                            Text(answer).foregroundStyle(.mint).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(16)
        .onChange(of: prompt + context) { guess = ""; revealed = false }
        .onChange(of: value) { guess = ""; revealed = false }
        .onChange(of: second) { guess = ""; revealed = false }
    }
    private var context: String {
        if lesson == "Spread" { return " Values are \(10-a) and \(10+a)." }
        if lesson == "Decision tree" { return " Success chance is \(a*10)%." }
        return ""
    }
    private var correct: Bool? {
        let input = guess.lowercased().filter { !$0.isWhitespace }
        guard !input.isEmpty else { return nil }
        switch lesson {
        case "Python": return Int(input) == a*b
        case "Debug": return ["print(price*units)", "print(units*price)"].contains(input)
        case "Break-even": return Int(input) == (99+a)/a
        case "Slope": return Int(input) == 2*a*b
        default: return nil
        }
    }
    private func check() {
        revealed = true
    }
    private func control(_ label: String, value: Binding<Double>) -> some View {
        HStack {
            Text(label).font(.caption).frame(width: 104, alignment: .leading)
            Slider(value: value, in: 1...10, step: 1)
            Text("\(Int(value.wrappedValue))").monospacedDigit()
        }
    }
    @ViewBuilder private var graph: some View {
        if lesson == "Spread" {
            Chart {
                ForEach([10-a,10+a], id: \.self) { x in
                    PointMark(x: .value("Value", x), y: .value("Series", 1)).symbolSize(90).foregroundStyle(.mint)
                }
                RuleMark(x: .value("Mean", 10)).foregroundStyle(.orange)
            }.chartXScale(domain: 0...20).chartYAxis(.hidden)
        } else if ["Supply & demand","Break-even","Slope"].contains(lesson) {
            Chart {
                ForEach(0...20, id: \.self) { x in
                    LineMark(x: .value("x", x), y: .value("y", first(x)), series: .value("Line", "A")).foregroundStyle(.mint)
                    LineMark(x: .value("x", x), y: .value("y", other(x)), series: .value("Line", "B")).foregroundStyle(.orange)
                }
            }.chartXAxisLabel(lesson == "Slope" ? "x · tangent in orange" : lesson == "Break-even" ? "Sales (tens) · fixed cost in orange" : "Quantity · demand in orange")
        } else if lesson == "Decision tree" {
            VStack(alignment: .leading) {
                Text("Keep  →  £0 change")
                Text("Invest  ↗  \(a*10)%   £\(10*b-30)").foregroundStyle(.mint)
                Text("           ↘  \(100-a*10)%   −£30").foregroundStyle(.orange)
            }
        } else {
            Chart {
                BarMark(x: .value("Input", labels[0]), y: .value("Value", a)).foregroundStyle(.mint)
                BarMark(x: .value("Input", labels[1]), y: .value("Value", b)).foregroundStyle(.orange)
            }.chartYScale(domain: 0...10)
        }
    }
    private func first(_ x: Int) -> Int {
        if lesson == "Slope" { return a*x*x }
        return lesson == "Break-even" ? x*10*a : x+b
    }
    private func other(_ x: Int) -> Int {
        if lesson == "Slope" { return 2*a*b*x-a*b*b }
        return lesson == "Break-even" ? 100 : 20+a-x
    }
}
