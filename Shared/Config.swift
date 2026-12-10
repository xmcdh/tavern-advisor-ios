import Foundation

/// Build-time provisioning.  The broadcast extension cannot reliably read
/// host-app settings under free-certificate resigning (no App Group), so the
/// server endpoint and pairing token are injected by CI into a generated
/// copy of this file.  Do not commit a real token.
enum AdvisorConfig {
    static let serverURL = URL(string: "wss://REPLACE_ME.example/ws")!
    static let pairingToken = "REPLACE_ME"
    static let framesPerSecond: Double = 2.0
    static let maxFrameWidth: CGFloat = 1600
    static let jpegQuality: CGFloat = 0.62
}
