import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let path: String
    let addedAt: Date

    init(id: UUID = UUID(), url: URL, addedAt: Date = Date()) {
        self.id = id
        self.path = url.path
        self.addedAt = addedAt
    }

    var url: URL {
        URL(fileURLWithPath: path)
    }

    var fileName: String {
        url.lastPathComponent
    }

    var fileExtension: String {
        url.pathExtension.uppercased()
    }

    var isImage: Bool {
        let ext = url.pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "bmp"].contains(ext)
    }

    var fileSizeLabel: String {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]) else {
            return ""
        }
        if values.isDirectory == true {
            return "Folder"
        }
        if let size = values.fileSize {
            return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        }
        return ""
    }
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []

    private let storageURL: URL
    private var thumbnailCache: [String: NSImage] = [:]

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("NotchDock", isDirectory: true)
        self.storageURL = dir.appendingPathComponent("shelf.json")
        loadItems()
    }

    func addFiles(_ urls: [URL]) {
        var addedAny = false
        for rawURL in urls {
            let url = rawURL.standardizedFileURL
            guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { continue }
            if items.contains(where: { $0.path == url.path }) {
                continue
            }
            items.insert(ShelfItem(url: url), at: 0)
            addedAny = true
        }
        if addedAny {
            persist()
        }
    }

    func removeItem(id: UUID) {
        items.removeAll { $0.id == id }
        persist()
    }

    func clearAll() {
        items.removeAll()
        thumbnailCache.removeAll()
        persist()
    }

    func pruneMissingFiles() {
        let before = items.count
        items.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        if items.count != before {
            persist()
        }
    }

    func revealInFinder(_ item: ShelfItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func openFile(_ item: ShelfItem) {
        NSWorkspace.shared.open(item.url)
    }

    func pickFilesFromPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add to Shelf"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            addFiles(panel.urls)
        }
    }

    func previewImage(for item: ShelfItem) -> NSImage {
        if let cached = thumbnailCache[item.path] {
            return cached
        }
        let image: NSImage
        if item.isImage, let loaded = NSImage(contentsOf: item.url) {
            image = loaded
        } else {
            image = NSWorkspace.shared.icon(forFile: item.path)
        }
        thumbnailCache[item.path] = image
        return image
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
                    let resolvedURL: URL?
                    if let data = item as? Data {
                        resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let url = item as? URL {
                        resolvedURL = url
                    } else if let str = item as? String {
                        resolvedURL = URL(string: str)
                    } else {
                        resolvedURL = nil
                    }
                    guard let url = resolvedURL else { return }
                    Task { @MainActor in
                        self?.addFiles([url])
                    }
                }
            }
        }
        return accepted
    }

    private func loadItems() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([ShelfItem].self, from: data)
            items = decoded.filter { FileManager.default.fileExists(atPath: $0.path) }
        } catch {
            items = []
        }
    }

    private func persist() {
        do {
            let dir = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(items)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            // Keep in-memory state if disk write fails
        }
    }
}
