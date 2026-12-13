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

    private let storageURL: URL
    private let shelfFilesDirectory: URL
    private var thumbnailCache: [String: NSImage] = [:]

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("NotchDock", isDirectory: true)
        self.storageURL = dir.appendingPathComponent("shelf.json")
        self.shelfFilesDirectory = dir.appendingPathComponent("ShelfFiles", isDirectory: true)
        loadItems()
    }

    func addFiles(_ urls: [URL]) {
        var changed = false
        for rawURL in urls {
            let sourceURL = rawURL.standardizedFileURL
            guard sourceURL.isFileURL, FileManager.default.fileExists(atPath: sourceURL.path) else { continue }

            // Ignore files already inside NotchDock's own permanent shelf vault
            if isManagedPath(sourceURL.path) {
                continue
            }

            // If the same source file is dropped again, refresh its stored copy in place
            if let existingIndex = items.firstIndex(where: { $0.originalPath == sourceURL.path }) {
                let existing = items[existingIndex]
                if let storedURL = storeCopy(from: sourceURL, id: existing.id) {
                    thumbnailCache.removeValue(forKey: existing.path)
                    let updated = ShelfItem(
                        id: existing.id,
                        url: storedURL,
                        originalPath: sourceURL.path,
                        addedAt: Date()
                    )
                    items.remove(at: existingIndex)
                    items.insert(updated, at: 0)
                    changed = true
                }
                continue
            }

            let newID = UUID()
            if let storedURL = storeCopy(from: sourceURL, id: newID) {
                items.insert(ShelfItem(id: newID, url: storedURL, originalPath: sourceURL.path), at: 0)
                changed = true
            }
        }
        if changed {
            persist()
        }
    }

    func removeItem(id: UUID) {
        let removed = items.filter { $0.id == id }
        for item in removed {
            thumbnailCache.removeValue(forKey: item.path)
            deleteManagedStorage(for: item)
        }
        items.removeAll { $0.id == id }
        persist()
    }

    func clearAll() {
        for item in items {
            deleteManagedStorage(for: item)
        }
        items.removeAll()
        thumbnailCache.removeAll()
        persist()
    }

    func pruneMissingFiles() {
        let before = items.count
        let missing = items.filter { !FileManager.default.fileExists(atPath: $0.path) }
        for item in missing {
            thumbnailCache.removeValue(forKey: item.path)
        }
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

    private func isManagedPath(_ path: String) -> Bool {
        let managedRoot = shelfFilesDirectory.standardizedFileURL.path
        let candidate = URL(fileURLWithPath: path).standardizedFileURL.path
        return candidate.hasPrefix(managedRoot + "/")
    }

    private func storeCopy(from sourceURL: URL, id: UUID) -> URL? {
        let fm = FileManager.default
        let itemDir = shelfFilesDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        let destURL = itemDir.appendingPathComponent(sourceURL.lastPathComponent)
        let stagingURL = itemDir.appendingPathComponent(".staging-\(UUID().uuidString)")

        do {
            try fm.createDirectory(at: itemDir, withIntermediateDirectories: true)
            try fm.copyItem(at: sourceURL, to: stagingURL)
            if fm.fileExists(atPath: destURL.path) {
                try fm.removeItem(at: destURL)
            }
            try fm.moveItem(at: stagingURL, to: destURL)
            return destURL
        } catch {
            try? fm.removeItem(at: stagingURL)
            return nil
        }
    }

    private func deleteManagedStorage(for item: ShelfItem) {
        guard isManagedPath(item.path) else { return }
        let fm = FileManager.default
        let parentDir = item.url.deletingLastPathComponent()
        if parentDir.lastPathComponent == item.id.uuidString,
           parentDir.deletingLastPathComponent().standardizedFileURL.path == shelfFilesDirectory.standardizedFileURL.path {
            try? fm.removeItem(at: parentDir)
        } else {
            try? fm.removeItem(at: item.url)
        }
    }

    private func loadItems() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([ShelfItem].self, from: data)

            var migratedItems: [ShelfItem] = []
            var didMutate = false

            for item in decoded {
                guard FileManager.default.fileExists(atPath: item.path) else {
                    didMutate = true
                    continue
                }
                if isManagedPath(item.path) {
                    migratedItems.append(item)
                } else if let storedURL = storeCopy(from: item.url, id: item.id) {
                    migratedItems.append(
                        ShelfItem(
                            id: item.id,
                            url: storedURL,
                            originalPath: item.originalPath ?? item.path,
                            addedAt: item.addedAt
                        )
                    )
                    didMutate = true
                } else {
                    migratedItems.append(item)
                }
            }

            items = migratedItems
            if didMutate {
                persist()
            }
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
