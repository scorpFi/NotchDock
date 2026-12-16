import Foundation
import Combine

struct ConceptTopic: Codable, Identifiable, Equatable {
    // Older concepts have no topic ID and belong here without a migration.
    static let unsorted = ConceptTopic(id: nil, name: "Unsorted")
    let id: UUID?
    var name: String
    var collapsed = false
}

struct StudyConcept: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var meaning = ""
    var formula = ""
    var example = ""
    var language: String?
    var animation: MathsScene?
    var builtInAnimation: String?
    var topicID: UUID?
    var hasAnimation: Bool { animation != nil || builtInAnimation != nil }

    var key: String { name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }

    static let maths = [
        StudyConcept(name: "Limit", meaning: "The value a function approaches as its input gets close to a point. The function can be undefined at that point.", formula: "lim(x → a) f(x) = L", example: "As x → 2, (x² − 4)/(x − 2) approaches 4 because it equals x + 2 for x ≠ 2."),
        StudyConcept(name: "Derivative", meaning: "The instantaneous rate of change of a function, or the slope of its tangent.", formula: "f′(x) = lim(h → 0) [f(x + h) − f(x)] / h", example: "For f(x) = x² the quotient simplifies to 2x + h. As h → 0 we get 2x, so the slope at x = 3 is 6."),
        StudyConcept(name: "Chain rule", meaning: "Differentiate the outer function at the inner value, then multiply by the derivative of the inner function.", formula: "d/dx f(g(x)) = f′(g(x)) g′(x)", example: "For (3x + 1)², multiply 2(3x + 1) by 3 to get 18x + 6."),
        StudyConcept(name: "Integral", meaning: "A definite integral adds up tiny contributions over an interval to give a net total.", formula: "∫ₐᵇ f(x) dx = F(b) − F(a), where F′ = f and f is continuous", example: "∫₀² 3x² dx = [x³]₀² = 8 − 0 = 8."),
        StudyConcept(name: "Continuity", meaning: "At an interior point, the function approaches the value it actually takes there.", formula: "lim(x → a) f(x) = f(a)", example: "For f(x) = x², both the limit at 3 and f(3) equal 9."),
        StudyConcept(name: "Power rule", meaning: "Bring the exponent down as a factor and reduce it by one.", formula: "d/dx xⁿ = n xⁿ⁻¹ for positive integers n", example: "d/dx (4x³) = 4 × 3x² = 12x²."),
        StudyConcept(name: "Product rule", meaning: "Differentiate each factor in turn while leaving the other unchanged, then add.", formula: "(uv)′ = u′v + uv′", example: "d/dx (x² sin x) = 2x sin x + x² cos x."),
        StudyConcept(name: "Quotient rule", meaning: "Differentiate a ratio where the denominator is non-zero.", formula: "(u/v)′ = (u′v − uv′)/v²", example: "For x/(x + 1), the derivative is [(x + 1) − x]/(x + 1)² = 1/(x + 1)²."),
        StudyConcept(name: "Second derivative", meaning: "How quickly the slope changes. Its sign tells you the direction of curvature.", formula: "f″(x) = d/dx f′(x)", example: "For x³ the first derivative is 3x² and the second is 6x."),
        StudyConcept(name: "Partial derivative", meaning: "Differentiate with respect to one variable while holding the others fixed.", formula: "∂f/∂x", example: "For f(x,y) = x²y + y³, hold y fixed to get ∂f/∂x = 2xy."),
        StudyConcept(name: "Indefinite integral", meaning: "The family of functions whose derivative is the integrand on an interval.", formula: "∫ f(x) dx = F(x) + C, where F′ = f", example: "∫ 6x² dx = 2x³ + C. Differentiating gives 6x² for any constant C."),
        StudyConcept(name: "Integration by parts", meaning: "Reverse the product rule to turn one integral into an easier one.", formula: "∫ u dv = uv − ∫ v du", example: "With u = x and dv = cos x dx, ∫ x cos x dx = x sin x − ∫ sin x dx = x sin x + cos x + C."),
        StudyConcept(name: "Integration by substitution", meaning: "Replace an inner expression with a variable to reverse the chain rule.", formula: "u = g(x), du = g′(x) dx", example: "Set u = x². Then ∫ 2x cos(x²) dx = ∫ cos u du = sin(x²) + C."),
        StudyConcept(name: "Mean", meaning: "The amount each value would have if the total were shared equally.", formula: "Mean = sum of values ÷ number of values", example: "(2 + 4 + 9) ÷ 3 = 5"),
        StudyConcept(name: "Median", meaning: "The middle value when sorted. For an even count, average the middle two.", example: "For 2, 4, 8, 10 the median is (4 + 8) ÷ 2 = 6."),
        StudyConcept(name: "Mode", meaning: "The value that occurs most often.", example: "In 2, 3, 3, 5 the mode is 3."),
        StudyConcept(name: "Range", meaning: "The distance between the smallest and largest values.", formula: "Range = maximum − minimum", example: "For 2, 3, 9 the range is 9 − 2 = 7."),
        StudyConcept(name: "Weighted mean", meaning: "An average where each value counts according to its weight.", formula: "Σ(wx) ÷ Σw", example: "70 at 40% and 80 at 60% give 0.4 × 70 + 0.6 × 80 = 76."),
        StudyConcept(name: "Percentage change", meaning: "How much a quantity has changed relative to its starting value.", formula: "(new − original) ÷ original × 100%", example: "From £80 to £100, the increase is 20 ÷ 80 × 100% = 25%."),
        StudyConcept(name: "Variance", meaning: "For a population, the average squared distance from the mean.", formula: "σ² = Σ(x − μ)² ÷ N", example: "For 2 and 6 the mean is 4. The variance is (4 + 4) ÷ 2 = 4."),
        StudyConcept(name: "Standard deviation", meaning: "A measure of spread around the mean, in the same units as the data.", formula: "Population σ = √(Σ(x − μ)² ÷ N)", example: "For the population 2 and 6, the variance is 4, so σ = √4 = 2."),
        StudyConcept(name: "Probability", meaning: "A measure of how likely an event is, from 0 to 1.", formula: "For equally likely outcomes, P(A) = favourable ÷ total", example: "Rolling an even number on a fair die has probability 3/6 = 0.5."),
        StudyConcept(name: "Expected value", meaning: "The long-run average of repeated trials under the same conditions.", formula: "E(X) = Σ x P(X = x) for discrete X", example: "A 20% chance of £10 and 80% chance of £0 give 0.2 × £10 = £2."),
        StudyConcept(name: "Gradient", meaning: "How much y changes per unit increase in x along a straight line.", formula: "m = (y₂ − y₁) ÷ (x₂ − x₁)", example: "From (1, 2) to (3, 8), the gradient is 6 ÷ 2 = 3."),
        StudyConcept(name: "Compound interest", meaning: "Interest earned on both the initial amount and accumulated interest.", formula: "Balance = principal × (1 + rate per period)ⁿ", example: "£100 after two years at 5% a year becomes £100 × 1.05² = £110.25.")
    ]
}

@MainActor
final class ConceptStore: ObservableObject {
    private let defaults: UserDefaults
    enum Subject: String { case maths = "Maths", coding = "Coding" }
    let subject: Subject
    var starters: [StudyConcept] { subject == .coding ? StudyConcept.coding : StudyConcept.maths }
    private var key: String { subject.rawValue + ".concepts.v1" }
    private var topicsKey: String { subject.rawValue + ".topics.v1" }
    private var selectionKey: String { subject.rawValue + ".selection.v1" }
    @Published private(set) var topics: [ConceptTopic] = [.unsorted] {
        didSet { topicsByID = Dictionary(uniqueKeysWithValues: topics.map { ($0.id, $0) }) }
    }
    @Published private(set) var concepts: [StudyConcept] = []
    private var topicsByID: [UUID?: ConceptTopic] = [nil: .unsorted]
    private var groupedConcepts: [UUID?: [StudyConcept]]?
    private(set) var loadError: String?
    @Published var draft: StudyConcept?
    @Published var message = ""

    init(_ subject: Subject = .maths, defaults: UserDefaults = .standard) {
        self.subject = subject
        self.defaults = defaults
        // An absent history is a new library. A damaged one must never be overwritten.
        if let value = defaults.object(forKey: key) {
            guard let data = value as? Data,
                  let saved = try? JSONDecoder().decode([StudyConcept].self, from: data),
                  Set(saved.map(\.id)).count == saved.count else {
                loadError = "Could not read your saved concepts. The original data is unchanged."
                return
            }
            concepts = saved
        }
        if let value = defaults.object(forKey: topicsKey) {
            guard let data = value as? Data,
                  let saved = try? JSONDecoder().decode([ConceptTopic].self, from: data),
                  Set(saved.map(\.id)).count == saved.count,
                  saved.contains(where: { $0.id == nil }) else {
                loadError = "Could not read your topics. Your concepts and topics are unchanged."
                return
            }
            topics = saved
        }
        // Keep orphaned cards accessible when a topic is missing.
        var recovered = concepts
        for i in recovered.indices {
            if topicsByID[recovered[i].topicID] == nil { recovered[i].topicID = nil }
            if let key = recovered[i].builtInAnimation, key != recovered[i].key {
                let title = recovered[i].key
                recovered[i].builtInAnimation = MathsScene.example(title) == nil ? nil : title
            }
        }
        if let rawID = defaults.string(forKey: selectionKey), let id = UUID(uuidString: rawID),
           let index = recovered.firstIndex(where: { $0.id == id }), index != 0 {
            let current = recovered.remove(at: index)
            recovered.insert(current, at: 0)
        }
        concepts = recovered
        if concepts.isEmpty { draft = StudyConcept() }
    }

    func topic(for item: StudyConcept) -> ConceptTopic {
        topicsByID[item.topicID] ?? .unsorted
    }

    func members(of topic: ConceptTopic) -> [StudyConcept] {
        // Editing a field invalidates the sidebar on each keystroke.
        if groupedConcepts == nil {
            groupedConcepts = Dictionary(grouping: concepts, by: \.topicID).mapValues {
                $0.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
        }
        return groupedConcepts?[topic.id] ?? []
    }

    private func saveTopics(_ updated: [ConceptTopic]) -> Bool {
        guard loadError == nil else { return false }
        guard let data = try? JSONEncoder().encode(updated) else { return false }
        defaults.set(data, forKey: topicsKey)
        guard defaults.data(forKey: topicsKey) == data else { return false }
        topics = updated
        return true
    }

    // Return an inline validation error so the name stays editable.
    func saveTopic(_ input: String, renaming id: UUID? = nil, assignCurrent: Bool = false) -> String? {
        let name = input.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty else { return "Enter a topic name." }
        guard !topics.contains(where: {
            ($0.id != id || id == nil) && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else { return "That topic already exists." }
        var updated = topics
        let target = id ?? UUID()
        if let id {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { return "Topic unavailable." }
            updated[index].name = name
        } else {
            updated.insert(ConceptTopic(id: target, name: name), at: 0)
        }
        guard saveTopics(updated) else { return "Could not save the topic." }
        if assignCurrent { assignTopic(target) }
        return nil
    }

    func toggleTopic(_ topic: ConceptTopic) {
        var updated = topics
        guard let i = updated.firstIndex(where: { $0.id == topic.id }) else { return }
        updated[i].collapsed.toggle()
        if !saveTopics(updated) { message = "Could not save the topic." }
    }

    func assignTopic(_ id: UUID?) {
        guard topics.contains(where: { $0.id == id }) else { return }
        if draft != nil {
            draft?.topicID = id
        } else if var item = concepts.first {
            item.topicID = id
            select(item)
        }
    }

    func removeTopic(_ id: UUID) {
        guard topics.contains(where: { $0.id == id }) else { return }
        var updated = concepts
        for i in updated.indices where updated[i].topicID == id { updated[i].topicID = nil }
        guard writeConcepts(updated) else { return }
        if draft?.topicID == id { draft?.topicID = nil }
        var remaining = topics.filter { $0.id != id }
        if let i = remaining.firstIndex(where: { $0.id == nil }) { remaining[i].collapsed = false }
        if !saveTopics(remaining) { message = "Could not remove the empty topic." }
    }

    func rename(_ name: String) {
        guard var item = draft else { return }
        let oldKey = item.key
        item.name = name
        let newKey = item.key
        if newKey != oldKey { item.builtInAnimation = nil }
        // Quick fill is for new drafts. Renaming a saved card must preserve its contents.
        if item.id != concepts.first?.id {
            let previous = starters.first { $0.key == oldKey }
            let next = starters.first { $0.key == newKey }
            if (item.language ?? "") == (previous?.language ?? "") { item.language = next?.language }
            for field in [\StudyConcept.meaning, \.formula, \.example] {
                if item[keyPath: field] == (previous?[keyPath: field] ?? "") {
                    item[keyPath: field] = next?[keyPath: field] ?? ""
                }
            }
        }
        draft = item
        message = ""
    }

    func save() {
        guard var item = draft else { return }
        if subject == .maths, !item.hasAnimation, MathsScene.example(item.key) != nil {
            item.builtInAnimation = item.key
        }
        _ = persist(item)
    }

    func saveAnimation(_ scene: MathsScene, for concept: StudyConcept, imported: Bool) -> String? {
        guard subject == .maths, scene.valid else { return "This animation cannot be saved." }
        // Saved Cards can replay a different concept while Maths has an open edit.
        if let draft, draft != concept { return "Finish the current Maths draft first." }
        var item = draft ?? concepts.first(where: { $0.id == concept.id }) ?? concept
        if item.key.isEmpty { item.name = scene.title }
        if imported {
            item.animation = scene
            item.builtInAnimation = nil
        } else {
            item.builtInAnimation = item.builtInAnimation ?? item.key
        }
        return persist(item) ? nil : message
    }

    private func persist(_ concept: StudyConcept) -> Bool {
        var item = concept
        guard !item.key.isEmpty else {
            message = "Enter a concept name first."
            return false
        }
        item.language = item.language?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !concepts.contains(where: {
            $0.id != item.id && $0.key == item.key && ($0.language ?? "").lowercased() == (item.language ?? "").lowercased()
        }) else {
            message = "Already saved. Use a different name or edit the saved concept."
            return false
        }
        item.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return select(item)
    }

    @discardableResult
    func select(_ item: StudyConcept) -> Bool {
        if let loadError {
            message = loadError
            return false
        }
        // Browsing an unchanged card must not re-encode every saved animation.
        if let index = concepts.firstIndex(where: { $0.id == item.id }), concepts[index] == item {
            if index != 0 {
                var reordered = concepts
                reordered.remove(at: index)
                reordered.insert(item, at: 0)
                defaults.set(item.id.uuidString, forKey: selectionKey)
                concepts = reordered
            }
        } else {
            guard writeConcepts([item] + concepts.filter { $0.id != item.id }) else { return false }
        }
        draft = nil
        message = ""
        let group = topic(for: item)
        if group.collapsed { toggleTopic(group) }
        return true
    }

    private func writeConcepts(_ updated: [StudyConcept]) -> Bool {
        if let loadError {
            message = loadError
            return false
        }
        guard let data = try? JSONEncoder().encode(updated) else {
            message = "Could not encode this concept."
            return false
        }
        defaults.set(data, forKey: key)
        guard defaults.data(forKey: key) == data else {
            message = "Could not save this concept. Try again."
            return false
        }
        if let current = updated.first { defaults.set(current.id.uuidString, forKey: selectionKey) }
        groupedConcepts = nil
        concepts = updated
        return true
    }
}

extension StudyConcept {
    static let coding = [
        StudyConcept(name: "Variable", meaning: "A name that refers to a value. Change the price and run the calculation again.", example: "price = 12\nprint(price * 3)  # 36", language: "Python"),
        StudyConcept(name: "For loop", meaning: "Repeat a block of code once for each item in a sequence.", example: "for x in [1, 2, 3]:\n    print(x ** 2)  # 1, then 4, then 9", language: "Python"),
        StudyConcept(name: "Function", meaning: "Give a calculation a name and reuse it with different inputs.", example: "def square(x):\n    return x ** 2\n\nprint(square(5))  # 25", language: "Python"),
        StudyConcept(name: "If statement", meaning: "Run a block only when its condition is true.", example: "score = 72\nif score >= 70:\n    print('First')", language: "Python"),
        StudyConcept(name: "List", meaning: "Keep values in order. The first item has index zero.", example: "prices = [8, 12, 15]\nprint(prices[0])  # 8", language: "Python"),
        StudyConcept(name: "Dictionary", meaning: "Look up a value by its key.", example: "sales = {'Mon': 30, 'Tue': 45}\nprint(sales['Tue'])  # 45", language: "Python"),
        StudyConcept(name: "List comprehension", meaning: "Build a new list by applying an expression to each item.", example: "squares = [x ** 2 for x in range(4)]\nprint(squares)  # [0, 1, 4, 9]", language: "Python"),
        StudyConcept(name: "Numerical derivative", meaning: "Estimate the slope of x² at 3 by comparing nearby values on either side.", example: "x, h = 3, 0.001\nslope = ((x + h)**2 - (x - h)**2) / (2 * h)\nprint(round(slope, 3))  # 6.0", language: "Python"),
        StudyConcept(name: "SELECT", meaning: "Choose which columns a query returns from a table.", example: "SELECT name, price\nFROM products;", language: "SQL"),
        StudyConcept(name: "WHERE", meaning: "Keep rows that satisfy a condition.", example: "SELECT name FROM products\nWHERE price < 20;", language: "SQL"),
        StudyConcept(name: "GROUP BY", meaning: "Calculate a separate total for each group of rows.", example: "SELECT region, SUM(amount) AS sales\nFROM orders\nGROUP BY region;", language: "SQL"),
        StudyConcept(name: "Arrow function", meaning: "Define a function using an arrow. A single expression returns its value automatically.", example: "const double = x => x * 2;\nconsole.log(double(4)); // 8", language: "JavaScript"),
        StudyConcept(name: "Array map", meaning: "Transform each element and collect the results in a new array.", example: "const prices = [10, 20];\nconsole.log(prices.map(x => x * 2)); // [20, 40]", language: "JavaScript")
    ]
}
