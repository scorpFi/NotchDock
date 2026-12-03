import AppKit
import Combine
import Foundation

struct NowPlayingSnapshot: Equatable, Sendable {
    let title: String
    let artist: String
    let album: String
    let artworkURL: String?
    let duration: TimeInterval
    let baseElapsedTime: TimeInterval
    let timestamp: Date
    let isPlaying: Bool

    func currentElapsed(at now: Date = Date()) -> TimeInterval {
        guard duration > 0 else { return 0 }
        let raw: TimeInterval
        if isPlaying {
            raw = baseElapsedTime + max(0, now.timeIntervalSince(timestamp))
        } else {
            raw = baseElapsedTime
        }
        return min(max(0, raw), duration)
    }
}

enum MusicConnectionIssue: Equatable {
    case none
    case automationDenied
    case jsFromAppleEventsDisabled
}

private struct YTMusicPayload: Decodable {
    let title: String
    let artist: String
    let album: String
    let artworkURL: String
    let isPlaying: Bool
    let currentTime: Double
    let duration: Double
}

private enum ChromeYTMusicBridge {
    enum BridgeResult: Sendable {
        case track(NowPlayingSnapshot)
        case noTab
        case automationDenied
        case jsDisabled
    }

    static func fetchNowPlaying() async -> BridgeResult {
        guard isChromeRunning() else { return .noTab }

        let js = """
        (function(){
            const v = document.querySelector("video");
            const ms = navigator.mediaSession && navigator.mediaSession.metadata;
            const titleEl = document.querySelector("ytmusic-player-bar .title");
            const bylineEl = document.querySelector("ytmusic-player-bar .byline");
            const imgEl = document.querySelector("ytmusic-player-bar img.image");
            const art = (ms && ms.artwork && ms.artwork.length) ? ms.artwork[ms.artwork.length - 1].src : (imgEl ? imgEl.src : "");
            return JSON.stringify({
                title: (ms && ms.title) || (titleEl ? titleEl.textContent.trim() : ""),
                artist: (ms && ms.artist) || (bylineEl ? bylineEl.textContent.trim() : ""),
                album: (ms && ms.album) || "",
                artworkURL: art || "",
                isPlaying: v ? (!v.paused && !v.ended) : false,
                currentTime: v && isFinite(v.currentTime) ? v.currentTime : 0,
                duration: v && isFinite(v.duration) ? v.duration : 0
            });
        })()
        """

        let script = """
        tell application "Google Chrome"
            repeat with w in windows
                repeat with t in tabs of w
                    if URL of t contains "music.youtube.com" then
                        return execute t javascript \(appleScriptStringLiteral(js))
                    end if
                end repeat
            end repeat
            return "__NO_TAB__"
        end tell
        """

        let (output, stderr, exitCode) = await runOsaScript(script)
        if exitCode != 0 {
            let lowerErr = stderr.lowercased()
            if lowerErr.contains("not authorized") || lowerErr.contains("-1743") {
                return .automationDenied
            }
            if lowerErr.contains("javascript through applescript is turned off") || lowerErr.contains("allow javascript from apple events") {
                return .jsDisabled
            }
            return .noTab
        }

        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "__NO_TAB__",
              let data = trimmed.data(using: .utf8),
              let payload = try? JSONDecoder().decode(YTMusicPayload.self, from: data),
              !payload.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .noTab
        }

        let cleanedArtist = payload.artist
            .replacingOccurrences(of: " - Topic", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let snapshot = NowPlayingSnapshot(
            title: payload.title.trimmingCharacters(in: .whitespacesAndNewlines),
            artist: cleanedArtist,
            album: payload.album.trimmingCharacters(in: .whitespacesAndNewlines),
            artworkURL: payload.artworkURL.isEmpty ? nil : payload.artworkURL,
            duration: payload.duration,
            baseElapsedTime: payload.currentTime,
            timestamp: Date(),
            isPlaying: payload.isPlaying
        )
        return .track(snapshot)
    }

    static func runPlayerJS(_ js: String) async {
        guard isChromeRunning() else { return }
        let script = """
        tell application "Google Chrome"
            repeat with w in windows
                repeat with t in tabs of w
                    if URL of t contains "music.youtube.com" then
                        execute t javascript \(appleScriptStringLiteral(js))
                        return "OK"
                    end if
                end repeat
            end repeat
        end tell
        """
        _ = await runOsaScript(script)
    }

    private static func isChromeRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == "com.google.Chrome"
        }
    }

    private static func appleScriptStringLiteral(_ str: String) -> String {
        let escaped = str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        return "\"\(escaped)\""
    }

    private static func runOsaScript(_ source: String) async -> (stdout: String, stderr: String, exitCode: Int32) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                proc.arguments = ["-e", source]

                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                do {
                    try proc.run()
                    proc.waitUntilExit()
                    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                    let outStr = String(data: outData, encoding: .utf8) ?? ""
                    let errStr = String(data: errData, encoding: .utf8) ?? ""
                    continuation.resume(returning: (outStr, errStr, proc.terminationStatus))
                } catch {
                    continuation.resume(returning: ("", error.localizedDescription, -1))
                }
            }
        }
    }
}

@MainActor
final class MusicStore: ObservableObject {
    @Published private(set) var nowPlaying: NowPlayingSnapshot?
    @Published private(set) var artworkImage: NSImage?
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var connectionIssue: MusicConnectionIssue = .none

    private var lastArtworkURL: String?
    private var tickTimer: Timer?
    private var refreshCounter: Int = 0
    private var isFetching: Bool = false

    init() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let track = self.nowPlaying {
                    self.currentTime = track.currentElapsed()
                }
                self.refreshCounter += 1
                if self.refreshCounter >= 2 {
                    self.refreshCounter = 0
                    self.refresh()
                }
            }
        }
        if let tickTimer {
            RunLoop.main.add(tickTimer, forMode: .common)
        }

        refresh()
    }

    func refresh() {
        guard !isFetching else { return }
        isFetching = true

        Task { [weak self] in
            let result = await ChromeYTMusicBridge.fetchNowPlaying()
            guard let self else { return }
            self.isFetching = false

            switch result {
            case .track(let snapshot):
                self.connectionIssue = .none
                self.nowPlaying = snapshot
                self.currentTime = snapshot.currentElapsed()
                self.loadArtworkIfNeeded(urlString: snapshot.artworkURL)
            case .noTab:
                self.connectionIssue = .none
                self.nowPlaying = nil
                self.currentTime = 0
            case .automationDenied:
                self.connectionIssue = .automationDenied
                self.nowPlaying = nil
            case .jsDisabled:
                self.connectionIssue = .jsFromAppleEventsDisabled
                self.nowPlaying = nil
            }
        }
    }

    func togglePlayPause() {
        let js = """
        (function(){
            const btn = document.querySelector("ytmusic-player-bar .play-pause-button");
            if (btn) { btn.click(); return; }
            const v = document.querySelector("video");
            if (v) { if (v.paused) v.play(); else v.pause(); }
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js)
            scheduleDelayedRefresh()
        }
    }

    func nextTrack() {
        let js = """
        (function(){
            const btn = document.querySelector("ytmusic-player-bar .next-button");
            if (btn) btn.click();
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js)
            scheduleDelayedRefresh()
        }
    }

    func previousTrack() {
        let js = """
        (function(){
            const btn = document.querySelector("ytmusic-player-bar .previous-button");
            if (btn) btn.click();
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js)
            scheduleDelayedRefresh()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let track = nowPlaying, track.duration > 0 else { return }
        let clamped = min(max(0, seconds), track.duration)
        currentTime = clamped
        let js = """
        (function(){
            const v = document.querySelector("video");
            if (v) v.currentTime = \(clamped);
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js)
            scheduleDelayedRefresh()
        }
    }

    func openYouTubeMusic() {
        if let url = URL(string: "https://music.youtube.com") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    private func loadArtworkIfNeeded(urlString: String?) {
        guard let urlString, !urlString.isEmpty else {
            lastArtworkURL = nil
            artworkImage = nil
            return
        }
        guard urlString != lastArtworkURL else { return }
        lastArtworkURL = urlString

        guard let url = URL(string: urlString) else { return }
        Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let image = NSImage(data: data)
                await MainActor.run {
                    guard let self, self.lastArtworkURL == urlString else { return }
                    self.artworkImage = image
                }
            } catch {
                // Keep fallback artwork on download failure
            }
        }
    }

    private func scheduleDelayedRefresh() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refresh()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.refresh()
        }
    }
}
