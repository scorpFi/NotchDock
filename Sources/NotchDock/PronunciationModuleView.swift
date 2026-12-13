import SwiftUI
import UniformTypeIdentifiers

struct PronunciationModuleView: View {
    @ObservedObject var store: PronunciationStore

    @State private var isEditing = false
    @State private var editingExisting = false
    @State private var draftWord = ""
    @State private var draftIPA = ""
    @State private var draftMeaning = ""
    @State private var draftSentence = ""
    @State private var draftImageFileName: String?
    @State private var originalImageFileName: String?
    @State private var meaningEditedManually = false
    @State private var isImageDropTargeted = false
    @State private var isHoveringWordImage = false
    @State private var lookupTask: Task<Void, Never>?
    @FocusState private var focusedField: EditorField?

    private enum EditorField: Hashable {
        case word
        case meaning
        case sentence
    }

    var body: some View {
        HStack(spacing: 16) {
            Group {
                if isEditing || store.currentWord == nil {
                    wordEditorSection
                } else if let entry = store.currentWord {
                    dailyWordSection(entry)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
                .background(Color.white.opacity(0.12))
                .padding(.vertical, 4)

            pastWordsSidebar
                .frame(width: 196)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .padding(.top, 6)
        .onAppear {
            store.refreshDayRollover()
            if store.currentWord == nil && !isEditing {
                openEditor(editingCurrent: false)
            }
        }
    }

    // MARK: - Today's Word Focus View

    private func dailyWordSection(_ entry: DailyWordEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top metadata row
            HStack(spacing: 8) {
                Text(store.dateLabel(for: entry))
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.teal.opacity(0.95))

                Text(practiceBadgeText(entry.practiceCount))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(entry.practiceCount > 0 ? .white.opacity(0.82) : .white.opacity(0.45))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        entry.practiceCount > 0 ? Color.teal.opacity(0.22) : Color.white.opacity(0.07),
                        in: Capsule()
                    )

                Spacer()

                imageActionMenu(for: entry)

                Button {
                    openEditor(editingCurrent: true)
                } label: {
                    Text("Edit")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.white.opacity(0.07), in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    openEditor(editingCurrent: false)
                } label: {
                    Text("Change word")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Color.white.opacity(0.9), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            // Word hero + meaning + sentence (+ optional compact image on the right)
            HStack(alignment: .top, spacing: 12) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(entry.word)
                                .font(.system(size: 30, weight: .bold, design: .serif))
                                .foregroundStyle(.white)
                                .lineLimit(2)

                            if !entry.ipa.isEmpty {
                                Text(entry.ipa)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(.teal.opacity(0.9))
                            }
                        }

                        if !entry.meaning.isEmpty {
                            Text(entry.meaning)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.8))
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if !entry.sentence.isEmpty {
                            HStack(alignment: .center, spacing: 8) {
                                Text("\"\(entry.sentence)\"")
                                    .font(.system(size: 12, design: .serif))
                                    .italic()
                                    .foregroundStyle(.white.opacity(0.75))
                                    .fixedSize(horizontal: false, vertical: true)

                                Spacer(minLength: 4)

                                Button {
                                    store.togglePlayCurrentSentence()
                                } label: {
                                    let isSentenceActive = store.activeTarget == "sentence"
                                    Image(systemName: isSentenceActive ? "stop.fill" : "speaker.wave.2.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(isSentenceActive ? .black : .white.opacity(0.85))
                                        .frame(width: 24, height: 24)
                                        .background(
                                            isSentenceActive ? Color.teal : Color.white.opacity(0.12),
                                            in: Circle()
                                        )
                                }
                                .buttonStyle(.plain)
                                .help("Hear example sentence")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                Color.white.opacity(0.055),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let image = store.image(for: entry.imageFileName) {
                    wordImageCard(image: image, fileName: entry.imageFileName)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Playback + voice + speed controls
            HStack(spacing: 8) {
                let isWordActive = store.activeTarget == "word"
                Button {
                    store.togglePlayCurrentWord()
                } label: {
                    HStack(spacing: 6) {
                        if case .generating(let target) = store.playbackState, target == "word" {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: isWordActive ? "stop.fill" : "play.fill")
                                .font(.system(size: 10.5, weight: .bold))
                        }

                        Text(isWordActive ? "Stop" : "Listen")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(isWordActive ? .white : .black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6.5)
                    .background(
                        isWordActive ? Color.teal.opacity(0.9) : Color.white,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(!store.isModelAvailable)
                .keyboardShortcut(.return, modifiers: .command)

                Spacer(minLength: 4)

                // Compact voice pills
                HStack(spacing: 2.5) {
                    ForEach(BritishVoice.allCases) { voice in
                        let selected = store.selectedVoice == voice
                        Button {
                            store.selectedVoice = voice
                        } label: {
                            Text(voice.name)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(selected ? .black : .white.opacity(0.65))
                                .padding(.horizontal, 7.5)
                                .padding(.vertical, 4.5)
                                .background(
                                    selected ? Color.white : Color.white.opacity(0.07),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Compact speed pills
                HStack(spacing: 2.5) {
                    ForEach(PronunciationSpeed.allCases) { speed in
                        let selected = store.selectedSpeed == speed
                        Button {
                            store.selectedSpeed = speed
                        } label: {
                            Text(speed.title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(selected ? .black : .white.opacity(0.65))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4.5)
                                .background(
                                    selected ? Color.white : Color.white.opacity(0.07),
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .overlay {
            if isImageDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.teal.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.teal.opacity(0.08))
                    )
                    .overlay {
                        VStack(spacing: 5) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.teal)
                            Text("Drop image for \"\(entry.word)\"")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isImageDropTargeted) { providers in
            store.extractDroppedImage(from: providers) { stored in
                if let stored {
                    store.setCurrentWordImage(stored)
                }
            }
        }
    }

    private func imageActionMenu(for entry: DailyWordEntry) -> some View {
        let hasImage = entry.imageFileName != nil
        return Menu {
            Button {
                if let stored = store.pickImageFromPanel() {
                    store.setCurrentWordImage(stored)
                }
            } label: {
                Label(hasImage ? "Replace Image..." : "Choose Image...", systemImage: "photo")
            }

            Button {
                if let stored = store.storeImageFromPasteboard() {
                    store.setCurrentWordImage(stored)
                }
            } label: {
                Label("Paste Image", systemImage: "doc.on.clipboard")
            }

            if hasImage {
                Divider()
                Button {
                    store.openImage(for: entry.imageFileName)
                } label: {
                    Label("Open Full Size", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                Button(role: .destructive) {
                    store.setCurrentWordImage(nil)
                } label: {
                    Label("Remove Image", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: hasImage ? "photo.fill" : "photo.badge.plus")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(hasImage ? .teal.opacity(0.95) : .white.opacity(0.68))
                .frame(width: 22, height: 22)
                .background(
                    hasImage ? Color.teal.opacity(0.18) : Color.white.opacity(0.07),
                    in: Circle()
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(hasImage ? "Image options" : "Add image (or drop an image here)")
    }

    private func wordImageCard(image: NSImage, fileName: String?) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                store.openImage(for: fileName)
            } label: {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 132, height: 132)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
                    )
                    .overlay(alignment: .bottomTrailing) {
                        if isHoveringWordImage {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                                .background(Color.black.opacity(0.68), in: Circle())
                                .padding(6)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help("Click to open full-size image")

            if isHoveringWordImage {
                Button {
                    store.setCurrentWordImage(nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Color.black.opacity(0.72), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(6)
                .help("Remove image")
            }
        }
        .frame(width: 132, height: 132)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHoveringWordImage = hovering
            }
        }
        .contextMenu {
            Button("Open Full Size") {
                store.openImage(for: fileName)
            }
            Button("Replace Image...") {
                if let stored = store.pickImageFromPanel() {
                    store.setCurrentWordImage(stored)
                }
            }
            Button("Paste Image") {
                if let stored = store.storeImageFromPasteboard() {
                    store.setCurrentWordImage(stored)
                }
            }
            Divider()
            Button("Remove Image", role: .destructive) {
                store.setCurrentWordImage(nil)
            }
        }
    }

    // MARK: - Add / Edit Daily Word View

    private var wordEditorSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(editingExisting ? "Edit today's word" : "Choose today's word")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)

                if !draftIPA.isEmpty {
                    Text(draftIPA)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.teal.opacity(0.95))
                }

                Spacer()
            }

            TextField(
                "",
                text: $draftWord,
                prompt: Text("Word to practise today (e.g. pragmatic, candid)").foregroundStyle(.white.opacity(0.62))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 17, weight: .semibold, design: .serif))
            .foregroundStyle(.white)
            .focused($focusedField, equals: .word)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(focusedField == .word ? Color.white.opacity(0.28) : Color.white.opacity(0.09), lineWidth: 0.75)
            )
            .onChange(of: draftWord) { _, newValue in
                meaningEditedManually = false
                scheduleLookup(for: newValue)
            }
            .onSubmit {
                if !draftWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    saveDraft()
                }
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Meaning (auto-filled from dictionary, editable)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.62))

                        TextField(
                            "",
                            text: $draftMeaning,
                            prompt: Text("Short definition in your own words...").foregroundStyle(.white.opacity(0.62)),
                            axis: .vertical
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(2...2)
                        .focused($focusedField, equals: .meaning)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .onChange(of: draftMeaning) { _, newValue in
                            if focusedField == .meaning {
                                meaningEditedManually = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Example sentence (optional)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.62))

                        TextField(
                            "",
                            text: $draftSentence,
                            prompt: Text("Write a sentence where you would use this word...").foregroundStyle(.white.opacity(0.62))
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.9))
                        .focused($focusedField, equals: .sentence)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .onSubmit {
                            saveDraft()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                editorImageSlot
                    .frame(width: 112)
            }

            Spacer(minLength: 2)

            HStack(spacing: 8) {
                if store.currentWord != nil {
                    Button {
                        cancelEditing()
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                let canSave = !draftWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button {
                    saveDraft()
                } label: {
                    Text(editingExisting ? "Save changes" : "Set today's word")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.white, in: Capsule())
                        .opacity(canSave ? 1.0 : 0.35)
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private var editorImageSlot: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Image (optional)")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.62))

            ZStack(alignment: .topTrailing) {
                if let image = store.image(for: draftImageFileName) {
                    Button {
                        if let stored = store.pickImageFromPanel() {
                            replaceDraftImage(with: stored)
                        }
                    } label: {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 112, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isImageDropTargeted ? Color.teal : Color.white.opacity(0.14), lineWidth: isImageDropTargeted ? 1.5 : 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Click to replace image")

                    Button {
                        replaceDraftImage(with: nil)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(Color.black.opacity(0.72), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(5)
                    .help("Remove image")
                } else {
                    VStack(spacing: 5) {
                        Button {
                            if let stored = store.pickImageFromPanel() {
                                replaceDraftImage(with: stored)
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(isImageDropTargeted ? .teal : .white.opacity(0.65))
                                Text("Add / Drop")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Choose an image file")

                        Button {
                            if let stored = store.storeImageFromPasteboard() {
                                replaceDraftImage(with: stored)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 8.5, weight: .semibold))
                                Text("Paste")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Paste image from clipboard")
                    }
                    .padding(.bottom, 6)
                    .frame(width: 112, height: 96)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isImageDropTargeted ? Color.teal.opacity(0.1) : Color.white.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                isImageDropTargeted ? Color.teal.opacity(0.9) : Color.white.opacity(0.14),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                            )
                    )
                }
            }
            .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isImageDropTargeted) { providers in
                store.extractDroppedImage(from: providers) { stored in
                    if let stored {
                        replaceDraftImage(with: stored)
                    }
                }
            }
        }
    }

    // MARK: - Past Words Sidebar

    private var pastWordsSidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Past Words")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)

                if !store.pastWords.isEmpty {
                    Text("\(store.pastWords.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.62))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }

                Spacer()
            }

            if store.pastWords.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text("Words you practised on previous days will appear here.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(store.pastWords) { entry in
                            pastWordRow(entry)
                        }
                    }
                    .padding(.trailing, 2)
                }
            }
        }
    }

    private func pastWordRow(_ entry: DailyWordEntry) -> some View {
        let isPlayingThis = store.activeTarget == "past:\(entry.id)"
        return HStack(spacing: 6) {
            Button {
                store.speakPastWord(entry)
            } label: {
                Image(systemName: isPlayingThis ? "stop.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isPlayingThis ? .black : .white.opacity(0.6))
                    .frame(width: 20, height: 20)
                    .background(isPlayingThis ? Color.teal : Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Hear \(entry.word)")

            Button {
                store.selectPastWord(entry)
                isEditing = false
            } label: {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(entry.word)
                        .font(.system(size: 12, weight: .semibold, design: .serif))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)

                    if !entry.ipa.isEmpty {
                        Text(entry.ipa)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Make today's word")

            if let thumb = store.image(for: entry.imageFileName) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
                    )
            }

            Button {
                store.deletePastWord(entry)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.62))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .help("Remove")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            Color.white.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
    }

    // MARK: - Helpers

    private func openEditor(editingCurrent: Bool) {
        store.stop()
        editingExisting = editingCurrent
        if editingCurrent, let entry = store.currentWord {
            draftWord = entry.word
            draftIPA = entry.ipa
            draftMeaning = entry.meaning
            draftSentence = entry.sentence
            draftImageFileName = entry.imageFileName
            originalImageFileName = entry.imageFileName
            meaningEditedManually = !entry.meaning.isEmpty
        } else {
            draftWord = ""
            draftIPA = ""
            draftMeaning = ""
            draftSentence = ""
            draftImageFileName = nil
            originalImageFileName = nil
            meaningEditedManually = false
        }
        isEditing = true
        focusedField = editingCurrent ? .sentence : .word
    }

    private func replaceDraftImage(with newFileName: String?) {
        let previous = draftImageFileName
        draftImageFileName = newFileName
        if let previous, previous != originalImageFileName, previous != newFileName {
            store.cleanupUnusedImage(previous)
        }
    }

    private func cancelEditing() {
        if let draftImageFileName, draftImageFileName != originalImageFileName {
            store.cleanupUnusedImage(draftImageFileName)
        }
        isEditing = false
    }

    private func scheduleLookup(for word: String) {
        lookupTask?.cancel()
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            draftIPA = ""
            if !meaningEditedManually { draftMeaning = "" }
            return
        }
        lookupTask = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            store.lookup(word: trimmed) { ipa, meaning in
                guard draftWord.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
                draftIPA = ipa
                if !meaningEditedManually {
                    draftMeaning = meaning
                }
            }
        }
    }

    private func saveDraft() {
        let trimmed = draftWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.saveDailyWord(
            word: trimmed,
            meaning: draftMeaning,
            sentence: draftSentence,
            imageFileName: draftImageFileName
        )
        isEditing = false
    }

    private func practiceBadgeText(_ count: Int) -> String {
        switch count {
        case 0: return "New today"
        case 1: return "Practised 1x today"
        default: return "Practised \(count)x today"
        }
    }
}
