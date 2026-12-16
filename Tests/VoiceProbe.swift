import Foundation
import AVFoundation

// Called separately by script/check_voice.sh for a bundle with the optional voice pack.
@main struct VoiceProbe {
    static func main() async {
        let model = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let synth = NeuralSpeech(modelFolder: model)
        let ipa: String? = await withCheckedContinuation { continuation in
            synth.ipa(for: "calendar") { continuation.resume(returning: $0) }
        }
        precondition(ipa?.isEmpty == false)
        for text in ["Calendar.", "A short example sentence. Another sentence."] {
            let data: Data? = await withCheckedContinuation { continuation in
                synth.render(text, cancellation: SpeechCancellation()) { continuation.resume(returning: $0) }
            }
            guard let wave = data, wave.count > 2000,
                  wave.prefix(4) == Data("RIFF".utf8), wave.dropFirst(44).contains(where: { $0 != 0 })
            else { preconditionFailure("No speech waveform was produced") }
            let player = try! AVAudioPlayer(data: wave)
            precondition(player.duration > 0 && player.numberOfChannels == 1)
            print("Rendered", wave.count, "bytes without playback")
        }
    }
}
