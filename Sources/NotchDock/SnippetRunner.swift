import Foundation
import Darwin

struct SnippetResult: Sendable {
    let text: String
    var failed = false
}

enum SnippetRunner {
    // Only the selected runtime can launch. No fork, network or file writes.
    private static let profile = """
    (version 1)
    (deny default)
    (allow process-exec (literal (param "RUNTIME")) (literal (param "HELPER")))
    (allow file-read* (subpath "/System") (subpath "/usr/lib")
        (subpath "/opt/homebrew/Cellar") (subpath "/opt/homebrew/opt")
        (literal "/dev/urandom") (literal "/dev/random") (literal "/dev/null") (literal "/"))
    (allow sysctl-read)
    (allow file-read-metadata)
    """

    private static let sql = """
    import sys, sqlite3
    db = sqlite3.connect(':memory:')
    db.executescript('''
    PRAGMA temp_store = MEMORY;
    CREATE TABLE products(name TEXT, price REAL);
    INSERT INTO products VALUES ('Notebook', 8), ('Pen', 2), ('Bag', 30);
    CREATE TABLE orders(region TEXT, amount REAL);
    INSERT INTO orders VALUES ('North', 30), ('South', 20), ('North', 15);
    ''')
    def run(query):
        cursor = db.execute(query)
        if cursor.description:
            print('  |  '.join(col[0] for col in cursor.description))
            count = 0
            for row in cursor:
                print('  |  '.join('NULL' if cell is None else str(cell) for cell in row))
                count += 1
            if not count: print('(0 rows)')
        elif cursor.rowcount >= 0:
            print(cursor.rowcount, 'rows changed')
    try:
        query = ''
        for char in sys.argv[1]:
            query += char
            if char == ';' and sqlite3.complete_statement(query):
                run(query)
                query = ''
        if query.strip(): run(query)
    except sqlite3.Error as error:
        sys.exit('SQL error: ' + str(error))
    """

    static func run(_ source: String, language: String) async -> SnippetResult {
        guard !Task.isCancelled else { return SnippetResult(text: "Stopped.", failed: true) }
        let worker = Task.detached(priority: .userInitiated) { execute(source, language: language) }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private static func execute(_ source: String, language: String) -> SnippetResult {
        guard source.utf8.count <= 32768, !source.utf8.contains(0) else {
            return SnippetResult(text: "Use up to 32 KB of plain text.", failed: true)
        }
        let binary: String
        let arguments: [String]
        switch language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "python", "python3", "py":
            binary = "python3"
            arguments = ["-I", "-S", "-B", "-u", "-c", source]
        case "sql", "sqlite", "sqlite3":
            binary = "python3"
            arguments = ["-I", "-S", "-B", "-u", "-c", sql, source]
        case "javascript", "js", "node", "node.js":
            binary = "node"
            arguments = ["--jitless", "--no-warnings", "--max-old-space-size=64", "--eval=" + source]
        default:
            return SnippetResult(text: "Set Language to Python, JavaScript or SQL to run this example.", failed: true)
        }
        let runtime = URL(fileURLWithPath: "/opt/homebrew/bin/" + binary)
        guard FileManager.default.isExecutableFile(atPath: runtime.path) else {
            return SnippetResult(text: "Missing runtime at " + runtime.path, failed: true)
        }
        let path = runtime.resolvingSymlinksInPath()
        let helper = binary == "python3" ? path.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Python.app/Contents/MacOS/Python") : path
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.arguments = ["-D", "RUNTIME=" + path.path, "-D", "HELPER=" + helper.path,
                             "-p", profile, runtime.path] + arguments
        process.environment = ["LANG": "en_US.UTF-8", "OPENSSL_CONF": "/dev/null"]
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let fd = pipe.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            return SnippetResult(text: "Could not prepare output.", failed: true)
        }
        guard !Task.isCancelled else { return SnippetResult(text: "Stopped.", failed: true) }
        do { try process.run() } catch {
            return SnippetResult(text: error.localizedDescription, failed: true)
        }
        let deadline = ContinuousClock.now + .seconds(5)
        let limit = 16_384
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        var reason: String?
        while true {
            if Task.isCancelled { reason = "Stopped." }
            if ContinuousClock.now >= deadline { reason = "Stopped after 5 seconds." }
            if output.count > limit { reason = "Output limited to 16 KB." }
            if reason != nil { break }
            // A complete output of exactly 16 KB is valid. Probe one extra byte for overflow.
            let count = read(fd, &buffer, min(buffer.count, limit + 1 - output.count))
            if count > 0 {
                output.append(contentsOf: buffer.prefix(count))
            } else if count == 0 && !process.isRunning {
                break
            } else if count < 0 && errno != EAGAIN && errno != EINTR {
                reason = "Could not read output."
                break
            } else {
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        if reason != nil && process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
        var text = String(decoding: output.prefix(limit), as: UTF8.self)
        if text.last == "\n" { text.removeLast() }
        if let reason { text += (text.isEmpty ? "" : "\n") + reason }
        let failed = reason != nil || process.terminationStatus != 0
        if text.isEmpty { text = failed ? "Exited with status \(process.terminationStatus)." : "Finished with no output." }
        return SnippetResult(text: text, failed: failed)
    }
}
