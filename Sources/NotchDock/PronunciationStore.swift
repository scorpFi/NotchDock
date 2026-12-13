import AppKit
import AVFoundation
import CoreServices
import Foundation
import UniformTypeIdentifiers

enum PronunciationSpeed: String, CaseIterable, Identifiable, Sendable {
    case slow
    case steady
    case natural

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slow: return "Slow"
        case .steady: return "Steady"
        case .natural: return "Natural"
        }
    }

    var rate: Float {
        switch self {
        case .slow: return 0.72
        case .steady: return 0.87
        case .natural: return 1.0
        }
    }
}

struct DailyWordEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String { word.lowercased() }
    var word: String
    var ipa: String
    var meaning: String
    var sentence: String
    var chosenDate: String
    var practiceCount: Int
    var lastPracticedDate: String
    var imageFileName: String?
}

private enum OfflineDictionary {
    static func define(_ rawWord: String) -> String? {
        let trimmed = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n") else { return nil }
        let cfString = trimmed as CFString
        let range = CFRange(location: 0, length: trimmed.utf16.count)
        guard let raw = DCSCopyTextDefinition(nil, cfString, range)?.takeRetainedValue() as String? else {
            return nil
        }
        return cleanDefinition(raw, for: trimmed)
    }

    private static func cleanDefinition(_ raw: String, for word: String) -> String? {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\u{2014}", with: " - ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }

        var body = normalized
        for marker in ["DERIVATIVES", "ORIGIN", "PHRASES", "USAGE"] {
            if let range = body.range(of: marker) {
                body = String(body[..<range.lowerBound])
            }
        }

        if let firstBar = body.firstIndex(of: "|"),
           let secondBar = body[body.index(after: firstBar)...].firstIndex(of: "|") {
            body = String(body[body.index(after: secondBar)...])
        } else if body.lowercased().hasPrefix(word.lowercased()) {
            body = String(body.dropFirst(word.count))
        }

        let collapsed = body
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        guard !collapsed.isEmpty else { return nil }

        var concise = collapsed
        if let secondSense = concise.range(of: " 2 "),
           concise.distance(from: concise.startIndex, to: secondSense.lowerBound) > 35 {
            concise = String(concise[..<secondSense.lowerBound])
        }
        if concise.count > 200 {
            let cut = concise.index(concise.startIndex, offsetBy: 200)
            if let lastSpace = concise[..<cut].lastIndex(of: " ") {
                concise = String(concise[..<lastSpace]) + "..."
            } else {
                concise = String(concise[..<cut]) + "..."
            }
        }
        return concise.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor
final class PronunciationStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    enum PlaybackState: Equatable {
        case idle
        case generating(target: String)
        case playing(target: String)
        case failed(String)
    }

    private static let voiceKey = "Pronunciation.BritishVoice"
    private static let speedKey = "Pronunciation.Speed"
    private static let currentWordKey = "Pronunciation.DailyWord.Current"
    private static let pastWordsKey = "Pronunciation.DailyWord.Past"
    private static let maxPastWords = 40

    @Published private(set) var currentWord: DailyWordEntry?
    @Published private(set) var pastWords: [DailyWordEntry] = []

    @Published var selectedVoice: BritishVoice {
        didSet {
            defaults.set(selectedVoice.rawValue, forKey: Self.voiceKey)
        }
    }
    @Published var selectedSpeed: PronunciationSpeed {
        didSet {
            defaults.set(selectedSpeed.rawValue, forKey: Self.speedKey)
        }
    }
    @Published private(set) var playbackState: PlaybackState = .idle
    @Published private(set) var isModelAvailable: Bool

    private let defaults = UserDefaults.standard
    private let speech: NeuralSpeech
    private let imagesDirectory: URL
    private var imageCache: [String: NSImage] = [:]
    private var requestCounter = 0
    private var activeRequest: (id: Int, target: String, cancellation: SpeechCancellation)?
    private var player: AVAudioPlayer?

    var isBusy: Bool {
        switch playbackState {
        case .generating, .playing: return true
        case .idle, .failed: return false
        }
    }

    var activeTarget: String? {
        switch playbackState {
        case .generating(let target), .playing(let target): return target
        case .idle, .failed: return nil
        }
    }

    override init() {
        let savedVoice = UserDefaults.standard.string(forKey: Self.voiceKey)
            .flatMap(BritishVoice.init(rawValue:)) ?? .emma
        let savedSpeed = UserDefaults.standard.string(forKey: Self.speedKey)
            .flatMap(PronunciationSpeed.init(rawValue:)) ?? .natural

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.imagesDirectory = appSupport
            .appendingPathComponent("NotchDock", isDirectory: true)
            .appendingPathComponent("WordImages", isDirectory: true)

        let folder = Self.resolveModelFolder()
        self.selectedVoice = savedVoice
        self.selectedSpeed = savedSpeed
        self.isModelAvailable = folder != nil
        self.speech = NeuralSpeech(modelFolder: folder)
        super.init()

        loadSavedWords()
        refreshDayRollover()
    }

    // MARK: - Daily Word Management

    func lookup(word rawWord: String, completion: @escaping @MainActor (String, String) -> Void) {
        let trimmed = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion("", "")
            return
        }
        let meaning = OfflineDictionary.define(trimmed) ?? ""
        speech.ipa(for: trimmed) { ipa in
            let formattedIPA = ipa ?? ""
            Task { @MainActor in
                completion(formattedIPA, meaning)
            }
        }
    }

    func saveDailyWord(
        word rawWord: String,
        meaning rawMeaning: String,
        sentence rawSentence: String,
        imageFileName: String? = nil
    ) {
        let trimmed = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let suppliedMeaning = rawMeaning.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedMeaning = suppliedMeaning.isEmpty ? (OfflineDictionary.define(trimmed) ?? "") : suppliedMeaning
        let resolvedSentence = rawSentence.trimmingCharacters(in: .whitespacesAndNewlines)

        speech.ipa(for: trimmed) { [weak self] ipa in
            let resolvedIPA = ipa ?? ""
            Task { @MainActor [weak self] in
                self?.commitDailyWord(
                    word: trimmed,
                    ipa: resolvedIPA,
                    meaning: resolvedMeaning,
                    sentence: resolvedSentence,
                    imageFileName: imageFileName
                )
            }
        }
    }

    func selectPastWord(_ entry: DailyWordEntry) {
        stop()
        pastWords.removeAll { $0.word.caseInsensitiveCompare(entry.word) == .orderedSame }
        if let existing = currentWord {
            archive(existing)
        }
        let today = Self.todayStamp()
        var restored = entry
        restored.chosenDate = today
        restored.practiceCount = 0
        restored.lastPracticedDate = today
        currentWord = restored
        persistWords()
    }

    func deletePastWord(_ entry: DailyWordEntry) {
        pastWords.removeAll { $0.word.caseInsensitiveCompare(entry.word) == .orderedSame }
        persistWords()
        cleanupUnusedImage(entry.imageFileName)
    }

    // MARK: - Word Images

    func imageURL(for fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty else { return nil }
        return imagesDirectory.appendingPathComponent(fileName)
    }

    func image(for fileName: String?) -> NSImage? {
        guard let fileName, !fileName.isEmpty else { return nil }
        if let cached = imageCache[fileName] {
            return cached
        }
        guard let url = imageURL(for: fileName),
              let loaded = NSImage(contentsOf: url) else {
            return nil
        }
        imageCache[fileName] = loaded
        return loaded
    }

    func openImage(for fileName: String?) {
        guard let url = imageURL(for: fileName),
              FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.open(url)
    }

    func setCurrentWordImage(_ fileName: String?) {
        guard var entry = currentWord else { return }
        let previous = entry.imageFileName
        guard previous != fileName else { return }
        entry.imageFileName = fileName
        currentWord = entry
        persistWords()
        cleanupUnusedImage(previous)
    }

    func pickImageFromPanel() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Choose Image"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else {
            return nil
        }
        return storeImage(from: url)
    }

    func storeImageFromPasteboard() -> String? {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            for url in urls where isSupportedImageURL(url) {
                if let stored = storeImage(from: url) {
                    return stored
                }
            }
        }
        if let image = NSImage(pasteboard: pasteboard) {
            return storeImage(image)
        }
        return nil
    }

    func storeImage(from sourceURL: URL) -> String? {
        let standardized = sourceURL.standardizedFileURL
        guard standardized.isFileURL,
              FileManager.default.fileExists(atPath: standardized.path),
              let loaded = NSImage(contentsOf: standardized) else {
            return nil
        }

        let fm = FileManager.default
        let rawExt = standardized.pathExtension.lowercased()
        let ext = Self.supportedImageExtensions.contains(rawExt) ? rawExt : "png"
        let fileName = "\(UUID().uuidString).\(ext)"
        let destURL = imagesDirectory.appendingPathComponent(fileName)

        do {
            try fm.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
            if Self.supportedImageExtensions.contains(rawExt) {
                try fm.copyItem(at: standardized, to: destURL)
            } else if let pngData = pngData(from: loaded) {
                try pngData.write(to: destURL, options: .atomic)
            } else {
                return nil
            }
            imageCache[fileName] = loaded
            return fileName
        } catch {
            return nil
        }
    }

    func storeImage(_ image: NSImage) -> String? {
        guard let data = pngData(from: image) else { return nil }
        let fileName = "\(UUID().uuidString).png"
        let destURL = imagesDirectory.appendingPathComponent(fileName)
        do {
            try FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
            try data.write(to: destURL, options: .atomic)
            imageCache[fileName] = image
            return fileName
        } catch {
            return nil
        }
    }

    func extractDroppedImage(
        from providers: [NSItemProvider],
        completion: @escaping @MainActor (String?) -> Void
    ) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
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
                    guard let url = resolvedURL else {
                        Task { @MainActor in completion(nil) }
                        return
                    }
                    Task { @MainActor [weak self] in
                        let stored = self?.storeImage(from: url)
                        completion(stored)
                    }
                }
                return true
            }

            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
                    guard let data, let image = NSImage(data: data) else {
                        Task { @MainActor in completion(nil) }
                        return
                    }
                    Task { @MainActor [weak self] in
                        let stored = self?.storeImage(image)
                        completion(stored)
                    }
                }
                return true
            }
        }
        return false
    }

    func cleanupUnusedImage(_ fileName: String?) {
        guard let fileName, !fileName.isEmpty else { return }
        if currentWord?.imageFileName == fileName { return }
        if pastWords.contains(where: { $0.imageFileName == fileName }) { return }
        imageCache.removeValue(forKey: fileName)
        if let url = imageURL(for: fileName) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func refreshDayRollover() {
        let today = Self.todayStamp()
        if var word = currentWord, word.lastPracticedDate != today {
            word.practiceCount = 0
            word.lastPracticedDate = today
            currentWord = word
            persistWords()
        }
    }

    func dateLabel(for entry: DailyWordEntry) -> String {
        let today = Self.todayStamp()
        if entry.chosenDate == today {
            return "TODAY'S WORD"
        }
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        if let date = parser.date(from: entry.chosenDate) {
            let display = DateFormatter()
            display.dateFormat = "MMM d"
            return "SINCE \(display.string(from: date).uppercased())"
        }
        return "DAILY WORD"
    }

    // MARK: - Playback

    func togglePlayCurrentWord() {
        guard let word = currentWord?.word else { return }
        if activeTarget == "word" {
            stop()
        } else {
            recordPractice()
            speak(word, target: "word")
        }
    }

    func togglePlayCurrentSentence() {
        guard let sentence = currentWord?.sentence, !sentence.isEmpty else { return }
        if activeTarget == "sentence" {
            stop()
        } else {
            speak(sentence, target: "sentence")
        }
    }

    func speakPastWord(_ entry: DailyWordEntry) {
        let target = "past:\(entry.id)"
        if activeTarget == target {
            stop()
        } else {
            speak(entry.word, target: target)
        }
    }

    func stop() {
        activeRequest?.cancellation.cancel()
        activeRequest = nil
        player?.stop()
        player = nil
        playbackState = .idle
    }

    // MARK: - Private

    private func commitDailyWord(
        word: String,
        ipa: String,
        meaning: String,
        sentence: String,
        imageFileName: String?
    ) {
        stop()
        let today = Self.todayStamp()
        let isSameWord = currentWord?.word.caseInsensitiveCompare(word) == .orderedSame
        let previousImage = isSameWord ? currentWord?.imageFileName : nil

        if let existing = currentWord, !isSameWord {
            archive(existing)
        }

        let preservedCount = (isSameWord && currentWord?.lastPracticedDate == today)
            ? (currentWord?.practiceCount ?? 0)
            : 0
        let chosenDate = isSameWord ? (currentWord?.chosenDate ?? today) : today

        pastWords.removeAll { $0.word.caseInsensitiveCompare(word) == .orderedSame }
        currentWord = DailyWordEntry(
            word: word,
            ipa: ipa,
            meaning: meaning,
            sentence: sentence,
            chosenDate: chosenDate,
            practiceCount: preservedCount,
            lastPracticedDate: today,
            imageFileName: imageFileName
        )
        persistWords()
        if previousImage != imageFileName {
            cleanupUnusedImage(previousImage)
        }
    }

    private func archive(_ entry: DailyWordEntry) {
        pastWords.removeAll { $0.word.caseInsensitiveCompare(entry.word) == .orderedSame }
        pastWords.insert(entry, at: 0)
        if pastWords.count > Self.maxPastWords {
            let dropped = Array(pastWords.dropFirst(Self.maxPastWords))
            pastWords = Array(pastWords.prefix(Self.maxPastWords))
            for item in dropped {
                cleanupUnusedImage(item.imageFileName)
            }
        }
    }

    private func recordPractice() {
        guard var word = currentWord else { return }
        let today = Self.todayStamp()
        if word.lastPracticedDate != today {
            word.practiceCount = 0
            word.lastPracticedDate = today
        }
        word.practiceCount += 1
        currentWord = word
        persistWords()
    }

    private func loadSavedWords() {
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: Self.currentWordKey),
           let decoded = try? decoder.decode(DailyWordEntry.self, from: data) {
            currentWord = decoded
        }
        if let data = defaults.data(forKey: Self.pastWordsKey),
           let decoded = try? decoder.decode([DailyWordEntry].self, from: data) {
            pastWords = decoded
        }
    }

    private func persistWords() {
        let encoder = JSONEncoder()
        if let currentWord, let data = try? encoder.encode(currentWord) {
            defaults.set(data, forKey: Self.currentWordKey)
        } else {
            defaults.removeObject(forKey: Self.currentWordKey)
        }
        if let data = try? encoder.encode(pastWords) {
            defaults.set(data, forKey: Self.pastWordsKey)
        }
    }

    private func speak(_ phrase: String, target: String) {
        guard isModelAvailable else {
            playbackState = .failed("British voice assets are missing.")
            return
        }

        stop()
        requestCounter += 1
        let requestID = requestCounter
        let cancellation = SpeechCancellation()
        activeRequest = (requestID, target, cancellation)
        playbackState = .generating(target: target)

        let voice = selectedVoice
        let speed = selectedSpeed.rate

        speech.render(phrase, voice: voice, speed: speed, cancellation: cancellation) { [weak self] wave in
            Task { @MainActor [weak self] in
                self?.handleRenderedAudio(wave, requestID: requestID, target: target)
            }
        }
    }

    private func handleRenderedAudio(_ wave: Data?, requestID: Int, target: String) {
        guard activeRequest?.id == requestID else { return }
        guard let wave, let audio = try? AVAudioPlayer(data: wave) else {
            activeRequest = nil
            player = nil
            playbackState = .failed("Could not render speech.")
            return
        }

        audio.delegate = self
        player = audio
        if audio.play() {
            playbackState = .playing(target: target)
        } else {
            activeRequest = nil
            player = nil
            playbackState = .failed("Audio playback failed.")
        }
    }

    private func finishPlayback(for finishedPlayerID: ObjectIdentifier, success: Bool) {
        guard let currentPlayer = player, ObjectIdentifier(currentPlayer) == finishedPlayerID else { return }
        player = nil
        activeRequest = nil
        playbackState = success ? .idle : .failed("Audio playback interrupted.")
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            self?.finishPlayback(for: playerID, success: flag)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let playerID = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            self?.finishPlayback(for: playerID, success: false)
        }
    }

    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "webp", "gif", "tiff", "tif", "bmp"
    ]

    private func isSupportedImageURL(_ url: URL) -> Bool {
        url.isFileURL && Self.supportedImageExtensions.contains(url.pathExtension.lowercased())
    }

    private func pngData(from image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }

    private static func todayStamp() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func resolveModelFolder() -> URL? {
        let fm = FileManager.default
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("British Voices", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent(
                "Desktop/Clear English/.speech-assets/kokoro-multi-lang-v1_0",
                isDirectory: true
            )
        ]

        for candidate in candidates.compactMap({ $0 }) {
            let modelPath = candidate.appendingPathComponent("model.onnx").path
            let voicesPath = candidate.appendingPathComponent("voices.bin").path
            let tokensPath = candidate.appendingPathComponent("tokens.txt").path
            if fm.fileExists(atPath: modelPath),
               fm.fileExists(atPath: voicesPath),
               fm.fileExists(atPath: tokensPath) {
                return candidate
            }
        }
        return nil
    }
}
