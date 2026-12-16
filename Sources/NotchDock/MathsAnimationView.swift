import SwiftUI

struct MathsAnimationView: View {
    let item: StudyConcept
    let editing: Bool
    let close: () -> Void
    let save: (MathsScene, Bool) -> String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scene: MathsScene?
    @State private var preview = false
    @State private var playbackStart: ContinuousClock.Instant?
    private var playing: Bool {
        get { playbackStart != nil }
        nonmutating set { playbackStart = newValue ? .now : nil }
    }
    @State private var progress = 0.0
    @State private var notice = ""

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button(action: close) { Label("Back", systemImage: "chevron.left").drawerPill(.compact) }
                    Text(item.name.isEmpty ? "Maths" : item.name).font(.drawerHeading).lineLimit(1)
                    Spacer()
                    if preview {
                        Text("Preview").font(.drawerCaption).foregroundStyle(.orange)
                    } else if scene != nil && item.hasAnimation && !editing {
                        Label("Saved", systemImage: "checkmark.circle.fill").font(.drawerLabel).foregroundStyle(.mint)
                    }
                }
                if let scene {
                    plot(scene)
                    HStack {
                        Button {
                            if progress >= 1 { progress = 0 }
                            playing.toggle()
                        } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill").drawerIcon()
                        }.accessibilityLabel(playing ? "Pause" : "Play")
                        Slider(value: Binding(get: { progress }, set: { playing = false; progress = $0 }), in: 0...1)
                            .tint(.cyan).accessibilityLabel("Animation position")
                        Button { playing = false; progress = 0 } label: {
                            Image(systemName: "arrow.counterclockwise").drawerIcon()
                        }.accessibilityLabel("Reset")
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "chart.xyaxis.line").font(.system(size: 32)).foregroundStyle(.cyan)
                        Text("Create a custom animation").font(.drawerHeading)
                        Text("Copy the prompt into Codex or Claude. Copy its JSON reply, then choose Paste animation.")
                            .font(.drawerBody).multilineTextAlignment(.center).frame(maxWidth: 285)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            Divider().background(.white.opacity(0.15))
            VStack(alignment: .leading, spacing: 8) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        if let scene {
                            Text(scene.title).font(.drawerTitle)
                            let index = Int((progress * Double(scene.frames.count - 1)).rounded())
                            Text(scene.frames[index].label).font(.drawerLabel).monospacedDigit().foregroundStyle(.orange)
                            Text(scene.explanation).font(.drawerBody).lineSpacing(2)
                        } else {
                            Text("Agent import").font(.drawerHeading)
                            Text("The prompt includes this concept’s title, meaning, formula and example. You choose where to share it.")
                                .font(.drawerBody)
                        }
                        if !notice.isEmpty { Text(notice).font(.drawerCaption).foregroundStyle(.cyan) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                if let scene, preview || !item.hasAnimation || editing {
                    Button {
                        if let error = save(scene, preview || item.animation != nil) {
                            notice = error
                        } else {
                            preview = false
                            notice = ""
                        }
                    } label: {
                        Text(editing ? "Save concept & animation" : item.hasAnimation ? "Replace animation" : "Save animation")
                            .drawerPill().foregroundStyle(.black).background(.cyan, in: Capsule())
                    }
                }
                HStack(spacing: 4) {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(MathsScene.prompt(for: item), forType: .string)
                        notice = "Prompt copied. Paste it into your agent chat."
                    } label: { Text("Copy prompt").drawerPill(.compact).background(.white.opacity(0.1), in: Capsule()) }
                    Button {
                        do {
                            scene = try MathsScene.parse(NSPasteboard.general.string(forType: .string) ?? "")
                            preview = true
                            progress = 0
                            playing = !reduceMotion
                            notice = "Save to keep this animation with the concept."
                        } catch {
                            notice = "Invalid animation. Copy the complete JSON reply, up to 256 KB, with matching frame layouts."
                        }
                    } label: { Text("Paste animation").drawerPill(.compact).background(.cyan.opacity(0.18), in: Capsule()) }
                }
            }.frame(width: 240)
        }
        .onAppear {
            do {
                scene = try MathsScene.playback(for: item)
            } catch {
                scene = nil
                notice = "The saved animation is damaged. Paste a valid animation to replace it."
            }
            playing = scene != nil && !reduceMotion
        }
        // A second paste during playback starts a new timeline even if play stays on.
        .task(id: playbackStart) {
            guard let start = playbackStart else { return }
            let initial = progress
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                guard playbackStart == start else { return }
                progress = min(1, initial + start.duration(to: .now) / .seconds(8))
                if progress >= 1 { playing = false; return }
            }
        }
    }

    private func plot(_ scene: MathsScene) -> some View {
        Canvas { context, size in
            let b = scene.bounds
            let px = (size.width - 36) / (b[1] - b[0])
            let py = (size.height - 30) / (b[3] - b[2])
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: 24 + (x-b[0])*px, y: size.height-18-(y-b[2])*py)
            }
            func grid(_ low: Double, _ high: Double, vertical: Bool) {
                let raw = (high - low) / (vertical ? 7 : 5)
                let unit = pow(10.0, floor(log10(raw)))
                let step = ([1.0,2,5,10].first { $0 * unit >= raw } ?? 10) * unit
                for index in Int(ceil(low/step))...Int(floor(high/step)) {
                    let v = Double(index)*step
                    let start = vertical ? point(v,b[2]) : point(b[0],v)
                    let end = vertical ? point(v,b[3]) : point(b[1],v)
                    var line = Path()
                    line.move(to: start)
                    line.addLine(to: end)
                    context.stroke(line, with: .color(.white.opacity(index == 0 ? 0.35 : 0.09)), lineWidth: 1)
                    let label = Text(String(format: "%.3g", v)).font(.system(size: 9)).foregroundColor(.white.opacity(0.65))
                    context.draw(label, at: vertical ? CGPoint(x: start.x,y: start.y+9) : CGPoint(x: 12,y: start.y))
                }
            }
            grid(b[0],b[1],vertical: true)
            grid(b[2],b[3],vertical: false)
            let position = progress * Double(scene.frames.count-1)
            let i = min(Int(position),scene.frames.count-2)
            let a = scene.frames[i], z = scene.frames[i+1]
            let t = position - Double(i)
            func blend(_ p: [Double], _ q: [Double]) -> CGPoint {
                point(p[0]+(q[0]-p[0])*t,p[1]+(q[1]-p[1])*t)
            }
            let colours: [Color] = [.cyan,.orange,.mint,.pink,.purple]
            for k in a.lines.indices {
                var path = Path()
                for j in a.lines[k].indices {
                    let p = blend(a.lines[k][j],z.lines[k][j])
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                if a.lines[k].first == a.lines[k].last && z.lines[k].first == z.lines[k].last {
                    context.fill(path, with: .color(colours[k].opacity(0.18)))
                }
                context.stroke(path, with: .color(colours[k]), lineWidth: 2)
            }
            for k in a.dots.indices {
                let p = blend(a.dots[k],z.dots[k])
                let circle = Path(ellipseIn: CGRect(x: p.x-4,y: p.y-4,width: 8,height: 8))
                context.fill(circle, with: .color(.orange))
                context.stroke(circle, with: .color(.white), lineWidth: 1.5)
            }
        }
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
