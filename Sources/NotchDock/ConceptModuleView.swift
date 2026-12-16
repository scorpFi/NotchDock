import SwiftUI

struct ConceptModuleView: View {
    @ObservedObject var store: ConceptStore
    private enum Field { case name, meaning, formula, example }
    @FocusState private var focused: Field?
    @State private var lastField: Field = .formula
    private var coding: Bool { store.subject == .coding }
    private var accent: Color { coding ? NotchModule.coding.tint : NotchModule.maths.tint }

    @State private var topicEdit: TopicEdit?
    @State private var animating = false
    @State private var execution: Task<Void, Never>?
    @State private var result: SnippetResult?
    @State private var lastRun: StudyConcept?
    private var current: StudyConcept? { store.draft ?? store.concepts.first }

    var body: some View {
        HStack(spacing: 16) {
            if let error = store.loadError {
                Text(error).font(.drawerBody).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if animating, coding, let current {
                CodePlaybackView(item: current) { animating = false }
            } else if animating, let current {
                MathsAnimationView(item: current, editing: store.draft != nil, close: { animating = false }) { scene, imported in
                    store.saveAnimation(scene, for: current, imported: imported)
                }
            } else {
                Group {
                    if let draft = store.draft {
                        editor(draftBinding(for: draft)).id(draft.id)
                    } else if let item = store.concepts.first {
                        card(item)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Divider().background(.white.opacity(0.15))
                if coding && lastRun != nil {
                    output.frame(width: 242)
                } else {
                    ConceptSidebar(store: store, accent: accent, edit: $topicEdit).frame(width: 196)
                }
            }
        }
        .buttonStyle(DrawerButtonStyle())
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 16)
        .onChange(of: current?.id) { clearOutput() }
        .onDisappear { clearOutput() }
    }

    private var animateButton: some View {
        Button { animating = true } label: {
            let saved = current?.hasAnimation == true && store.draft == nil
            Label(saved ? "Replay" : "Animate", systemImage: saved ? "play.fill" : "chart.xyaxis.line")
                .drawerPill(.compact).foregroundStyle(accent).background(accent.opacity(0.15), in: Capsule())
        }
    }

    private func clearOutput() {
        execution?.cancel()
        execution = nil
        lastRun = nil
        result = nil
    }

    @ViewBuilder
    private func codingButtons(_ item: StudyConcept) -> some View {
        let guided = CodeWalkthrough.starter(item) != nil
        let python = CodeWalkthrough.language(item) == "python"
        Button { animating = true } label: {
            Label(guided || !python ? "Animate" : "Trace", systemImage: "list.number")
                .drawerPill(.compact).foregroundStyle(accent).background(accent.opacity(0.15), in: Capsule())
        }
        .disabled(execution != nil || (!guided && !python) || item.example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .help(guided ? "Step through this example" : python ? "Run Python locally and show each step" : "Choose a built-in example or use Python to trace your own code")
        runButton(item)
    }

    private func runButton(_ item: StudyConcept) -> some View {
        Button {
            if execution != nil {
                clearOutput()
                return
            }
            lastRun = item
            result = nil
            execution = Task {
                let response = await SnippetRunner.run(item.example, language: item.language ?? "")
                guard !Task.isCancelled else { return }
                result = response
                execution = nil
            }
        } label: {
            Label(execution == nil ? "Run" : "Stop", systemImage: execution == nil ? "play.fill" : "stop.fill")
                .drawerPill().foregroundStyle(accent).background(accent.opacity(0.14), in: Capsule())
        }
        .keyboardShortcut("r", modifiers: .command)
        .disabled(execution == nil && item.example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .help("Run Python, JavaScript or SQL (⌘R)")
    }

    private var output: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(result?.failed == true ? "Error" : "Output")
                    .font(.drawerHeading).foregroundStyle(result?.failed == true ? .orange : accent)
                Spacer()
                Button { clearOutput() } label: {
                    Image(systemName: "xmark").drawerIcon(.compact)
                }.accessibilityLabel("Close output")
            }.frame(height: 28)
            if current?.example != lastRun?.example || current?.language != lastRun?.language {
                Text("Code changed. Run again to update.").font(.drawerCaption).foregroundStyle(.orange)
            }
            if let result {
                ScrollView([.vertical, .horizontal]) {
                    Text(verbatim: result.text)
                        .font(.system(size: 12, design: .monospaced))
                        .fixedSize().textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(8).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            } else {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Running…").font(.drawerBody)
                }
                Spacer()
            }
        }
    }

    // SwiftUI can refresh outgoing fields after Save or Cancel clears the draft.
    private func draftBinding(for snapshot: StudyConcept) -> Binding<StudyConcept> {
        Binding(get: {
            guard let draft = store.draft, draft.id == snapshot.id else { return snapshot }
            return draft
        }, set: { updated in
            guard store.draft?.id == snapshot.id else { return }
            store.draft = updated
        })
    }

    private func editor(_ item: Binding<StudyConcept>) -> some View {
        let editing = store.concepts.first?.id == item.wrappedValue.id
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(editing ? "Edit concept" : "New concept").font(.drawerHeading)
                Spacer()
                if coding { codingButtons(item.wrappedValue) } else { animateButton }
                if !store.concepts.isEmpty {
                    Button { store.draft = nil; store.message = "" } label: {
                        Text("Cancel").drawerPill()
                    }
                }
                Button { store.save() } label: {
                    Text(editing ? "Save changes" : "Save concept")
                        .drawerPill().foregroundStyle(.black).background(accent, in: Capsule())
                }
                .disabled(item.wrappedValue.key.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
            HStack(spacing: 8) {
                TextField(coding ? "Concept, e.g. For loop" : "Concept, e.g. Chain rule", text: Binding(get: { item.wrappedValue.name }, set: { name in
                    guard store.draft?.id == item.wrappedValue.id else { return }
                    store.rename(name)
                }))
                    .font(.drawerTitle)
                    .focused($focused, equals: .name)
                    .onSubmit { store.save() }
                    .task {
                        await Task.yield()
                        guard !Task.isCancelled, topicEdit == nil else { return }
                        focused = .name
                    }
                topicMenu(item.wrappedValue)
            }
            field("Meaning", "Explain it in your own words", item.meaning, .meaning)
            if coding {
                HStack {
                    Text("Language").font(.drawerLabel).foregroundStyle(accent)
                    TextField("Python, SQL, JavaScript...", text: Binding(
                        get: { item.wrappedValue.language ?? "" },
                        set: { item.wrappedValue.language = $0; store.message = "" }
                    )).font(.drawerBody)
                }.padding(8).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Code example").font(.drawerLabel).foregroundStyle(accent)
                    TextEditor(text: item.example)
                        .font(.system(size: 12, design: .monospaced))
                        .autocorrectionDisabled()
                        .scrollContentBackground(.hidden)
                        .accessibilityLabel("Code example")
                }
                .padding(8).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            } else {
                field("Formula", "Optional formula", item.formula, .formula)
                field("Example", "Show the steps", item.example, .example)
            }
            if !coding && store.message.isEmpty {
                HStack(spacing: 1) {
                    ForEach(["∫","∂","′","²","³","ⁿ","√","∞","→","Δ","Σ","π","θ","×","÷","±","≈","≠","≤","≥"], id: \.self) { symbol in
                        Button {
                            let panel = NSApp.windows.first { $0 is NotchPanel }
                            if let editor = panel?.firstResponder as? NSTextView, editor.isEditable {
                                editor.insertText(symbol, replacementRange: editor.selectedRange())
                            } else {
                                switch lastField {
                                case .name: store.rename(item.wrappedValue.name + symbol)
                                case .meaning: store.draft?.meaning += symbol
                                case .formula: store.draft?.formula += symbol
                                case .example: store.draft?.example += symbol
                                }
                            }
                        } label: {
                            Text(symbol).font(.system(size: 15)).frame(width: 22, height: 23)
                        }
                        .focusable(false)
                    }
                }.foregroundStyle(accent)
            } else if !store.message.isEmpty {
                Text(store.message).font(.drawerLabel).foregroundStyle(.orange)
            }
        }
        .onChange(of: focused) { _, field in
            if let field { lastField = field }
        }
        .textFieldStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private func field(_ label: String, _ hint: String, _ text: Binding<String>, _ target: Field) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.drawerLabel).foregroundStyle(accent).frame(width: 58, alignment: .leading)
            TextField(hint, text: text, axis: .vertical)
                .font(.drawerBody).lineLimit(2, reservesSpace: true)
                .focused($focused, equals: target)
                .accessibilityLabel(label)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded {
            lastField = target
            NSApp.windows.first { $0 is NotchPanel }?.makeKey()
            focused = target
        })
        .padding(8)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }

    private func card(_ item: StudyConcept) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(coding ? (item.language?.isEmpty == false ? (item.language ?? "").uppercased() : "CODING") : "CURRENT CONCEPT").font(.drawerEyebrow).tracking(0.8).foregroundStyle(accent)
                Spacer()
                if coding { codingButtons(item) } else { animateButton }
                Button { store.draft = item } label: {
                    Text("Edit").drawerPill().background(.white.opacity(0.1), in: Capsule())
                }
                Button { store.draft = StudyConcept(topicID: item.topicID) } label: {
                    Label("New concept", systemImage: "plus").drawerPill()
                        .foregroundStyle(.black).background(accent, in: Capsule())
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(item.name).font(DrawerType.serif(28))
                        Spacer(minLength: 0)
                        topicMenu(item)
                    }
                    if !item.meaning.isEmpty { Text(item.meaning).font(.drawerBody) }
                    if !item.formula.isEmpty {
                        Text(item.formula).font(.system(size: 17, design: .serif))
                            .foregroundStyle(accent).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                    }
                    if !item.example.isEmpty {
                        Text(coding ? "Code example" : "Worked example").font(.drawerLabel).foregroundStyle(accent)
                        Text(item.example).font(coding ? .system(size: 12, design: .monospaced) : .drawerBody)
                    }
                }
                .lineSpacing(2).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func topicMenu(_ item: StudyConcept) -> some View {
        ConceptTopicMenu(store: store, item: item, accent: accent) {
            clearOutput()
            topicEdit = .create(assignCurrent: true)
        }
    }
}
