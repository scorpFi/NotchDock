import Darwin
import Foundation

/// Notes, Shelf and Saved Cards may be open in more than one copy of NotchDock.
/// Compare the last read under a directory lock because an atomic write replaces the file.
struct LocalSnapshot {
    let url: URL
    private var previous: Data?

    init(_ url: URL) { self.url = url }

    mutating func load() throws -> Data {
        let bytes = try Data(contentsOf: url)
        previous = bytes
        return bytes
    }

    mutating func save(_ bytes: Data, restoring: Bool = false, backup: URL? = nil) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let current: Data?
        do { current = try Data(contentsOf: url) }
        catch CocoaError.fileReadNoSuchFile { current = nil }
        guard restoring || current == previous else { throw CocoaError(.fileWriteFileExists) }
        // A restore can replace an unreadable JSON document or newer edits
        // only after preserving the exact bytes in a fresh backup.
        if let current {
            if restoring && backup == nil { throw CocoaError(.fileWriteUnknown) }
            if let backup, restoring || !FileManager.default.fileExists(atPath: backup.path) {
                try current.write(to: backup, options: .withoutOverwriting)
            }
        }
        try bytes.write(to: url, options: .atomic)
        previous = bytes
    }
}
