import AppKit
import SwiftUI

/// Shared state between the Notes view and its AppKit text view: focus requests and the
/// pending Cmd+K link request shown in the inline link bar.
@MainActor
final class NoteEditorController: ObservableObject {
    struct LinkRequest: Equatable {
        /// Range the link applies to. Length 0 means "insert the URL at the caret".
        var range: NSRange
        var initialURL: String
        var isEditingExistingLink: Bool
    }

    @Published var linkRequest: LinkRequest?

    fileprivate weak var textView: LinkTextView?

    func focus() {
        DispatchQueue.main.async { [weak self] in
            guard let textView = self?.textView else { return }
            textView.window?.makeFirstResponder(textView)
        }
    }

    /// Called on Cmd+K. Works out what the link applies to and opens the link bar.
    func beginLink() {
        guard let textView, let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        var range = selection
        var existing: URL?

        // Look for a link at the selection start, or just before the caret.
        let probe = selection.length == 0 && selection.location > 0 && selection.location == storage.length
            ? selection.location - 1
            : selection.location
        if probe < storage.length {
            var effective = NSRange(location: 0, length: 0)
            let whole = NSRange(location: 0, length: storage.length)
            if let value = storage.attribute(.link, at: probe, longestEffectiveRange: &effective, in: whole) {
                existing = Self.url(from: value)
                if selection.length == 0 {
                    range = effective
                }
            }
        }

        var initial = existing?.absoluteString ?? ""
        if initial.isEmpty,
           let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           Self.looksLikeURL(clip) {
            initial = clip
        }

        linkRequest = LinkRequest(range: range, initialURL: initial, isEditingExistingLink: existing != nil)
    }

    func applyLink(_ rawURL: String) {
        guard let request = linkRequest else { return }
        linkRequest = nil
        defer { focus() }
        guard let textView, let storage = textView.textStorage else { return }

        // Clamp by hand: NSIntersectionRange turns an empty range (a bare caret) into {0, 0}.
        let start = min(request.range.location, storage.length)
        let range = NSRange(location: start, length: min(request.range.length, storage.length - start))
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)

        // Empty URL on an existing link removes the link and keeps the text.
        guard let url = Self.normalizedURL(trimmed) else {
            if request.isEditingExistingLink, range.length > 0,
               textView.shouldChangeText(in: range, replacementString: nil) {
                storage.removeAttribute(.link, range: range)
                textView.didChangeText()
            }
            return
        }

        if range.length > 0 {
            if textView.shouldChangeText(in: range, replacementString: nil) {
                storage.addAttribute(.link, value: url, range: range)
                textView.didChangeText()
            }
            textView.setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))
        } else {
            var attributes = LinkTextView.baseAttributes
            attributes[.link] = url
            let linked = NSAttributedString(string: trimmed, attributes: attributes)
            textView.insertText(linked, replacementRange: range)
        }
        textView.typingAttributes = LinkTextView.baseAttributes
    }

    func cancelLink() {
        linkRequest = nil
        focus()
    }

    fileprivate static func url(from value: Any) -> URL? {
        if let url = value as? URL { return url }
        if let string = value as? String { return URL(string: string) }
        return nil
    }

    private static func looksLikeURL(_ text: String) -> Bool {
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return false }
        if let url = URL(string: text), let scheme = url.scheme, ["http", "https", "mailto"].contains(scheme.lowercased()) {
            return true
        }
        return text.hasPrefix("www.")
    }

    /// Adds https:// when the user types a bare domain such as "apple.com".
    private static func normalizedURL(_ text: String) -> URL? {
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), url.scheme != nil {
            return url
        }
        if text.contains("@") && !text.contains("/") {
            return URL(string: "mailto:\(text)")
        }
        return URL(string: "https://\(text)")
    }
}

/// Text view for a note's body. Cmd+K reaches it through the Edit menu's "Add Link…" item.
final class LinkTextView: NSTextView {
    var onAddLink: (() -> Void)?

    static let bodyFont = DrawerType.body
    static let bodyColor = NSColor.white.withAlphaComponent(0.92)

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: bodyColor]
    }

    @objc func addLink(_ sender: Any?) {
        onAddLink?()
    }

    /// Shown while the note is empty. Drawn by the text view itself, at the exact spot the
    /// first typed letter would go, so the caret and the placeholder always line up.
    var placeholder = "Jot something down..." {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        let padding = textContainer?.lineFragmentPadding ?? 0
        let origin = NSPoint(x: textContainerOrigin.x + padding, y: textContainerOrigin.y)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.bodyFont,
            .foregroundColor: NSColor.white.withAlphaComponent(0.62)
        ]
        NSAttributedString(string: placeholder, attributes: attributes).draw(at: origin)
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    /// Pasted rich text keeps its links but takes the note's own font and colour, so text
    /// copied from a web page never turns up black on the dark drawer.
    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        guard let pasted = pasteboard.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString else {
            super.paste(sender)
            return
        }
        insertText(Self.normalized(pasted), replacementRange: selectedRange())
    }

    /// Plain text in the note's style, with only the links carried over.
    static func normalized(_ source: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(string: source.string, attributes: baseAttributes)
        source.enumerateAttribute(.link, in: NSRange(location: 0, length: source.length)) { value, range, _ in
            if let value, let url = NoteEditorController.url(from: value) {
                result.addAttribute(.link, value: url, range: range)
            }
        }
        return result
    }
}

/// Keeps the text view at least as tall as the visible area, so a click anywhere in an
/// empty or short note places the caret.
final class NoteScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let textView = documentView as? NSTextView else { return }
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.sizeToFit()
    }
}

/// The body editor for one note: an AppKit text view so embedded links can be shown and clicked.
struct NoteBodyEditor: NSViewRepresentable {
    let noteID: UUID
    let plainBody: String
    let richBody: Data?
    let controller: NoteEditorController
    let onChange: (_ plain: String, _ rich: Data?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NoteScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder

        let textView = LinkTextView(frame: .zero)
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.insertionPointColor = .white
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.textContainer?.lineFragmentPadding = 4
        textView.typingAttributes = LinkTextView.baseAttributes
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.systemBlue.blended(withFraction: 0.35, of: .white) ?? .systemBlue,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor.white.withAlphaComponent(0.22)
        ]

        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        textView.delegate = context.coordinator
        textView.onAddLink = { [weak controller] in controller?.beginLink() }
        scrollView.documentView = textView

        controller.textView = textView
        context.coordinator.controller = controller
        context.coordinator.onChange = onChange
        context.coordinator.load(noteID: noteID, plain: plainBody, rich: richBody, into: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? LinkTextView else { return }
        context.coordinator.onChange = onChange
        controller.textView = textView
        // Reload only when switching notes. Reloading on every update would move the caret while typing.
        if context.coordinator.noteID != noteID {
            context.coordinator.load(noteID: noteID, plain: plainBody, rich: richBody, into: textView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var noteID: UUID?
        var onChange: ((String, Data?) -> Void)?
        weak var controller: NoteEditorController?
        private var isLoading = false

        func load(noteID: UUID, plain: String, rich: Data?, into textView: NSTextView) {
            self.noteID = noteID
            isLoading = true
            defer { isLoading = false }

            let content: NSAttributedString
            if let rich, let decoded = NSAttributedString(rtf: rich, documentAttributes: nil) {
                content = LinkTextView.normalized(decoded)
            } else {
                content = NSAttributedString(string: plain, attributes: LinkTextView.baseAttributes)
            }
            textView.textStorage?.setAttributedString(content)
            textView.setSelectedRange(NSRange(location: content.length, length: 0))
            textView.typingAttributes = LinkTextView.baseAttributes
            textView.undoManager?.removeAllActions()
            textView.needsDisplay = true
        }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let textView = notification.object as? NSTextView,
                  let storage = textView.textStorage else { return }
            // Typing in the note while the link bar is open makes its saved range stale.
            controller?.linkRequest = nil
            onChange?(storage.string, Self.richData(from: storage))
        }

        /// Typed text never continues a link: reset to the plain body style whenever the caret moves.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            textView.typingAttributes = LinkTextView.baseAttributes
        }

        /// RTF only when the note has links, so plain notes stay plain on disk.
        private static func richData(from storage: NSTextStorage) -> Data? {
            let full = NSRange(location: 0, length: storage.length)
            var hasLink = false
            storage.enumerateAttribute(.link, in: full) { value, _, stop in
                if value != nil {
                    hasLink = true
                    stop.pointee = true
                }
            }
            guard hasLink else { return nil }
            return storage.rtf(from: full, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        }
    }
}
