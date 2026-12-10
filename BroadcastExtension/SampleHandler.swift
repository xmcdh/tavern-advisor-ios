import ReplayKit
import UIKit

/// Broadcast Upload Extension entry point.
///
/// Memory discipline (~50 MB hard cap): never retain sample buffers, send at
/// most 2 fps, downscale before JPEG, keep exactly one upload in flight, and
/// drop frames instead of queueing them.
final class SampleHandler: RPBroadcastSampleHandler {
    private var socket: URLSessionWebSocketTask?
    private var lastSent = Date.distantPast
    private var sending = false
    private let player = AdvicePlayer()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        connect()
    }

    override func broadcastPaused() {
        // Keep the socket; advice seq dedupe makes resume safe.
    }

    override func broadcastResumed() {
        if socket == nil { connect() }
    }

    override func broadcastFinished() {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, !sending else { return }
        let now = Date()
        guard now.timeIntervalSince(lastSent) >= 1.0 / AdvisorConfig.framesPerSecond,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastSent = now
        sending = true
        // Copy only the downscaled JPEG; the sample buffer itself is released
        // when this callback returns.
        let jpeg = autoreleasepool { makeJPEG(pixelBuffer) }
        guard let jpeg, let socket else { sending = false; return }
        socket.send(.data(jpeg)) { [weak self] _ in
            self?.sending = false
        }
    }

    private func makeJPEG(_ pixelBuffer: CVPixelBuffer) -> Data? {
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let scale = min(1.0, AdvisorConfig.maxFrameWidth / image.extent.width)
        let scaled = scale < 1.0
            ? image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            : image
        guard let cg = ciContext.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cg).jpegData(compressionQuality: AdvisorConfig.jpegQuality)
    }

    private func connect() {
        let task = URLSession.shared.webSocketTask(with: AdvisorConfig.serverURL)
        socket = task
        task.resume()
        let hello: [String: Any] = [
            "type": "hello",
            "token": AdvisorConfig.pairingToken,
            "device": "iphone",
            "role": "broadcast-extension",
        ]
        if let data = try? JSONSerialization.data(withJSONObject: hello),
           let text = String(data: data, encoding: .utf8) {
            task.send(.string(text)) { _ in }
        }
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
            if self.socket === task { self.receive(on: task) }
        }
    }
}
