import AVFoundation
import ReplayKit
import UIKit

/// Host app: pairing/status screen plus the system broadcast picker.
/// It does not need to share settings with the extension (build-time config),
/// which is what makes the no-App-Group constraint survivable.
final class ViewController: UIViewController {
    private let status = UILabel()
    private var keepAlivePlayer: AVAudioPlayer?
    private var adviceSocket: URLSessionWebSocketTask?
    private let player = AdvicePlayer()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let title = UILabel()
        title.text = "战棋顾问"
        title.font = .preferredFont(forTextStyle: .largeTitle)
        title.textAlignment = .center

        status.text = "点下方按钮开始广播，然后切回炉石。建议只语音播报，不挡画面。"
        status.numberOfLines = 0
        status.textAlignment = .center
        status.textColor = .secondaryLabel

        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 88, height: 88))
        picker.showsMicrophoneButton = false
        // The picker's glyph follows tintColor; without one it renders dark
        // and disappears on a dark-mode background.  Give it a bright tint
        // and a visible rounded backdrop so the tap target is obvious.
        picker.tintColor = .systemBlue
        picker.backgroundColor = .secondarySystemBackground
        picker.layer.cornerRadius = 20
        picker.clipsToBounds = true
        // Resolve the appex bundle ID at runtime: SideStore resigning may
        // rewrite bundle identifiers, so a hard-coded preferredExtension can
        // silently point at nothing.
        let extensionID = embeddedExtensionBundleID()
        picker.preferredExtension = extensionID

        let pickerHint = UILabel()
        pickerHint.text = extensionID == nil
            ? "未找到广播扩展，安装可能不完整"
            : "点上面图标开始广播"
        pickerHint.font = .preferredFont(forTextStyle: .headline)
        pickerHint.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [title, status, picker, pickerHint])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 28
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        // The picker has no reliable intrinsic size; pin it explicitly or
        // the stack view can collapse it to an invisible sliver.
        picker.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            picker.widthAnchor.constraint(equalToConstant: 88),
            picker.heightAnchor.constraint(equalToConstant: 88),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),
        ])
        startAdviceFallback()
    }

    private func embeddedExtensionBundleID() -> String? {
        guard let plugIns = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(
                at: plugIns, includingPropertiesForKeys: nil) else { return nil }
        for item in items where item.pathExtension == "appex" {
            if let id = Bundle(url: item)?.bundleIdentifier { return id }
        }
        return nil
    }

    /// Fallback if extension-process audio turns out inaudible: keep the host
    /// alive with background audio and play advice here.  This is a device
    /// test item; it costs battery and must not be assumed reliable.
    private func startAdviceFallback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio,
                                 options: [.mixWithOthers])
        try? session.setActive(true)
        // 0.1 s of silence, looped.  Generated in code to avoid an asset.
        let sampleRate = 8000
        var data = Data()
        data.append(contentsOf: [UInt8](repeating: 0, count: sampleRate / 10 * 2))
        keepAlivePlayer = try? AVAudioPlayer(data: wavData(pcm16: data, sampleRate: sampleRate))
        keepAlivePlayer?.numberOfLoops = -1
        keepAlivePlayer?.volume = 0.01
        keepAlivePlayer?.play()

        let task = URLSession.shared.webSocketTask(with: AdvisorConfig.serverURL)
        adviceSocket = task
        task.resume()
        let hello = #"{"type":"hello","token":""# + AdvisorConfig.pairingToken +
            #"","device":"iphone","role":"host-advice"}"#
        task.send(.string(hello)) { _ in }
        receive(on: task)
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            if case .success(.string(let text)) = result,
               let data = text.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               json["type"] as? String == "advice",
               let advice = json["text"] as? String {
                let seq = json["seq"] as? Int ?? 0
                let audio = (json["audio_url"] as? String).flatMap(URL.init(string:))
                self.player.play(seq: seq, text: advice, audioURL: audio)
            }
            if self.adviceSocket === task { self.receive(on: task) }
        }
    }

    private func wavData(pcm16: Data, sampleRate: Int) -> Data {
        var wav = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; wav.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; wav.append(Data(bytes: &x, count: 2)) }
        wav.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + pcm16.count))
        wav.append("WAVEfmt ".data(using: .ascii)!); u32(16); u16(1); u16(1)
        u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        wav.append("data".data(using: .ascii)!); u32(UInt32(pcm16.count))
        wav.append(pcm16)
        return wav
    }
}
