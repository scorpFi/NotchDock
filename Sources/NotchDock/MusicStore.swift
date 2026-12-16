import AppKit
import Combine
import Foundation
import ImageIO

enum MusicSource: String, Equatable, Sendable {
    case youtubeMusic = "ytmusic"
    case youtube = "youtube"

    var badgeLabel: String {
        switch self {
        case .youtubeMusic: return "YT Music"
        case .youtube: return "YouTube"
        }
    }

    var placeholderLabel: String {
        switch self {
        case .youtubeMusic: return "YT MUSIC"
        case .youtube: return "YOUTUBE"
        }
    }
}

struct NowPlayingSnapshot: Equatable, Sendable {
    let title: String
    let artist: String
    let album: String
    let artworkURL: String?
    let duration: TimeInterval
    let baseElapsedTime: TimeInterval
    let timestamp: Date
    let isPlaying: Bool
    let source: MusicSource
    let tabURL: String?
    let browserBundleID: String?

    func currentElapsed(at now: Date = Date()) -> TimeInterval {
        guard duration.isFinite, duration > 0, baseElapsedTime.isFinite else { return 0 }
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
    let source: String
    let url: String
}

enum ChromeYTMusicBridge {
    enum BridgeResult: Sendable {
        case track(NowPlayingSnapshot)
        case noTab
        case automationDenied
        case jsDisabled
    }

    static func fetchNowPlaying() async -> BridgeResult {
        let browsers = runningBrowsers()
        guard !browsers.isEmpty else { return .noTab }

        let js = """
        (function(){
            const isYTM = location.origin === "https://music.youtube.com";
            if (!isYTM && (!(["https://www.youtube.com", "https://youtube.com", "https://m.youtube.com"].includes(location.origin))
                || location.pathname !== "/watch")) return "";
            const v = document.querySelector("video.html5-main-video") || document.querySelector("video");
            const ms = navigator.mediaSession && navigator.mediaSession.metadata;
            const titleEl = isYTM
                ? document.querySelector("ytmusic-player-bar .title")
                : document.querySelector("h1.ytd-watch-metadata yt-formatted-string, #title h1 yt-formatted-string");
            const bylineEl = isYTM
                ? document.querySelector("ytmusic-player-bar .byline")
                : document.querySelector("#owner #channel-name a, ytd-channel-name a");
            const imgEl = isYTM ? document.querySelector("ytmusic-player-bar img.image") : null;
            let art = (ms && ms.artwork && ms.artwork.length) ? ms.artwork[ms.artwork.length - 1].src : (imgEl ? imgEl.src : "");
            if (!art && !isYTM) {
                const vid = new URLSearchParams(location.search).get("v");
                if (vid) art = "https://i.ytimg.com/vi/" + vid + "/hqdefault.jpg";
            }
            const fallbackTitle = !isYTM ? document.title.replace(/\\s*-\\s*YouTube$/, "").trim() : "";
            const title = (ms && ms.title) || (titleEl ? titleEl.textContent.trim() : "") || fallbackTitle;
            if (!title.trim() || location.href.length > 8192) return "";
            return JSON.stringify({
                title: title.slice(0, 512),
                artist: ((ms && ms.artist) || (bylineEl ? bylineEl.textContent.trim() : "")).slice(0, 512),
                album: ((ms && ms.album) || "").slice(0, 512),
                artworkURL: art && art.length <= 4096 ? art : "",
                isPlaying: v ? (!v.paused && !v.ended) : false,
                currentTime: v && isFinite(v.currentTime) ? v.currentTime : 0,
                duration: v && isFinite(v.duration) ? v.duration : 0,
                source: isYTM ? "ytmusic" : "youtube",
                url: location.href
            });
        })()
        """

        var fallback: NowPlayingSnapshot?
        var lastFailure: BridgeResult? = nil
        for bundleID in browsers {
            guard !Task.isCancelled else { return .noTab }
            let script = """
            tell application id "\(bundleID)"
                set fallbackOut to ""
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u starts with "https://music.youtube.com/" or u starts with "https://www.youtube.com/watch?" or u starts with "https://youtube.com/watch?" or u starts with "https://m.youtube.com/watch?" then
                            set r to execute t javascript \(appleScriptStringLiteral(js))
                            if r contains "\\"isPlaying\\":true" then
                                return r
                            else if r is not "" and (fallbackOut is "" or (u starts with "https://music.youtube.com/" and fallbackOut does not contain "\\"source\\":\\"ytmusic\\"")) then
                                set fallbackOut to r
                            end if
                        end if
                    end repeat
                end repeat
                if fallbackOut is not "" then return fallbackOut
                return "__NO_TAB__"
            end tell
            """
            let (text, status) = await runOsaScript(script)
            guard status == 0 else {
                let error = classifyError(text)
                if case .noTab = error { continue }
                lastFailure = error
                continue
            }
            guard let snapshot = decode(text, browser: bundleID) else { continue }
            if snapshot.isPlaying { return .track(snapshot) }
            if fallback == nil || snapshot.source == .youtubeMusic { fallback = snapshot }
        }
        if let fallback { return .track(fallback) }
        return lastFailure ?? .noTab
    }

    static func source(for url: URL) -> MusicSource? {
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased() else { return nil }
        if host == "music.youtube.com" { return .youtubeMusic }
        if ["www.youtube.com", "youtube.com", "m.youtube.com"].contains(host),
           url.path == "/watch" { return .youtube }
        return nil
    }

    static func decode(_ text: String, browser: String) -> NowPlayingSnapshot? {
        guard let data = text.data(using: .utf8),
              let payload = try? JSONDecoder().decode(YTMusicPayload.self, from: data),
              let url = URL(string: payload.url), let source = source(for: url),
              source.rawValue == payload.source, payload.url.utf8.count <= 8192,
              !payload.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (0...Double(Int32.max)).contains(payload.duration), payload.currentTime.isFinite else {
            return nil
        }
        return NowPlayingSnapshot(
            title: payload.title.trimmingCharacters(in: .whitespacesAndNewlines),
            artist: payload.artist.replacingOccurrences(of: " - Topic", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines),
            album: payload.album.trimmingCharacters(in: .whitespacesAndNewlines),
            artworkURL: MusicArtwork.validURL(payload.artworkURL)?.absoluteString,
            duration: payload.duration,
            baseElapsedTime: min(max(0, payload.currentTime), payload.duration),
            timestamp: Date(),
            isPlaying: payload.isPlaying,
            source: source,
            tabURL: payload.url,
            browserBundleID: browser
        )
    }

    static func runPlayerJS(_ js: String, preferredBundleID: String?, preferredURL: String?) async {
        // A closed or navigated tab must never redirect controls to a different video.
        guard let bundleID = preferredBundleID, runningBrowsers().contains(bundleID),
              let target = preferredURL, let url = URL(string: target), source(for: url) != nil,
              let encoded = try? JSONEncoder().encode(target) else { return }
        let expected = String(decoding: encoded, as: UTF8.self)
        let guarded = "if (location.href === \(expected)) { \(js) }"
        let script = """
        tell application id "\(bundleID)"
            repeat with w in windows
                repeat with t in tabs of w
                    considering case
                        if URL of t is \(appleScriptStringLiteral(target)) then
                            execute t javascript \(appleScriptStringLiteral(guarded))
                            return "OK"
                        end if
                    end considering
                end repeat
            end repeat
            return "__NO_TAB__"
        end tell
        """
        _ = await runOsaScript(script)
    }

    /// Chromium browsers that support Chrome's AppleScript dictionary (incl. "execute javascript").
    private static let supportedBrowserIDs = [
        "at.studio.AsideBrowser",   // Aside
        "com.google.Chrome",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "company.thebrowser.Browser" // Arc
    ]

    private static func runningBrowsers() -> [String] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        return supportedBrowserIDs.filter { running.contains($0) }
    }

    private static func classifyError(_ stderr: String) -> BridgeResult {
        let lowerErr = stderr.lowercased()
        if lowerErr.contains("not authorized") || lowerErr.contains("-1743") { return .automationDenied }
        if lowerErr.contains("javascript through applescript is turned off") || lowerErr.contains("allow javascript from apple events") { return .jsDisabled }
        return .noTab
    }

    private static func appleScriptStringLiteral(_ str: String) -> String {
        let escaped = str
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        return "\"\(escaped)\""
    }

    private static func runOsaScript(_ source: String) async -> (String, Int32) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source]
                continuation.resume(returning: readOutput(from: process))
            }
        }
    }

    // Drain the pipe before waiting for exit. A blocked browser or oversized response
    // must not permanently lock out subsequent player updates.
    static func readOutput(from process: Process, timeout: TimeInterval = 8) -> (String, Int32) {
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let expiry = DispatchWorkItem {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: expiry)
            defer { expiry.cancel() }
            var data = Data()
            while let chunk = try pipe.fileHandleForReading.read(upToCount: 16_384), !chunk.isEmpty {
                guard data.count + chunk.count <= 131_072 else {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    process.waitUntilExit()
                    return ("Output too large", -1)
                }
                data.append(chunk)
            }
            process.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return (text, process.terminationStatus)
        } catch {
            if process.isRunning { process.terminate() }
            return (error.localizedDescription, -1)
        }
    }
}

enum MusicArtwork {
    static func validURL(_ string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme == "https",
              url.user == nil, url.password == nil, url.port == nil, let host = url.host?.lowercased(),
              ["ytimg.com", "googleusercontent.com", "ggpht.com"].contains(where: {
                  host == $0 || host.hasSuffix("." + $0)
              }) else { return nil }
        return url
    }

    static func thumbnail(_ url: URL) async throws -> CGImage {
        let request = URLRequest(url: url, timeoutInterval: 10)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let limit = 4 * 1024 * 1024
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              validURL(http.url?.absoluteString) != nil, response.expectedContentLength <= limit,
              response.mimeType?.hasPrefix("image/") == true else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 400,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw URLError(.cannotDecodeContentData)
        }
        return image
    }
}

@MainActor
final class MusicStore: ObservableObject {
    @Published private(set) var nowPlaying: NowPlayingSnapshot?
    @Published private(set) var artworkImage: NSImage?
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var connectionIssue: MusicConnectionIssue = .none

    private var lastArtworkURL: URL?
    private var retryArtworkAfter = Date.distantPast
    private var artworkTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var fetchTask: Task<Void, Never>?
    private var delayedRefresh: Task<Void, Never>?
    private let automaticRefresh: Bool
    private let artworkLoader: @Sendable (URL) async throws -> CGImage

    init(automaticRefresh: Bool = true,
         artworkLoader: @escaping @Sendable (URL) async throws -> CGImage = MusicArtwork.thumbnail) {
        self.automaticRefresh = automaticRefresh
        self.artworkLoader = artworkLoader
        updatePolling()
        if shouldPoll { refresh() }
    }

    deinit {
        pollTask?.cancel()
        fetchTask?.cancel()
        delayedRefresh?.cancel()
        artworkTask?.cancel()
    }

    var drawerVisible = false {
        didSet { if drawerVisible != oldValue { updatePolling() } }
    }

    private var shouldPoll: Bool {
        automaticRefresh && (drawerVisible || UserDefaults.standard.bool(forKey: "showMusic"))
    }

    private func updatePolling() {
        pollTask?.cancel()
        guard shouldPoll else {
            fetchTask?.cancel()
            fetchTask = nil
            delayedRefresh?.cancel()
            return
        }
        pollTask = Task { [weak self] in
            var step = 0
            while let visible = self?.drawerVisible, !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(visible ? 1 : 15)) } catch { return }
                guard let self, self.shouldPoll else { return }
                if visible, let track = self.nowPlaying, track.isPlaying {
                    self.currentTime = track.currentElapsed()
                }
                step += 1
                if !visible || step.isMultiple(of: 2) { self.refresh() }
            }
        }
    }

    func refresh() {
        guard fetchTask == nil else { return }
        fetchTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let result = await ChromeYTMusicBridge.fetchNowPlaying()
            guard !Task.isCancelled, let self else { return }
            self.fetchTask = nil
            self.apply(result)
        }
    }

    func apply(_ result: ChromeYTMusicBridge.BridgeResult) {
        let issue: MusicConnectionIssue
        switch result {
        case .track(let snapshot):
            if connectionIssue != .none { connectionIssue = .none }
            nowPlaying = snapshot
            currentTime = snapshot.currentElapsed()
            loadArtworkIfNeeded(urlString: snapshot.artworkURL)
            return
        case .noTab: issue = .none
        case .automationDenied: issue = .automationDenied
        case .jsDisabled: issue = .jsFromAppleEventsDisabled
        }
        if issue != connectionIssue { connectionIssue = issue }
        if nowPlaying != nil { nowPlaying = nil }
        if currentTime != 0 { currentTime = 0 }
        loadArtworkIfNeeded(urlString: nil)
    }

    func togglePlayPause() {
        let targetBundle = nowPlaying?.browserBundleID
        let targetURL = nowPlaying?.tabURL
        let js = """
        (function(){
            const btn = document.querySelector("ytmusic-player-bar .play-pause-button, .ytp-play-button");
            if (btn) { btn.click(); return; }
            const v = document.querySelector("video.html5-main-video") || document.querySelector("video");
            if (v) { if (v.paused) v.play(); else v.pause(); }
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js, preferredBundleID: targetBundle, preferredURL: targetURL)
            scheduleDelayedRefresh()
        }
    }

    func nextTrack() {
        let targetBundle = nowPlaying?.browserBundleID
        let targetURL = nowPlaying?.tabURL
        let js = """
        (function(){
            const btn = document.querySelector("ytmusic-player-bar .next-button, .ytp-next-button");
            if (btn) btn.click();
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js, preferredBundleID: targetBundle, preferredURL: targetURL)
            scheduleDelayedRefresh()
        }
    }

    func previousTrack() {
        let targetBundle = nowPlaying?.browserBundleID
        let targetURL = nowPlaying?.tabURL
        let js = """
        (function(){
            const btn = document.querySelector("ytmusic-player-bar .previous-button, .ytp-prev-button");
            if (btn && btn.getAttribute("aria-disabled") !== "true") { btn.click(); return; }
            const v = document.querySelector("video.html5-main-video") || document.querySelector("video");
            if (v) v.currentTime = 0;
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js, preferredBundleID: targetBundle, preferredURL: targetURL)
            scheduleDelayedRefresh()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard seconds.isFinite, let track = nowPlaying, track.duration.isFinite, track.duration > 0 else { return }
        let clamped = min(max(0, seconds), track.duration)
        let targetBundle = track.browserBundleID
        let targetURL = track.tabURL
        currentTime = clamped
        let js = """
        (function(){
            const v = document.querySelector("video.html5-main-video") || document.querySelector("video");
            if (v) v.currentTime = \(clamped);
        })()
        """
        Task {
            await ChromeYTMusicBridge.runPlayerJS(js, preferredBundleID: targetBundle, preferredURL: targetURL)
            scheduleDelayedRefresh()
        }
    }

    func openCurrentSource() {
        if let urlStr = nowPlaying?.tabURL, let url = URL(string: urlStr), ChromeYTMusicBridge.source(for: url) != nil {
            NSWorkspace.shared.open(url)
            return
        }
        openYouTubeMusic()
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
        let url = MusicArtwork.validURL(urlString)
        if url != lastArtworkURL {
            artworkTask?.cancel()
            artworkTask = nil
            lastArtworkURL = url
            if artworkImage != nil { artworkImage = nil }
            retryArtworkAfter = .distantPast
        }
        guard let url, artworkImage == nil, artworkTask == nil, Date() >= retryArtworkAfter else { return }
        artworkTask = Task { [weak self, artworkLoader] in
            let image = try? await artworkLoader(url)
            guard !Task.isCancelled, let self, self.lastArtworkURL == url else { return }
            self.artworkTask = nil
            if let image {
                self.artworkImage = NSImage(cgImage: image, size: .zero)
            } else {
                self.retryArtworkAfter = Date().addingTimeInterval(15)
            }
        }
    }

    private func scheduleDelayedRefresh() {
        guard shouldPoll else { return }
        delayedRefresh?.cancel()
        delayedRefresh = Task { [weak self] in
            for wait in [250, 650] {
                do { try await Task.sleep(for: .milliseconds(wait)) } catch { return }
                guard self?.shouldPoll == true else { return }
                self?.refresh()
            }
        }
    }
}
