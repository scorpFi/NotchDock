// No browser, network or music playback is used in these checks.
import AppKit
import Foundation

@main struct MusicCheck {
    private static func read(_ executable: String, _ arguments: [String], timeout: TimeInterval = 3) -> (String, Int32) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        return ChromeYTMusicBridge.readOutput(from: process, timeout: timeout)
    }

    @MainActor static func main() async throws {
        let large = String(repeating: "x", count: 98_304)
        let output = read("/usr/bin/printf", ["%s", large])
        precondition(output.1 == 0 && output.0 == large)
        precondition(read("/usr/bin/yes", []).0 == "Output too large")
        let start = ContinuousClock.now
        precondition(read("/bin/sleep", ["5"], timeout: 0.15).1 != 0)
        precondition(ContinuousClock.now - start < .seconds(3))

        for text in ["https://www.youtube.com.example.com/watch?v=abc",
                     "https://example.org/?q=https://music.youtube.com",
                     "https://example.org/youtube.com/watch",
                     "https://music.youtube.com@example.org/", "file:///youtube.com/watch",
                     "https://www.youtube.com/watchlist"] {
            precondition(ChromeYTMusicBridge.source(for: URL(string: text)!) == nil)
        }
        precondition(ChromeYTMusicBridge.source(for: URL(string: "https://music.youtube.com/")!) == .youtubeMusic)
        precondition(MusicArtwork.validURL("https://i.ytimg.com.example.org/vi/video.jpg") == nil)
        precondition(MusicArtwork.validURL("file:///tmp/image.png") == nil)
        let raw = """
        {"title":" Album ","artist":"Fixture - Topic","album":"Sample","artworkURL":"https://i.ytimg.com/vi/abc/default.jpg","duration":60,"currentTime":100,"isPlaying":false,"source":"youtube","url":"https://www.youtube.com/watch?v=abc"}
        """
        let first = ChromeYTMusicBridge.decode(raw, browser: "fixture")!
        precondition(first.artist == "Fixture" && first.title == "Album" && first.currentElapsed() == 60)
        precondition(ChromeYTMusicBridge.decode(raw.replacingOccurrences(of: "60", with: "1e100"), browser: "fixture") == nil)
        precondition(ChromeYTMusicBridge.decode(raw.replacingOccurrences(of: "www.youtube.com", with: "www.example.org"), browser: "fixture") == nil)
        let second = ChromeYTMusicBridge.decode(raw.replacingOccurrences(of: "abc", with: "def"), browser: "fixture")!
        let music = MusicStore(automaticRefresh: false) { url in
            if url.path.contains("/def/") { try await Task.sleep(for: .seconds(5)) }
            let ctx = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            return ctx.makeImage()!
        }
        music.apply(.track(first))
        for _ in 0..<100 where music.artworkImage == nil { try await Task.sleep(for: .milliseconds(10)) }
        precondition(music.artworkImage != nil)
        music.seek(to: .nan)
        precondition(music.currentTime == 60)
        music.apply(.track(second))
        precondition(music.artworkImage == nil)
        music.apply(.automationDenied)
        precondition(music.nowPlaying == nil && music.artworkImage == nil && music.currentTime == 0)
        precondition(music.connectionIssue == .automationDenied)
        music.apply(.noTab)
        precondition(music.connectionIssue == .none)
        print("Music pipe backpressure, timeout, URL validation, timing and artwork transitions passed")
    }
}
