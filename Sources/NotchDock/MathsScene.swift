import Foundation

// Each frame has the same line and point layout, so playback can interpolate safely.
struct MathsScene: Codable, Equatable {
    struct Frame: Codable, Equatable {
        let label: String
        let lines: [[[Double]]]
        let dots: [[Double]]
    }
    let title: String
    let explanation: String
    let bounds: [Double]
    let frames: [Frame]

    enum ImportError: Error { case invalid }

    static func playback(for item: StudyConcept) throws -> Self? {
        // Stored JSON is decoded with the concept, bypassing the clipboard parser.
        if let scene = item.animation {
            guard scene.valid else { throw ImportError.invalid }
            return scene
        }
        return example(item.builtInAnimation ?? item.key)
    }

    static func parse(_ text: String) throws -> Self {
        guard text.utf8.count <= 262144 else { throw ImportError.invalid }
        var json = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if json.hasPrefix("```"), json.hasSuffix("```") {
            json = json.split(separator: "\n").dropFirst().dropLast().joined(separator: "\n")
        }
        let scene = try JSONDecoder().decode(Self.self, from: Data(json.utf8))
        guard scene.valid else { throw ImportError.invalid }
        return scene
    }

    var valid: Bool {
        func number(_ value: Double) -> Bool { value.isFinite && abs(value) <= 10000 }
        func point(_ pair: [Double]) -> Bool { pair.count == 2 && pair.allSatisfy(number) }
        guard bounds.count == 4, bounds.allSatisfy(number),
              bounds[1] - bounds[0] >= 0.01, bounds[3] - bounds[2] >= 0.01,
              (1...60).contains(title.count), explanation.count <= 240,
              (2...120).contains(frames.count), let first = frames.first,
              first.lines.count <= 5, first.dots.count <= 12,
              !first.lines.isEmpty || !first.dots.isEmpty else { return false }
        return frames.allSatisfy { frame in
            frame.label.count <= 100 && frame.dots.count == first.dots.count &&
            frame.dots.allSatisfy(point) && frame.lines.map(\.count) == first.lines.map(\.count) &&
            frame.lines.allSatisfy { (2...200).contains($0.count) && $0.allSatisfy(point) }
        }
    }

    static func prompt(for item: StudyConcept) -> String {
        """
        Create a short, mathematically accurate 2D animation teaching the concept below in NotchDock. Return only valid compact JSON, no code or commentary. Use this schema (example shows a point moving along y=x):
        {"title":"Moving point","explanation":"The dot follows the blue line.","bounds":[-1,3,-1,3],"frames":[{"label":"Start","lines":[[[0,0],[2,2]]],"dots":[[0,0]]},{"label":"End","lines":[[[0,0],[2,2]]],"dots":[[2,2]]}]}
        Bounds are [xmin,xmax,ymin,ymax]. Keep coordinates within ±10000, each axis span at least 0.01. Use 2 to 20 frames. Every frame must repeat all geometry with identical counts of lines, vertices per line and dots. Up to 5 polylines (2 to 200 [x,y] points each, blue, amber, green, pink, purple) and 12 amber dots. Make something move. Coordinates interpolate linearly. Labels show at the nearest keyframe, so label them as milestones. Keep title under 60 characters, explanation under 200, labels under 80, total under 256 KB. Use only numbers for coordinates. Check the maths before replying.
        Concept: \(item.name)
        Meaning: \(item.meaning)
        Formula: \(item.formula)
        Example: \(item.example)
        """
    }

    static func example(_ key: String) -> Self? {
        switch key {
        case "second derivative":
            let curve = (0...80).map { i -> [Double] in
                let x = Double(i)/20 - 2
                return [x, x*x*x]
            }
            let frames = (0...60).map { i -> Frame in
                let x = Double(i)/20 - 1.5
                let tangent = [x-0.6, x+0.6].map { [$0, x*x*x + 3*x*x*($0-x)] }
                let label = String(format: "x = %.2f    f″(x) = %.2f", x, 6*x)
                return Frame(label: label, lines: [curve,tangent], dots: [[x,x*x*x]])
            }
            return Self(title: "f(x) = x³   ·   f″(x) = 6x", explanation: "Watch the amber tangent. Its slope decreases to the left of zero and increases to the right. At zero, the curve changes concavity.", bounds: [-2.1,2.1,-9,9], frames: frames)
        case "derivative", "derivatives", "differentiation", "tangent", "chain rule", "power rule":
            let chain = key == "chain rule"
            let power = key == "power rule"
            let formula = chain ? "(3x + 1)²" : power ? "4x³" : "x²"
            func f(_ x: Double) -> Double { chain ? pow(3*x+1, 2) : power ? 4*x*x*x : x*x }
            func slope(_ x: Double) -> Double { chain ? 18*x+6 : power ? 12*x*x : 2*x }
            let radius = chain || power ? 1.0 : 3.0
            let range = chain ? [-1.2,1.2,-2,19] : power ? [-1.2,1.2,-6,6] : [-3.5,3.5,-2,11]
            let curve = (0...100).map { i -> [Double] in
                let x = range[0] + Double(i) / 100 * (range[1] - range[0])
                return [x, f(x)]
            }
            let frames = (0...60).map { i -> Frame in
                let x = radius * (Double(i) / 30 - 1)
                let line = [x-radius*0.5, x+radius*0.5].map { [$0, f(x) + slope(x)*($0-x)] }
                return Frame(label: String(format: "x = %.2f     slope = %.2f", x, slope(x)), lines: [curve,line], dots: [[x,f(x)]])
            }
            return Self(title: "f(x) = " + formula, explanation: "The amber line is tangent to the blue curve. Its slope gives the derivative at the moving point.", bounds: range, frames: frames)
        case "integral", "integrals", "integration", "definite integral":
            let curve = (0...80).map { i -> [Double] in
                let x = Double(i)/40
                return [x, 3*x*x]
            }
            let frames = (0...40).map { i -> Frame in
                let x = Double(i)/20
                var area = [[0.0,0.0]]
                for j in 0...40 {
                    let t = x * Double(j)/40
                    area.append([t,3*t*t])
                }
                area.append([x,0])
                area.append([0,0])
                return Frame(label: String(format: "b = %.2f     area = %.3f", x,x*x*x), lines: [curve,area], dots: [[x,3*x*x]])
            }
            return Self(title: "∫₀ᵇ 3x² dx = b³", explanation: "Move the upper bound b. The area grows faster as the curve rises. At b = 2 the area is 8.", bounds: [-0.25,2.25,-1,14], frames: frames)
        case "limit", "limits", "continuity":
            let continuous = key == "continuity"
            let frames = (0...40).map { i -> Frame in
                let h = 1.8 * pow(0.005, Double(i)/40)
                let centre = continuous ? 3.0 : 2.0
                let dots = [centre-h,centre+h].map { [$0, continuous ? $0*$0 : $0+2] }
                let curve = (0...60).map { j -> [Double] in
                    let x = Double(j)/(continuous ? 12 : 15)
                    return [x, continuous ? x*x : x+2]
                }
                let lines = continuous ? [curve] : [[[0,2],[1.97,3.97]],[[2.03,4.03],[4,6]]]
                return Frame(label: String(format: "y ≈ %.3f  and  %.3f",dots[0][1],dots[1][1]), lines: lines, dots: dots)
            }
            return Self(title: continuous ? "x² as x → 3" : "(x² − 4)/(x − 2)", explanation: continuous ? "Both sides approach 9, which equals f(3). The curve is continuous here." : "Both sides approach 4 as x approaches 2. At exactly 2, the original fraction is undefined.", bounds: [-0.3,continuous ? 5.3 : 4.3,-0.5,continuous ? 26 : 7], frames: frames)
        default: return lesson(key)
        }
    }
}
