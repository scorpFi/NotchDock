#if NOTCHDOCK_NEURAL
import CSpeechBridge
#endif
import Foundation
import os

enum EmmaVoice {
    static let speaker: Int32 = 21
    static let naturalSpeed: Float = 1.0
}

final class SpeechCancellation: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isCancelled: Bool { state.withLock { $0 } }

    func cancel() { state.withLock { $0 = true } }
}

final class NeuralSpeech: @unchecked Sendable {
    #if NOTCHDOCK_NEURAL
    private static let sentenceGap = 0.22

    private let queue = DispatchQueue(label: "local.notchdock.pronunciation.synthesis", qos: .userInitiated)
    private let modelFolder: URL?
    private var british: WordPronunciation?
    private var britishLoaded = false
    private var lastAudio: (text: String, wave: Data)?

    init(modelFolder: URL?) { self.modelFolder = modelFolder }

    func prepare() {
        queue.async { self.loadBritish()?.prepareModel() }
    }

    func ipa(for text: String, completion: @escaping @Sendable (String?) -> Void) {
        queue.async {
            let result = self.loadBritish()?.displayIPA(for: text)
            completion(result)
        }
    }

    func render(_ text: String, cancellation: SpeechCancellation,
                completion: @escaping @Sendable (Data?) -> Void) {
        queue.async {
            guard !cancellation.isCancelled else { return }
            let wave = self.makeWave(text, cancellation: cancellation)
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

    private func makeWave(_ text: String, cancellation: SpeechCancellation) -> Data? {
        if let lastAudio, lastAudio.text == text {
            return lastAudio.wave
        }

        var samples: [Float] = []
        let gap = [Float](repeating: 0, count: Int(Double(WordPronunciation.sampleRate) * Self.sentenceGap))
        let sentences = WordPronunciation.sentences(in: text)
        for sentence in sentences.isEmpty ? [text] : sentences {
            guard !cancellation.isCancelled else { return nil }
            guard let part = britishSamples(sentence, cancellation: cancellation)
            else { return nil }
            if !samples.isEmpty { samples += gap }
            samples += part
        }
        guard !cancellation.isCancelled, !samples.isEmpty, samples.count <= (Int(Int32.max) - 44) / 2 else { return nil }

        let wave = samples.withUnsafeBufferPointer {
            pcmWave(samples: $0.baseAddress!, count: Int32($0.count), sampleRate: WordPronunciation.sampleRate)
        }
        lastAudio = (text, wave)
        return wave
    }

    /// Dictionary phonemes rendered directly, or nil if the sentence has a word the dictionary lacks.
    private func britishSamples(_ sentence: String, cancellation: SpeechCancellation) -> [Float]? {
        guard let british = loadBritish(), let chunks = british.tokenChunks(for: sentence) else { return nil }
        var samples: [Float] = []
        for chunk in chunks {
            guard !cancellation.isCancelled, let part = british.render(chunk) else { return nil }
            samples += part
        }
        return samples
    }

    #else
    init(modelFolder: URL?) {}
    func ipa(for text: String, completion: @escaping @Sendable (String?) -> Void) {
        completion(nil)
    }
    func render(_ text: String, cancellation: SpeechCancellation,
                completion: @escaping @Sendable (Data?) -> Void) {
        completion(nil)
    }
    #endif
}
