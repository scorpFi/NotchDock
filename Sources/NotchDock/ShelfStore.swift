import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let path: String
    let originalPath: String?
    let addedAt: Date

    init(id: UUID = UUID(), url: URL, originalPath: String? = nil, addedAt: Date = Date()) {
        self.id = id
        self.path = url.path
        self.originalPath = originalPath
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

    private var snapshot: LocalSnapshot
    private let shelfFilesDirectory: URL
    private let thumbnails = PreviewCache(maxPixels: 192)
    @Published private(set) var problem: String?
    @Published private(set) var importing = false
    private var loadFailed = false
    private var queue: [URL] = []
    private var pruning = false

    init(directory: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = directory ?? appSupport.appendingPathComponent("NotchDock", isDirectory: true)
        snapshot = LocalSnapshot(dir.appendingPathComponent("shelf.json"))
        shelfFilesDirectory = dir.appendingPathComponent("ShelfFiles", isDirectory: true)
        loadItems()
    }

    func addFiles(_ urls: [URL]) {
        guard !loadFailed, !urls.isEmpty else { return }
        queue.append(contentsOf: urls)
        guard !importing else { return }
        importing = true
        problem = nil
        Task {
            defer { importing = false }
            while !queue.isEmpty {
                let batch = queue
                queue = []
                let folder = shelfFilesDirectory
                let copies = await Task.detached(priority: .userInitiated) {
                    var seen = Set<String>()
                    return batch.filter { seen.insert($0.standardizedFileURL.path).inserted }
                        .map { Self.storeCopy(from: $0.standardizedFileURL, in: folder) }
                }.value
                let added = copies.compactMap { $0 }
                let paths = Set(added.compactMap(\.originalPath))
                let replaced = items.filter { paths.contains($0.originalPath ?? $0.path) }
                let next = added.reversed() + items.filter { !paths.contains($0.originalPath ?? $0.path) }
                if !added.isEmpty {
                    if commit(next) {
                        for item in replaced { trashManagedCopy(item) }
                    } else {
                        for item in added { trashManagedCopy(item) }
                        continue
                    }
                }
                if added.count != copies.count {
                    problem = "Some files could not be copied. Check the source and available space."
                }
            }
        }
    }

    func removeItem(id: UUID) {
        guard !importing, let item = items.first(where: { $0.id == id }),
              commit(items.filter { $0.id != id }) else { return }
        trashManagedCopy(item)
    }

    func clearAll() {
        guard !importing else { return }
        let removed = items
        guard commit([]) else { return }
        for item in removed { trashManagedCopy(item) }
    }

    func pruneMissingFiles() {
        guard !pruning, !items.isEmpty else { return }
        pruning = true
        let snapshot = items
        Task {
            defer { pruning = false }
            let missing = await Task.detached(priority: .utility) {
                Set(snapshot.compactMap { item -> UUID? in
                    do {
                        _ = try FileManager.default.attributesOfItem(atPath: item.path)
                    } catch CocoaError.fileReadNoSuchFile {
                        return item.id
                    } catch {
                        // A permission or I/O error does not mean a file is gone.
                    }
                    return nil
                })
            }.value
            if !missing.isEmpty { _ = commit(items.filter { !missing.contains($0.id) }) }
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
        if item.isImage, let image = thumbnails.image(at: item.url) { return image }
        return NSWorkspace.shared.icon(forFile: item.path)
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

    // Import into a fresh UUID directory. A failed refresh must leave the old copy intact.
    private nonisolated static func storeCopy(from source: URL, in folder: URL) -> ShelfItem? {
        guard source.isFileURL else { return nil }
        let fm = FileManager.default
        let id = UUID()
        let directory = folder.appendingPathComponent(id.uuidString, isDirectory: true)
        let destination = directory.appendingPathComponent(source.lastPathComponent)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let resolved = source.resolvingSymlinksInPath()
            let root = folder.resolvingSymlinksInPath()
            let attributes = try fm.attributesOfItem(atPath: resolved.path)
            var relation = FileManager.URLRelationship.other
            try fm.getRelationship(&relation, ofDirectoryAt: root, toItemAt: resolved)
            guard relation == .other else { return nil }
            if attributes[.type] as? FileAttributeType == .typeDirectory {
                try fm.getRelationship(&relation, ofDirectoryAt: resolved, toItemAt: root)
                guard relation == .other else { return nil }
            }
            try fm.createDirectory(at: directory, withIntermediateDirectories: false)
            do {
                try fm.copyItem(at: resolved, to: destination)
            } catch {
                try? fm.trashItem(at: directory, resultingItemURL: nil)
                return nil
            }
            return ShelfItem(id: id, url: destination, originalPath: source.path)
        } catch {
            return nil
        }
    }

    private func trashManagedCopy(_ item: ShelfItem) {
        thumbnails.invalidate(item.url)
        let directory = item.url.standardizedFileURL.deletingLastPathComponent()
        let root = shelfFilesDirectory.standardizedFileURL
        guard directory.lastPathComponent == item.id.uuidString,
              directory.deletingLastPathComponent().path == root.path,
              directory.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().appendingPathComponent(item.id.uuidString).path
        else { return }
        do {
            try FileManager.default.trashItem(at: directory, resultingItemURL: nil)
        } catch {
            problem = "The old copy is still in the ShelfFiles folder."
        }
    }

    private func loadItems() {
        do {
            let data = try snapshot.load()
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let stored = try decoder.decode([ShelfItem].self, from: data)
            guard Set(stored.map(\.id)).count == stored.count,
                  stored.allSatisfy({ $0.path.hasPrefix("/") && !$0.path.contains("\0") }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            items = stored
            let root = shelfFilesDirectory.standardizedFileURL.path + "/"
            let legacy = stored.filter { !$0.url.standardizedFileURL.path.hasPrefix(root) && $0.originalPath == nil }
            addFiles(legacy.map(\.url))
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            loadFailed = true
            problem = "Could not read shelf.json. Your files are unchanged. Check the file and reopen NotchDock."
        }
    }

    private func commit(_ next: [ShelfItem]) -> Bool {
        guard !loadFailed else { return false }
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try snapshot.save(encoder.encode(next))
            items = next
            if !importing { problem = nil }
            return true
        } catch CocoaError.fileWriteFileExists {
            problem = "Shelf changed on disk. Reopen NotchDock before making changes."
            return false
        } catch {
            problem = "Could not save the shelf. Check available space and folder permissions."
            return false
        }
    }
}
