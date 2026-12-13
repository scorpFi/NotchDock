import CSpeechBridge
import Foundation
import os

enum BritishVoice: String, CaseIterable, Identifiable, Sendable {
    case emma, isabella, george

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var speaker: Int32 {
        switch self {
        case .emma: 21
        case .isabella: 22
        case .george: 26
        }
    }
}

final class SpeechCancellation: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isCancelled: Bool { state.withLock { $0 } }

    func cancel() { state.withLock { $0 = true } }
}

final class NeuralSpeech: @unchecked Sendable {
    private static let sentenceGap = 0.22

    private let queue = DispatchQueue(label: "local.notchdock.pronunciation.synthesis", qos: .userInitiated)
    private let modelFolder: URL?
    /// The eSpeak-based engine, loaded only when a sentence has a word the dictionary lacks.
    private var engine: OpaquePointer?
    private var british: WordPronunciation?
    private var britishLoaded = false
    private var lastAudio: (text: String, voice: BritishVoice, speed: Float, wave: Data)?

    init(modelFolder: URL?) { self.modelFolder = modelFolder }

    deinit {
        if let engine { SherpaOnnxDestroyOfflineTts(engine) }
    }

    func prepare() {
        queue.async { self.loadBritish()?.prepareModel() }
    }

    func ipa(for text: String, completion: @escaping @Sendable (String?) -> Void) {
        queue.async {
            let result = self.loadBritish()?.displayIPA(for: text)
            completion(result)
        }
    }

    /// `speed` is passed to the model, so slower speech is generated slower instead of stretched.
    func render(_ text: String, voice: BritishVoice, speed: Float, cancellation: SpeechCancellation,
                completion: @escaping @Sendable (Data?) -> Void) {
        queue.async {
            guard !cancellation.isCancelled else { return }
            let wave = self.makeWave(text, voice: voice, speed: speed, cancellation: cancellation)
            guard !cancellation.isCancelled else { return }
            completion(wave)
        }
    }

    private func loadBritish() -> WordPronunciation? {
        if !britishLoaded, let modelFolder {
            britishLoaded = true
            british = WordPronunciation(folder: modelFolder)
        }
        return british
    }

    private func loadEngine() -> OpaquePointer? {
        if let engine { return engine }
        guard let modelFolder else { return nil }

        let paths = ["model.onnx", "voices.bin", "tokens.txt", "espeak-ng-data"]
            .map { modelFolder.appendingPathComponent($0).path }
        guard paths.allSatisfy({ FileManager.default.fileExists(atPath: $0) }) else { return nil }

        // The native initializer reads the paths during this call.
        // The bundled phonemizer names its standard Great Britain voice "en".
        let strings = (paths + ["en", "cpu"]).map { strdup($0) }
        defer { strings.forEach { free($0) } }
        guard strings.allSatisfy({ $0 != nil }) else { return nil }

        var config = SherpaOnnxOfflineTtsConfig()
        config.model.kokoro.model = UnsafePointer(strings[0])
        config.model.kokoro.voices = UnsafePointer(strings[1])
        config.model.kokoro.tokens = UnsafePointer(strings[2])
        config.model.kokoro.data_dir = UnsafePointer(strings[3])
        config.model.kokoro.lang = UnsafePointer(strings[4])
        config.model.kokoro.length_scale = 1
        config.model.provider = UnsafePointer(strings[5])
        config.model.num_threads = Int32(min(4, ProcessInfo.processInfo.activeProcessorCount))
        config.max_num_sentences = 1
        config.silence_scale = 0.3
        engine = SherpaOnnxCreateOfflineTts(&config)
        return engine
    }

    private func makeWave(_ text: String, voice: BritishVoice, speed: Float, cancellation: SpeechCancellation) -> Data? {
        if let lastAudio, lastAudio.text == text, lastAudio.voice == voice, lastAudio.speed == speed {
            return lastAudio.wave
        }

        var samples: [Float] = []
        let gap = [Float](repeating: 0, count: Int(Double(WordPronunciation.sampleRate) * Self.sentenceGap / Double(speed)))
        let sentences = WordPronunciation.sentences(in: text)
        for sentence in sentences.isEmpty ? [text] : sentences {
            guard !cancellation.isCancelled else { return nil }
            guard let part = britishSamples(sentence, voice: voice, speed: speed, cancellation: cancellation)
                ?? fallbackSamples(sentence, voice: voice, speed: speed, cancellation: cancellation)
            else { return nil }
            if !samples.isEmpty { samples += gap }
            samples += part
        }
        guard !cancellation.isCancelled, !samples.isEmpty, samples.count <= Int(Int32.max) else { return nil }

        let wave = samples.withUnsafeBufferPointer {
            pcmWave(samples: $0.baseAddress!, count: Int32($0.count), sampleRate: WordPronunciation.sampleRate)
        }
        lastAudio = (text, voice, speed, wave)
        return wave
    }

    /// Dictionary phonemes rendered directly, or nil if the sentence has a word the dictionary lacks.
    private func britishSamples(_ sentence: String, voice: BritishVoice, speed: Float,
                                cancellation: SpeechCancellation) -> [Float]? {
        guard let british = loadBritish(), let chunks = british.tokenChunks(for: sentence) else { return nil }
        var samples: [Float] = []
        for chunk in chunks {
            guard !cancellation.isCancelled, let part = british.render(chunk, voice: voice, speed: speed) else { return nil }
            samples += part
        }
        return samples
    }

    private func fallbackSamples(_ sentence: String, voice: BritishVoice, speed: Float,
                                 cancellation: SpeechCancellation) -> [Float]? {
        guard let engine = loadEngine(), !cancellation.isCancelled else { return nil }

        var config = SherpaOnnxGenerationConfig()
        config.sid = voice.speaker
        config.speed = speed
        config.silence_scale = 0.3
        let token = Unmanaged.passUnretained(cancellation).toOpaque()
        let audio = sentence.withCString { input in
            SherpaOnnxOfflineTtsGenerateWithConfig(engine, input, &config, { _, _, _, context in
                guard let context else { return 1 }
                return Unmanaged<SpeechCancellation>.fromOpaque(context).takeUnretainedValue().isCancelled ? 0 : 1
            }, token)
        }
        guard let audio else { return nil }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        let output = audio.pointee
        guard !cancellation.isCancelled, output.n > 0, output.sample_rate == WordPronunciation.sampleRate,
              let samples = output.samples else { return nil }
        return Array(UnsafeBufferPointer(start: samples, count: Int(output.n)))
    }
}
