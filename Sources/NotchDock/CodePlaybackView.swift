import SwiftUI

struct CodePlaybackView: View {
    let item: StudyConcept
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var steps: [CodeStep] = []
    @State private var index = 0
    @State private var playing = false
    @State private var loading = true
    @State private var message = ""
    @Namespace private var marker
    private let accent = NotchModule.coding.tint
    private let mono = Font.system(size: 12, weight: .medium, design: .monospaced)
    private var lines: [String] {
        guard item.example.utf8.count <= CodeWalkthrough.traceSourceLimit else { return [] }
        return item.example.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
    }
    private var guided: Bool { CodeWalkthrough.starter(item) != nil }
    private var step: CodeStep? { steps.indices.contains(index) ? steps[index] : nil }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: close) { Label("Back", systemImage: "chevron.left").drawerPill(.compact) }
                Text(item.name.isEmpty ? "Python trace" : item.name).font(.drawerHeading).lineLimit(1)
                Text(guided ? "Walkthrough" : "Python trace").font(.drawerCaption).foregroundStyle(accent)
                Spacer()
                if let step {
                    Text("Line \(step.line)   ·   Step \(index + 1) of \(steps.count)")
                        .font(.drawerLabel).monospacedDigit().foregroundStyle(accent)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                source
                if let step {
                    details(step).frame(width: 264)
                } else {
                    VStack {
                        if loading { ProgressView().controlSize(.small) }
                        Text(loading ? "Tracing Python…" : message.isEmpty ? "No executable lines." : message)
                            .font(.drawerBody).textSelection(.enabled)
                    }.frame(width: 264).frame(maxHeight: .infinity)
                }
            }.frame(maxHeight: .infinity)
            if steps.count > 1 { controls }
        }
        .task {
            if let key = CodeWalkthrough.starter(item) {
                steps = CodeWalkthrough.lesson(key)
            } else if CodeWalkthrough.language(item) == "python" {
                let trace = await CodeWalkthrough.tracePython(item.example)
                guard !Task.isCancelled else { return }
                steps = trace.steps
                message = trace.message
            }
            loading = false
            playing = !reduceMotion && steps.count > 1
        }
        .task(id: playing) {
            while playing && index + 1 < steps.count {
                do { try await Task.sleep(for: .seconds(2.4)) } catch { return }
                guard playing, index + 1 < steps.count else { return }
                index += 1
                if index == steps.count - 1 { playing = false }
            }
        }
    }

    private var source: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { offset, line in
                        let active = step?.line == offset + 1
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text("\(offset+1)").font(.drawerCaption).monospacedDigit()
                                .frame(width: 26, alignment: .trailing)
                                .foregroundStyle(active ? accent : .white.opacity(0.45))
                            Text(verbatim: line.isEmpty ? " " : line)
                                .font(mono).foregroundStyle(active ? .white : .white.opacity(0.68))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 6).padding(.trailing, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 6).fill(accent.opacity(0.15))
                                    .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 3) }
                                    .matchedGeometryEffect(id: "line", in: marker)
                            }
                        }
                        .id(offset+1)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: step?.line)
                .padding(6)
            }
            .onChange(of: step?.line) { _, line in
                if let line { reader.scrollTo(line, anchor: .center) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
    }

    private func details(_ step: CodeStep) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(step.note).font(.drawerBody).lineSpacing(2)
                if !step.values.isEmpty {
                    Text(guided ? "WORKING" : "LOCAL VALUES").font(.drawerEyebrow).tracking(0.7).foregroundStyle(accent)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) { values(step) }.fixedSize()
                        VStack(alignment: .leading, spacing: 4) { values(step) }
                    }
                }
                Text("OUTPUT").font(.drawerEyebrow).tracking(0.7).foregroundStyle(.cyan)
                Text(verbatim: step.output.isEmpty ? "No output yet" : step.output)
                    .font(mono).foregroundStyle(step.output.isEmpty ? .white.opacity(0.48) : .white)
                    .textSelection(.enabled).padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 7))
                if !message.isEmpty { Text(message).font(.drawerCaption).foregroundStyle(.orange) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(index)
            .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 5)))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: index)
    }

    private func values(_ step: CodeStep) -> some View {
        ForEach(Array(step.values.enumerated()), id: \.offset) { _, value in
            Text(verbatim: value).font(mono).foregroundStyle(accent)
                .padding(.horizontal, 7).padding(.vertical, 5)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button { playing = false; index = 0 } label: {
                Image(systemName: "arrow.counterclockwise").drawerIcon()
            }.accessibilityLabel("Restart")
            Button { playing = false; index = max(0,index-1) } label: {
                Image(systemName: "backward.end.fill").drawerIcon()
            }.disabled(index == 0).accessibilityLabel("Previous step")
            Button {
                if index == steps.count-1 { index = 0 }
                playing.toggle()
            } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .drawerIcon().foregroundStyle(.black).background(accent, in: Circle())
            }.accessibilityLabel(playing ? "Pause" : "Play")
            Button { playing = false; index = min(steps.count-1,index+1) } label: {
                Image(systemName: "forward.end.fill").drawerIcon()
            }.disabled(index == steps.count-1).accessibilityLabel("Next step")
            Slider(value: Binding(get: { Double(index) }, set: { playing = false; index = Int($0.rounded()) }),
                   in: 0...Double(steps.count-1), step: 1)
                .tint(accent).accessibilityLabel("Code step")
        }
    }
}
