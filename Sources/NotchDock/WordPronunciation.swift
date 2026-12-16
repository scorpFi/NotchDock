#if NOTCHDOCK_NEURAL
import CSpeechBridge
import Foundation

/// Turns English text into Kokoro's own British phoneme tokens using the British dictionary
/// that ships with the model, then renders them directly with ONNX Runtime.
///
/// The phonemizer inside sherpa-onnx sends raw eSpeak IPA to Kokoro (for example "a" + "ɪ"
/// instead of the single symbol "I"), which the model was never trained on. That is why words
/// sounded wrong. Sentences that contain a word missing from the dictionary return nil from
/// `tokenChunks`, so the caller can fall back to the British macOS voice for that request.
final class WordPronunciation {
    static let sampleRate: Int32 = 24_000
    private static let styleWidth = 256
    private static let stylesPerVoice = 510
    /// Kokoro accepts at most 510 phoneme tokens between the two padding tokens.
    private static let maxTokens = 500

    private static let closingPunctuation: Set<Character> = [",", ".", "!", "?", ";", ":", "…", "\u{2014}", ")", "”"]
    private static let openingPunctuation: Set<Character> = ["(", "“"]
    private static let ignoredPunctuation: Set<Character> = ["\"", "'", "‘", "’", "-", "–"]
    private static let vowelSymbols = Set("aeiouæɑɐɒɔəɛɜɪʊʌAIOQWYᵊ".unicodeScalars)
    private static let stressMarks = Set("ˈˌ".unicodeScalars)
    private static let wordPattern = try! NSRegularExpression(
        pattern: #"[\p{L}\p{M}\p{N}]+(?:['’.\-][\p{L}\p{M}\p{N}]+)*|[^\s\p{L}\p{M}\p{N}]"#
    )
    private static let sentencePattern = try! NSRegularExpression(
        pattern: #"[^.!?…\n]+(?:[.!?…]+["”’)\]]*|\n|$)"#
    )

    /// Unstressed everyday forms, used only when another word follows. The dictionary stores the
    /// stressed citation form ("a" as "A", "to" as "tuː"), which sounds stilted in running speech.
    private static let weakForms: [String: (consonant: String, vowel: String)] = [
        "a": ("ə", "ə"), "an": ("ən", "ən"), "the": ("ðə", "ði"), "to": ("tə", "tʊ"),
        "of": ("əv", "əv"), "and": ("ənd", "ənd"), "for": ("fə", "fəɹ"), "are": ("ə", "əɹ"),
        "was": ("wəz", "wəz"), "can": ("kən", "kən"), "at": ("ət", "ət"), "from": ("fɹəm", "fɹəm"),
        "but": ("bət", "bət"), "some": ("səm", "səm"),
    ]

    private let folder: URL
    private let voices: Data
    private let vocabulary: [Unicode.Scalar: Int64]
    private let pronunciations: [Substring: Substring]
    private var model: OpaquePointer?

    init?(folder: URL) {
        guard let voices = try? Data(contentsOf: folder.appendingPathComponent("voices.bin"), options: .mappedIfSafe),
              let tokens = try? String(contentsOf: folder.appendingPathComponent("tokens.txt"), encoding: .utf8),
              let lexicon = try? String(contentsOf: folder.appendingPathComponent("lexicon-gb-en.txt"), encoding: .utf8)
        else { return nil }

        self.folder = folder
        self.voices = voices
        vocabulary = Dictionary(tokens.split(separator: "\n").compactMap { line in
            guard let symbol = line.unicodeScalars.first, let id = Int64(String(line.unicodeScalars.dropFirst(2))) else {
                return nil
            }
            return (symbol, id)
        }, uniquingKeysWith: { first, _ in first })
        pronunciations = Dictionary(lexicon.split(separator: "\n").compactMap { line in
            guard let boundary = line.firstIndex(of: " ") else { return nil }
            return (line[..<boundary], line[line.index(after: boundary)...])
        }, uniquingKeysWith: { first, _ in first })
    }

    deinit {
        if let model { CloseWordModel(model) }
    }

    // MARK: Text to tokens

    static func sentences(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return sentencePattern.matches(in: text, range: range).compactMap { match in
            guard let span = Range(match.range, in: text) else { return nil }
            let sentence = text[span].trimmingCharacters(in: .whitespacesAndNewlines)
            return sentence.isEmpty ? nil : sentence
        }
    }

    /// Token chunks for one sentence, each short enough for one model call, or nil if any word
    /// is missing from the dictionary.
    func tokenChunks(for sentence: String) -> [[Int64]]? {
        let range = NSRange(sentence.startIndex..., in: sentence)
        let pieces = Self.wordPattern.matches(in: sentence, range: range).compactMap { match in
            Range(match.range, in: sentence).map { String(sentence[$0]) }
        }

        // First pass: look up every word so weak forms can see the next word's first sound.
        enum Piece { case word(String, String), punctuation(Character) }
        var parsed: [Piece] = []
        for piece in pieces {
            if piece.count == 1, let mark = piece.first, !mark.isLetter, !mark.isNumber {
                if Self.ignoredPunctuation.contains(mark) { continue }
                guard Self.closingPunctuation.contains(mark) || Self.openingPunctuation.contains(mark) else { return nil }
                parsed.append(.punctuation(mark))
            } else {
                guard let phonemes = lookUp(piece) else { return nil }
                parsed.append(.word(piece.lowercased(), phonemes))
            }
        }
        guard parsed.contains(where: { if case .word = $0 { true } else { false } }) else { return nil }

        var phrases: [String] = []
        for (index, piece) in parsed.enumerated() {
            switch piece {
            case .punctuation(let mark):
                if Self.openingPunctuation.contains(mark) {
                    phrases.append(String(mark))
                } else if !phrases.isEmpty {
                    phrases[phrases.count - 1].append(mark)
                }
            case .word(let word, var phonemes):
                if let weak = Self.weakForms[word], index + 1 < parsed.count, case .word(_, let next) = parsed[index + 1] {
                    phonemes = Self.startsWithVowel(next) ? weak.vowel : weak.consonant
                }
                if let last = phrases.last, let opener = last.last, Self.openingPunctuation.contains(opener), last.count == 1 {
                    phrases[phrases.count - 1].append(phonemes)
                } else {
                    phrases.append(phonemes)
                }
            }
        }
        if let last = phrases.last?.last, !Self.closingPunctuation.contains(last) || last == ")" || last == "”" {
            phrases[phrases.count - 1].append(".")
        }

        // Pack phrases into chunks, breaking between words, preferably after punctuation.
        var chunks: [[Int64]] = []
        var current: [Int64] = []
        guard let space = vocabulary[" "] else { return nil }
        for phrase in phrases {
            var ids: [Int64] = []
            for symbol in phrase.unicodeScalars {
                guard let id = vocabulary[symbol] else { return nil }
                ids.append(id)
            }
            guard ids.count <= Self.maxTokens else { return nil }
            if !current.isEmpty, current.count + 1 + ids.count > Self.maxTokens {
                chunks.append(current)
                current = []
            }
            if !current.isEmpty { current.append(space) }
            current += ids
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.isEmpty ? nil : chunks
    }

    private func lookUp(_ original: String) -> String? {
        let word = original.replacingOccurrences(of: "’", with: "'")
        let lower = word.lowercased()
        if lower.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) }) || lower.contains(".") {
            return nil
        }
        let entry = pronunciations[Substring(lower)]
        // Spell out acronyms such as BBC or NHS, the way a reader would say them. Longer capitals
        // that are real words (NASA, or a shouted HELLO) are read as words.
        if (2...5).contains(word.count), word == word.uppercased(), word.allSatisfy(\.isLetter),
           word.count <= 3 || entry == nil {
            return spelled(lower)
        }
        if let entry { return entry.filter { $0 != " " } }
        if lower.hasSuffix("'s"), let base = lookUp(String(lower.dropLast(2))) {
            return base + Self.possessiveEnding(after: base)
        }
        if lower.contains("-") {
            let parts = lower.split(separator: "-").map { lookUp(String($0)) }
            guard parts.allSatisfy({ $0 != nil }) else { return nil }
            return parts.compactMap { $0 }.joined()
        }
        return nil
    }

    private func spelled(_ letters: String) -> String? {
        var result = ""
        for letter in letters {
            guard let entry = pronunciations[Substring(String(letter))] else { return nil }
            var sound = entry.filter { $0 != " " }
            if result.isEmpty == false { sound = sound.replacingOccurrences(of: "ˈ", with: "ˌ") }
            result += sound
        }
        // Main stress falls on the last letter: "bˌiːbˌiːsˈiː".
        if let firstStress = result.firstIndex(of: "ˈ"), letters.count > 1 {
            result.replaceSubrange(firstStress...firstStress, with: "ˌ")
            if let lastSecondary = result.lastIndex(of: "ˌ") {
                result.replaceSubrange(lastSecondary...lastSecondary, with: "ˈ")
            }
        }
        return result
    }

    private static func possessiveEnding(after phonemes: String) -> String {
        guard let last = phonemes.unicodeScalars.last(where: { !stressMarks.contains($0) && $0 != "ː" }) else { return "z" }
        if "szʃʒʧʤ".unicodeScalars.contains(last) { return "ɪz" }
        if "ptkfθ".unicodeScalars.contains(last) { return "s" }
        return "z"
    }

    private static func startsWithVowel(_ phonemes: String) -> Bool {
        guard let first = phonemes.unicodeScalars.first(where: { !stressMarks.contains($0) }) else { return false }
        return vowelSymbols.contains(first)
    }

    // MARK: Rendering

    /// Renders one chunk using Emma at the model’s natural speed.
    func render(_ chunk: [Int64]) -> [Float]? {
        guard !chunk.isEmpty, chunk.count <= Self.stylesPerVoice else { return nil }
        // Kokoro picks the voice style row by phoneme count, as in the reference implementation.
        let row = min(chunk.count - 1, Self.stylesPerVoice - 1)
        let bytesPerStyle = Self.styleWidth * MemoryLayout<Float>.stride
        let offset = (Int(EmmaVoice.speaker) * Self.stylesPerVoice + row) * bytesPerStyle
        guard voices.count >= offset + bytesPerStyle, let model = openModel() else { return nil }

        var style = [Float](repeating: 0, count: Self.styleWidth)
        _ = style.withUnsafeMutableBytes { voices.copyBytes(to: $0, from: offset..<offset + bytesPerStyle) }
        var tokens: [Int64] = [0] + chunk + [0]
        var audio = WordAudio()
        guard RenderWord(model, &tokens, tokens.count, &style, EmmaVoice.naturalSpeed, &audio) else { return nil }
        defer { ReleaseWordAudio(model, &audio) }
        guard audio.count > 0, let samples = audio.samples else { return nil }
        return Array(UnsafeBufferPointer(start: samples, count: audio.count))
    }

    func prepareModel() { _ = openModel() }

    /// Returns human-readable British IPA (for example "/ˈskɛdjuːl/") for a word or short phrase.
    func displayIPA(for text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        let pieces = Self.wordPattern.matches(in: text, range: range).compactMap { match -> String? in
            guard let span = Range(match.range, in: text) else { return nil }
            let token = String(text[span])
            return token.contains(where: \.isLetter) ? token : nil
        }
        guard !pieces.isEmpty else { return nil }

        var parts: [String] = []
        for piece in pieces {
            guard let raw = lookUp(piece) else { return nil }
            parts.append(Self.formatIPA(raw))
        }
        return "/\(parts.joined(separator: " "))/"
    }

    private static func formatIPA(_ kokoro: String) -> String {
        var result = ""
        for scalar in kokoro.unicodeScalars {
            switch scalar {
            case "A": result += "eɪ"
            case "I": result += "aɪ"
            case "O": result += "oʊ"
            case "Q": result += "əʊ"
            case "W": result += "aʊ"
            case "Y": result += "ɔɪ"
            case "ᵊ": result += "ə"
            case "ɹ": result += "r"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private func openModel() -> OpaquePointer? {
        if let model { return model }
        let path = folder.appendingPathComponent("model.onnx").path
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        model = OpenWordModel(path, Int32(min(4, ProcessInfo.processInfo.activeProcessorCount)))
        return model
    }
}

func pcmWave(samples: UnsafePointer<Float>, count: Int32, sampleRate: Int32) -> Data {
    // Mono, signed 16-bit PCM. Keep the model output at its native sample rate.
    let size = UInt32(count) * 2
    var wave = Data(capacity: 44 + Int(size))
    func append<T: FixedWidthInteger>(_ number: T) {
        withUnsafeBytes(of: number.littleEndian) { wave.append(contentsOf: $0) }
    }
    wave.append(contentsOf: "RIFF".utf8)
    append(size + 36)
    wave.append(contentsOf: "WAVEfmt ".utf8)
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(sampleRate)
    append(sampleRate * 2)
    append(UInt16(2))
    append(UInt16(16))
    wave.append(contentsOf: "data".utf8)
    append(size)
    for sample in UnsafeBufferPointer(start: samples, count: Int(count)) {
        let value = sample.isFinite ? min(1, max(-1, sample)) : 0
        append(Int16(value * 32767))
    }
    return wave
}
#endif
