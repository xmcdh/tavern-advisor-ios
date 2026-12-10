import AVFoundation
import Foundation

/// Plays short advice audio.  Used first inside the broadcast extension
/// (the process guaranteed alive while broadcasting); the host app keeps an
/// identical fallback.  Whether extension audio is audible over a foreground
/// game is a device-test item, not an assumption.
final class AdvicePlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()
    private var lastSeq = -1

    func play(seq: Int, text: String, audioURL: URL?) {
        guard seq > lastSeq else { return }
        lastSeq = seq
        configureSession()
        if let audioURL {
            URLSession.shared.dataTask(with: audioURL) { [weak self] data, _, _ in
                guard let self, let data else { self?.speak(text); return }
                DispatchQueue.main.async {
                    self.player = try? AVAudioPlayer(data: data)
                    self.player?.delegate = self
                    self.player?.prepareToPlay()
                    self.player?.play()
                }
            }.resume()
        } else {
            speak(text)
        }
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        // Mix with the game instead of interrupting it; ducking is a device
        // test decision because it also lowers game audio.
        try? session.setCategory(.playback, mode: .spokenAudio,
                                 options: [.mixWithOthers])
        try? session.setActive(true)
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.08
        synthesizer.speak(utterance)
    }
}
