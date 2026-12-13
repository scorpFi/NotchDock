import SwiftUI

struct NotesModuleView: View {
    @ObservedObject var store: NotesStore

    @State private var copiedNoteID: UUID?
    @State private var linkURLText = ""
    @StateObject private var editor = NoteEditorController()
    @FocusState private var titleFocused: Bool
    @FocusState private var linkFieldFocused: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 16) {
                sidebarSection
                    .frame(width: 186)

                Divider()
                    .background(Color.white.opacity(0.12))
                    .padding(.vertical, 4)

                editorSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            .padding(.top, 6)

            if store.recentlyDeleted != nil {
                undoBanner
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: store.recentlyDeleted != nil)
    }

    // MARK: - Sidebar

    private var sidebarSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Notes")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)

                Text("\(store.notes.count)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.white.opacity(0.08), in: Capsule())

                Spacer()

                Button {
                    store.createNote()
                    titleFocused = false
                    editor.focus()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 22, height: 22)
                        .background(Color.white, in: Circle())
                }
                .buttonStyle(.plain)
                .help("New Note")
            }

            if store.notes.count > 2 || !store.searchText.isEmpty {
                searchBar
            }

            if store.filteredNotes.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text(store.searchText.isEmpty ? "No notes yet" : "No matches")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(store.filteredNotes) { note in
                            noteRow(note)
                        }
                    }
                    .padding(.trailing, 2)
                }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))

            TextField(
                "",
                text: $store.searchText,
                prompt: Text("Filter notes...").foregroundStyle(.white.opacity(0.62))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.white)

            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.62))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func noteRow(_ note: QuickNote) -> some View {
        let isSelected = store.selectedNoteID == note.id
        return Button {
            store.selectedNoteID = note.id
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if note.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(isSelected ? .black.opacity(0.75) : .orange)
                    }

                    Text(note.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? .black : .white.opacity(0.92))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(relativeTimestamp(note.updatedAt))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isSelected ? .black.opacity(0.55) : .white.opacity(0.38))
                }

                Text(note.previewLine)
                    .font(.system(size: 10.5))
                    .foregroundStyle(isSelected ? .black.opacity(0.68) : .white.opacity(0.46))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.white : Color.white.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Editor

    private var editorSection: some View {
        Group {
            if let note = store.selectedNote {
                VStack(alignment: .leading, spacing: 8) {
                    editorToolbar(for: note)

                    TextField(
                        "",
                        text: titleBinding(for: note),
                        prompt: Text("Title (optional)").foregroundStyle(.white.opacity(0.62))
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .focused($titleFocused)
                    .onSubmit {
                        titleFocused = false
                        editor.focus()
                    }

                    Divider()
                        .background(Color.white.opacity(0.08))

                    ZStack(alignment: .bottom) {
                    ZStack(alignment: .topLeading) {
                        if note.body.isEmpty {
                            Text("Jot something down...")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.62))
                                .padding(.top, 2)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }

                        NoteBodyEditor(
                            noteID: note.id,
                            plainBody: note.body,
                            richBody: note.richBody,
                            controller: editor,
                            onChange: { plain, rich in
                                store.updateRichBody(id: note.id, plain: plain, rich: rich)
                            }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if editor.linkRequest != nil {
                        linkBar
                            .padding(.bottom, 4)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    }
                    .animation(.easeInOut(duration: 0.15), value: editor.linkRequest != nil)
                    .onChange(of: editor.linkRequest) { _, request in
                        guard let request else { return }
                        linkURLText = request.initialURL
                        linkFieldFocused = true
                    }
                }
            } else {
                emptyEditorView
            }
        }
        .onChange(of: store.selectedNoteID) { _, _ in
            editor.linkRequest = nil
        }
    }

    /// Inline URL field opened by Cmd+K. Return applies, Escape cancels.
    private var linkBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "link")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.72))

            TextField(
                "",
                text: $linkURLText,
                prompt: Text("Paste or type a link").foregroundStyle(.white.opacity(0.5))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .focused($linkFieldFocused)
            .onSubmit {
                editor.applyLink(linkURLText)
            }
            .onExitCommand {
                editor.cancelLink()
            }

            if editor.linkRequest?.isEditingExistingLink == true {
                Button {
                    editor.applyLink("")
                } label: {
                    Text("Remove")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("Remove Link")
            }

            Button {
                editor.applyLink(linkURLText)
            } label: {
                Text(editor.linkRequest?.isEditingExistingLink == true ? "Update" : "Add")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    }

    private func editorToolbar(for note: QuickNote) -> some View {
        let isCopied = copiedNoteID == note.id
        return HStack(spacing: 6) {
            Text(editorMetaLabel(for: note))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)

            Spacer()

            Button {
                store.togglePin(id: note.id)
            } label: {
                Image(systemName: note.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(note.isPinned ? .black : .white.opacity(0.72))
                    .frame(width: 24, height: 24)
                    .background(
                        note.isPinned ? Color.white : Color.white.opacity(0.08),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .help(note.isPinned ? "Unpin Note" : "Pin Note")

            Button {
                store.copyToClipboard(id: note.id)
                copiedNoteID = note.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    if copiedNoteID == note.id {
                        copiedNoteID = nil
                    }
                }
            } label: {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isCopied ? .green : .white.opacity(0.72))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Copy Note")

            Button {
                store.deleteNote(id: note.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Delete Note")
        }
    }

    private var emptyEditorView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "note.text")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.white.opacity(0.62))
            Text("No Note Selected")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            Button {
                store.createNote()
                titleFocused = false
                editor.focus()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                    Text("New Note")
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var undoBanner: some View {
        HStack(spacing: 10) {
            Text("Note deleted")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))

            Button {
                store.undoDelete()
            } label: {
                Text("Undo")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(white: 0.14), in: Capsule())
        .overlay(
            Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
    }

    // MARK: - Bindings & Formatting

    private func titleBinding(for note: QuickNote) -> Binding<String> {
        Binding(
            get: { store.notes.first(where: { $0.id == note.id })?.title ?? "" },
            set: { store.updateTitle(id: note.id, title: $0) }
        )
    }

    private func editorMetaLabel(for note: QuickNote) -> String {
        let words = note.wordCount
        let wordLabel = words == 1 ? "1 word" : "\(words) words"
        return "\(relativeTimestamp(note.updatedAt)) • \(wordLabel)"
    }

    private func relativeTimestamp(_ date: Date) -> String {
        let elapsed = Date().timeIntervalSince(date)
        if elapsed < 60 {
            return "Just now"
        }
        if elapsed < 3600 {
            return "\(Int(elapsed / 60))m"
        }
        if elapsed < 86400 {
            return "\(Int(elapsed / 3600))h"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }
}
