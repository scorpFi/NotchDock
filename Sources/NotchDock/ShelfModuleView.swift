import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ShelfModuleView: View {
    @ObservedObject var store: ShelfStore
    @State private var isDropTargeted: Bool = false
    @State private var isConfirmingClear: Bool = false
    @State private var clearResetWorkItem: DispatchWorkItem?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 112, maximum: 140), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow

            ZStack {
                if store.items.isEmpty {
                    emptyDropZone
                } else {
                    filesGrid
                }

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                        .overlay {
                            VStack(spacing: 6) {
                                Image(systemName: "tray.and.arrow.down.fill")
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(.white)
                                Text("Drop to save on shelf")
                                    .font(.drawerLabel)
                                    .foregroundStyle(.white)
                            }
                        }
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                store.handleDrop(providers: providers)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .padding(.top, 6)
        .onDisappear {
            resetClearConfirmation()
        }
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Drop Shelf")
                    .font(.drawerHeading)
                    .foregroundStyle(.white)
                Group {
                    if let problem = store.problem {
                        Text(problem).foregroundStyle(.orange)
                    } else if store.importing {
                        Text("Copying files…")
                    } else {
                        Text(store.items.isEmpty
                            ? "Saved files stay here until you remove them"
                            : "\(store.items.count) \(store.items.count == 1 ? "file" : "files") saved (drag out anytime)")
                            .foregroundStyle(.white.opacity(0.62))
                    }
                }.font(.drawerCaption)
            }

            Spacer()

            Button {
                store.pickFilesFromPanel()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                    Text("Add file")
                }
                .foregroundStyle(.black)
                .drawerPill()
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)

            if !store.items.isEmpty {
                Button {
                    if isConfirmingClear {
                        resetClearConfirmation()
                        store.clearAll()
                    } else {
                        armClearConfirmation()
                    }
                } label: {
                    Text(isConfirmingClear ? "Confirm clear" : "Clear")
                        .foregroundStyle(isConfirmingClear ? .white : .white.opacity(0.75))
                        .drawerPill()
                        .background(
                            isConfirmingClear ? Color.red.opacity(0.75) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .disabled(store.importing)
                .help(isConfirmingClear ? "Click again to remove all saved files from Shelf" : "Remove all saved files from Shelf")
            }
        }
    }

    private func armClearConfirmation() {
        clearResetWorkItem?.cancel()
        withAnimation(.easeInOut(duration: 0.15)) {
            isConfirmingClear = true
        }
        let work = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.15)) {
                isConfirmingClear = false
            }
            clearResetWorkItem = nil
        }
        clearResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
    }

    private func resetClearConfirmation() {
        clearResetWorkItem?.cancel()
        clearResetWorkItem = nil
        isConfirmingClear = false
    }

    private var emptyDropZone: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 48, height: 48)
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            }

            Text("Drop files onto the notch")
                .font(.drawerHeading)
                .foregroundStyle(.white.opacity(0.88))

            Text("Files stay saved here permanently until you remove them. Drag them out anytime into Finder, email, or a browser.")
                .font(.drawerBody)
                .foregroundStyle(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.03))
                )
        )
    }

    private var filesGrid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(store.items) { item in
                    shelfCard(item)
                }
            }
            .padding(.top, 2)
            .padding(.bottom, 4)
        }
    }

    private func shelfCard(_ item: ShelfItem) -> some View {
        let preview = store.previewImage(for: item)
        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 7) {
                Group {
                    if item.isImage {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 48, height: 48)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 60)

                VStack(spacing: 2) {
                    Text(item.fileName)
                        .font(.drawerLabel)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    let size = item.fileSizeLabel
                    if !size.isEmpty {
                        Text(size)
                            .font(.drawerCaption)
                            .foregroundStyle(.white.opacity(0.62))
                    }
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.75)
            )
            .overlay {
                CopyOnlyDragSourceView(
                    fileURL: item.url,
                    previewImage: preview,
                    canRemove: !store.importing,
                    tooltip: "\(item.fileName) - Drag to copy into another app, or double-click to open",
                    onDoubleClick: { store.openFile(item) },
                    onOpen: { store.openFile(item) },
                    onReveal: { store.revealInFinder(item) },
                    onRemove: { store.removeItem(id: item.id) }
                )
            }

            Button {
                store.removeItem(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .foregroundStyle(.white.opacity(0.75))
                    .drawerIcon(.compact)
                    .background(Color.black.opacity(0.65), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(store.importing)
            .padding(7)
            .help("Remove from Shelf")
        }
    }
}

private struct CopyOnlyDragSourceView: NSViewRepresentable {
    let fileURL: URL
    let previewImage: NSImage
    let canRemove: Bool
    let tooltip: String
    let onDoubleClick: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    func makeNSView(context: Context) -> CopyOnlyDragNSView {
        let view = CopyOnlyDragNSView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: CopyOnlyDragNSView, context: Context) {
        nsView.fileURL = fileURL
        nsView.previewImage = previewImage
        nsView.toolTip = tooltip
        nsView.onDoubleClick = onDoubleClick
        nsView.onOpen = onOpen
        nsView.onReveal = onReveal
        nsView.onRemove = canRemove ? onRemove : nil
    }
}

@MainActor
private final class CopyOnlyDragNSView: NSView, NSDraggingSource {
    var fileURL: URL?
    var previewImage: NSImage?
    var onDoubleClick: (() -> Void)?
    var onOpen: (() -> Void)?
    var onReveal: (() -> Void)?
    var onRemove: (() -> Void)?

    private var mouseDownEvent: NSEvent?
    private var mouseDownPoint: NSPoint = .zero
    private var didStartDrag: Bool = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let downEvent = mouseDownEvent, let fileURL else { return }
        let currentPoint = convert(event.locationInWindow, from: nil)
        let distance = hypot(currentPoint.x - mouseDownPoint.x, currentPoint.y - mouseDownPoint.y)
        guard distance >= 4 else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }

        didStartDrag = true

        let draggingItem = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let iconSize = NSSize(width: 52, height: 52)
        let dragOrigin = NSPoint(
            x: currentPoint.x - iconSize.width / 2,
            y: currentPoint.y - iconSize.height / 2
        )
        let dragImage = previewImage ?? NSWorkspace.shared.icon(forFile: fileURL.path)
        draggingItem.setDraggingFrame(NSRect(origin: dragOrigin, size: iconSize), contents: dragImage)

        beginDraggingSession(with: [draggingItem], event: downEvent, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !didStartDrag && event.clickCount == 2 {
            onDoubleClick?()
        }
        mouseDownEvent = nil
        didStartDrag = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "Open", action: #selector(handleOpen), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let revealItem = NSMenuItem(title: "Reveal in Finder", action: #selector(handleReveal), keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)

        menu.addItem(.separator())

        let removeItem = NSMenuItem(title: "Remove from Shelf", action: #selector(handleRemove), keyEquivalent: "")
        removeItem.target = self
        if onRemove == nil { removeItem.action = nil }
        menu.addItem(removeItem)

        return menu
    }

    @objc private func handleOpen() {
        onOpen?()
    }

    @objc private func handleReveal() {
        onReveal?()
    }

    @objc private func handleRemove() {
        onRemove?()
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool {
        true
    }
}
