import AppKit

@MainActor
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 3)
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        animationBehavior = .none
    }

    /// A click anywhere outside the text box being edited ends editing, so the
    /// text cursor goes away. Covers one-line fields and the note body alike.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown,
           let editor = firstResponder as? NSView, editor is NSTextInputClient {
            // A one-line field edits through a shared field editor; its box is the delegate.
            // The note body, and SwiftUI's own text views, sit inside their box directly.
            let fieldEditor = editor as? NSTextView
            let box: NSView? = fieldEditor?.isFieldEditor == true
                ? fieldEditor?.delegate as? NSView
                : (editor.enclosingScrollView ?? editor)
            let root = contentView?.superview ?? contentView
            let hit = root?.hitTest(event.locationInWindow)
            let inside = hit.map { hit in
                hit.isDescendant(of: editor) || (box.map { hit.isDescendant(of: $0) } ?? false)
            } ?? false
            if !inside {
                makeFirstResponder(nil)
            }
        }
        super.sendEvent(event)

        // The drawer is a non-activating panel, so macOS does not reset the pointer after it
        // leaves a text box: it stays an I-beam everywhere. Put the arrow back ourselves.
        // Text views keep their own pointer (I-beam, or the hand over a link).
        switch event.type {
        case .mouseMoved, .leftMouseDown, .leftMouseUp, .cursorUpdate:
            if !isOverText(event) { NSCursor.arrow.set() }
        default:
            break
        }
    }

    private func isOverText(_ event: NSEvent) -> Bool {
        let root = contentView?.superview ?? contentView
        var view = root?.hitTest(event.locationInWindow)
        while let current = view {
            if current is NSText || current is NSTextField { return true }
            view = current.superview
        }
        return false
    }
}
