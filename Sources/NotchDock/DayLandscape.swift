import SwiftUI

/// A small local illustration. Palette changes with the Mac's clock.
struct DayLandscape: View {
    let date: Date

    var body: some View {
        let hour = Calendar.current.component(.hour, from: date)
        let night = hour < 6 || hour >= 21
        let dusk = hour < 9 || hour >= 17
        let top = night ? Color(red: 0.06, green: 0.08, blue: 0.22) :
            dusk ? Color(red: 0.20, green: 0.16, blue: 0.37) : Color(red: 0.03, green: 0.23, blue: 0.41)
        let horizon = night ? Color(red: 0.35, green: 0.47, blue: 0.83) :
            dusk ? Color(red: 1, green: 0.59, blue: 0.38) : Color(red: 0.48, green: 0.85, blue: 0.94)
        Canvas { context, size in
            let w = size.width, h = size.height
            let orb = CGPoint(x: w * 0.8, y: h * (night ? 0.31 : dusk ? 0.51 : 0.35))
            let light: Color = night ? .white : Color(red: 1, green: 0.95, blue: 0.76)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [light.opacity(0.42), .clear]), center: orb, startRadius: 4, endRadius: 49))
            if night {
                for i in 0..<41 {
                    let x = CGFloat((i * 73) % 101) / 101
                    let y = CGFloat((i * i * 19 + 9) % 97) / 155
                    let r: CGFloat = i % 4 == 0 ? 1.6 : 0.9
                    context.fill(Path(ellipseIn: CGRect(x: x*w, y: y*h, width: r, height: r)), with: .color(.white.opacity(0.7)))
                }
            }
            context.fill(Path(ellipseIn: CGRect(x: orb.x-13, y: orb.y-13, width: 26, height: 26)), with: .color(light))
            for layer in 0..<4 {
                var ridge = Path()
                ridge.move(to: CGPoint(x: 0, y: h))
                for i in 0...120 {
                    let t = Double(i) / 120
                    let z = Double(layer)
                    let wave = 0.097 * sin(7*t + 2*z) + 0.043 * cos(14*t + 4*z)
                    let texture = 0.012 * sin(53*t + z) + 0.008 * cos(112*t)
                    let y = 0.59 + 0.105*z + wave + texture
                    ridge.addLine(to: CGPoint(x: w*t, y: h*y))
                }
                ridge.addLine(to: CGPoint(x: w, y: h))
                ridge.closeSubpath()
                context.fill(ridge, with: .color(Color(red: 0.025, green: 0.06, blue: 0.15).opacity(0.27 + Double(layer)*0.18)))
            }
        }
        .background(LinearGradient(colors: [top, horizon], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
    }
}
