import Foundation

extension MathsScene {
    private typealias Line = [[Double]]

    private static func animate(_ title: String, _ description: String, _ bounds: [Double],
                                _ frame: (Double) -> Frame) -> Self {
        Self(title: title, explanation: description, bounds: bounds,
             frames: (0...60).map { frame(Double($0)/60) })
    }

    private static func curve(_ a: Double, _ b: Double, _ f: (Double) -> Double) -> Line {
        (0...48).map { i in
            let x = a + (b-a)*Double(i)/48
            return [x, f(x)]
        }
    }

    private static func box(_ left: Double, _ right: Double, _ height: Double) -> Line {
        [[left,0],[left,height],[right,height],[right,0],[left,0]]
    }

    private static func tangent(_ title: String, _ explanation: String, _ bounds: [Double],
                                _ f: (Double) -> Double, _ slope: (Double) -> Double) -> Self {
        let graph = curve(bounds[0], bounds[1], f)
        let width = bounds[1] - bounds[0]
        return animate(title, explanation, bounds) { t in
            let x = bounds[0] + width * (0.12 + 0.76*t)
            let m = slope(x)
            let line = [-0.12, 0.12].map { [x + $0*width, f(x) + m * $0*width] }
            return Frame(label: String(format: "x = %.2f    slope = %.2f", x, m),
                         lines: [graph, line], dots: [[x, f(x)]])
        }
    }

    static func lesson(_ key: String) -> Self? {
        switch key {
        case "product rule":
            return tangent("f(x) = x² sin x", "Both factors change. The amber slope adds their contributions, 2x sin x + x² cos x. Watch it turn negative before x reaches π.",
                           [0,3.3,-2.5,5.5], { $0*$0*sin($0) }, { 2*$0*sin($0) + $0*$0*cos($0) })
        case "quotient rule":
            return tangent("f(x) = x/(x + 1)", "The numerator of the derivative simplifies to (x + 1) − x = 1. The slope 1/(x + 1)² stays positive but shrinks as x grows.",
                           [-0.5,4.5,-1.2,1.3], { $0/($0+1) }, { 1/pow($0+1,2) })
        case "partial derivative":
            return tangent("f(x, 1) = x² + 1", "Hold y at 1 in x²y + y³. The blue curve shows this slice. The amber slope is ∂f/∂x = 2xy, which here equals 2x.",
                           [-2.5,2.5,-0.5,8], { $0*$0+1 }, { 2*$0 })
        case "indefinite integral":
            let base = curve(-1.2,1.2) { 2*$0*$0*$0 }
            return animate("∫ 6x² dx = 2x³ + C", "Changing C shifts the amber curve vertically. At x = 0.5 both curves always have slope 1.5, because the derivative of a constant is zero.", [-1.3,1.3,-6,6]) { t in
                let c = 4*t-2
                let shifted = base.map { [$0[0],$0[1]+c] }
                let line: Line = [[0,-0.5],[1,1]]
                return Frame(label: String(format: "C = %+.2f    slope = 1.5",c),
                             lines: [base,shifted,line,line.map { [$0[0],$0[1]+c] }], dots: [[0.5,0.25],[0.5,0.25+c]])
            }
        case "integration by parts":
            let product = curve(0,.pi) { $0*sin($0) }
            let integral = curve(0,.pi) { $0*sin($0)+cos($0)-1 }
            return animate("∫₀ᵇ x cos x dx", "Start at the blue product b sin b. Subtract the amber distance 1 − cos b, the integral of sin x. The green result is the signed area under x cos x from 0 to b.", [-0.2,3.4,-2.4,2.4]) { t in
                let x = Double.pi*t
                let u = x*sin(x), v = 1-cos(x)
                return Frame(label: String(format: "%.2f − %.2f = %.2f",u,v,u-v),
                             lines: [product,[[x,u],[x,u-v]],integral], dots: [[x,u],[x,u-v]])
            }
        case "integration by substitution":
            return animate("u = x²    ·    du = 2x dx", "Blue traces 2x cos(x²) up to x. Green traces cos u up to u = x². Both shaded areas equal sin(x²), even though the upper bounds move at different speeds.", [-0.1,1.7,-0.1,1.5]) { t in
                let x = 1.25*t, u = x*x
                let a = [[0.0,0.0]] + curve(0,x) { 2*$0*cos($0*$0) } + [[x,0],[0,0]]
                let b = [[0.0,0.0]] + curve(0,u) { cos($0) } + [[u,0],[0,0]]
                return Frame(label: String(format: "x %.2f    u %.2f    area %.3f", x,u,sin(u)),
                             lines: [a,[[0,0],[u,0]],b], dots: [[x,2*x*cos(u)],[u,cos(u)]])
            }
        case "gradient":
            return animate("Gradient = rise ÷ run", "Start at (1, 2). Moving 2 units right and 6 units up takes you to (3, 8). Every step along the blue line has the same gradient of 3.", [0,4,0,10]) { t in
                let x = 1+2*t, y = 2+6*t
                return Frame(label: t == 0 ? "Start at (1, 2)" : String(format: "%.2f ÷ %.2f = 3",6*t,2*t),
                             lines: [[[0,-1],[4,11]],[[1,2],[x,2],[x,y]]], dots: [[1,2],[x,y]])
            }
        default: return statistics(key)
        }
    }

    private static func statistics(_ key: String) -> Self? {
        switch key {
        case "mean":
            return animate("Share 15 equally", "The bars start at 2, 4 and 9. Move 4 units from the tallest bar to the other two. The total stays at 15, so all three finish at 15 ÷ 3 = 5.", [0,4,-0.5,10]) { t in
                let a = 2+3*t, b = 4+t, c = 9-4*t
                return Frame(label: String(format: "%.2f + %.2f + %.2f ≈ 15",a,b,c),
                             lines: [box(0.65,1.35,a),box(1.65,2.35,b),box(2.65,3.35,c),[[0,5],[4,5]]], dots: [])
            }
        case "median":
            return animate("Middle of 2, 4, 8, 10", "Set aside the outer values 2 and 10. The two middle values are 4 and 8. Follow the amber dots to their midpoint, (4 + 8) ÷ 2 = 6.", [0,12,-0.4,2]) { t in
                let a = 4+2*t, b = 8-2*t
                let bars = ([2,4,8,10] as [Double]).map { [[$0,0.0],[$0,($0 == 2 || $0 == 10) ? 0.4 : 1.0]] }
                return Frame(label: String(format: "Distance to midpoint  %.2f",2*(1-t)), lines: bars + [[[a,1],[b,1]]], dots: [[a,1],[b,1]])
            }
        case "mode":
            return animate("Count 2, 3, 3, 5", "Each occurrence adds one unit to its bar. The bar at 3 reaches two, while 2 and 5 appear once each. The most frequent value is 3.", [1,6,-0.2,2.4]) { t in
                let n = 4*t
                let a = min(1,n), b = min(2,max(0,n-1)), c = max(0,n-3)
                let labels = ["Count the first 2","One 2, now count 3","Another 3","Finally, count 5","Mode = 3"]
                return Frame(label: labels[Int(n)], lines: [box(1.7,2.3,a),box(2.7,3.3,b),box(4.7,5.3,c)], dots: [])
            }
        case "range":
            return animate("From 2 to 9", "The blue ticks mark 2, 3 and 9. Measure from the smallest value to the largest. The middle value has no effect on the range.", [0,10,-0.5,1.5]) { t in
                let x = 2+7*t
                return Frame(label: String(format: "%.2f − 2 = %.2f",x,x-2),
                             lines: [[[2,0],[2,0.5],[2,0],[3,0],[3,0.5],[3,0],[9,0],[9,0.5]],[[2,0.5],[x,0.5]]],dots:[[2,0.5],[x,0.5]])
            }
        case "weighted mean":
            return animate("Weighting 70 and 80", "Start with all the weight on 70. As the weight on 80 rises to 60%, the amber point moves towards 80. The final mark is 0.4 × 70 + 0.6 × 80 = 76.", [68,82,-0.1,1.2]) { t in
                let w = 0.6*t, x = 70+10*w
                return Frame(label: String(format: "%.0f%% / %.0f%%    mean %.1f",100*(1-w),100*w,x),
                             lines: [box(69.7,70.3,1-w),[[70,0],[80,0]],box(79.7,80.3,w)],dots:[[x,0]])
            }
        case "variance", "standard deviation":
            let variance = key == "variance"
            let title = variance ? "σ² = average squared distance" : "σ = √variance"
            let explanation = variance
                ? "The mean stays at 4. The two points move out to 2 and 6. Each shaded rectangle has width and height 2, so the average squared distance is (4 + 4) ÷ 2 = 4."
                : "The two values spread out equally around 4. The amber segments show the distance to the mean. At 2 and 6 the variance is 4, so the standard deviation is √4 = 2."
            return animate(title, explanation, [0,8,-0.4,3]) { t in
                let d = 2*t
                let left = 4-d, right = 4+d
                let guides: Line = [[4,0],[4,2.6]]
                let lines = variance ? [box(left,4,d),guides,box(4,right,d)] :
                    [guides,[[left,0],[left,1],[right,1],[right,0]],[[left,1.3],[left,0],[right,0],[right,1.3]]]
                let label = variance ? String(format: "distance %.2f    σ² ≈ %.3f",d,d*d) : String(format: "σ = √%.3f ≈ %.2f",d*d,d)
                return Frame(label: label, lines: lines, dots: [[left,0],[right,0]])
            }
        case "percentage change":
            return animate("From £80 to £100", "The blue bar stays at the original price. Divide the increase above the green line by £80. At £100, the £20 increase is one quarter of £80.", [0,3,0,110]) { t in
                let price = 80+20*t
                return Frame(label: String(format: "£%.2f    +%.1f%%",price,25*t),
                             lines: [box(0.55,1.45,80),box(1.55,2.45,price),[[0,80],[3,80]]], dots: [[2,price]])
            }
        case "probability":
            return animate("Even numbers on a fair die", "The six dots are equally likely outcomes. The bars pick out 2, 4 and 6. Each contributes 1/6, so the probability of an even number is 3/6 = 0.5.", [0,7,-0.25,1.4]) { t in
                let faces = [2.0,4,6]
                let bars = faces.map { x in box(x-0.32,x+0.32,min(1,max(0,3.6*t-x/2+1))) }
                let n = min(3,Int(3.6*t))
                return Frame(label: n == 3 ? "3/6 = 0.5" : "Even faces highlighted  \(n) of 3", lines: bars, dots: (1...6).map { [Double($0),0] })
            }
        case "expected value":
            return animate("A 20% chance of £10", "Five equally likely outcomes represent the payout. Four pay £0 and one pays £10. Spread the total across all five to see the expected value of £2 per trial.", [0,6,-0.5,11]) { t in
                let bars = (1...5).map { n in box(Double(n)-0.38,Double(n)+0.38,n == 5 ? 10-8*t : 2*t) }
                return Frame(label: String(format: "£%.2f × 4 + £%.2f ≈ £10",2*t,10-8*t),lines: bars,dots: [])
            }
        case "compound interest":
            return animate("£100 at 5% a year", "Follow the balance for two years. Year one adds £5. Year two adds £5.25 because the first £5 also earns interest. The green line shows simple interest.", [-0.1,2.2,99,112]) { t in
                let years = 2*t, balance = 100*pow(1.05,years)
                let line = curve(0,years) { 100*pow(1.05,$0) }
                return Frame(label: String(format: "%.2f years    £%.2f",years,balance),
                             lines: [line,[[years,99],[years,balance]],[[0,100],[2,110]]],dots:[[years,balance]])
            }
        default: return nil
        }
    }
}
