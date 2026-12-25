import AVFoundation
import UIKit

/// Starts what belongs to a phrase. iOS lets an app open other apps and run shortcuts, but only while the app itself
/// is on screen; it can never tap around inside another app.
enum ActionRunner {
    @MainActor
    static func run(_ action: CommandAction) async -> String? {
        switch action.kind {
        case .show:
            return nil
        case .torch:
            return toggleTorch()
        case .link, .shortcut, .call:
            guard let url = action.url else { return "Bei diesem Befehl fehlt noch, was er öffnen soll." }
            if await UIApplication.shared.open(url) { return nil }
            return action.kind == .link ? "Das ließ sich nicht öffnen. Ist die App installiert?"
                                        : "Das ließ sich nicht starten."
        }
    }

    private static func toggleTorch() -> String? {
        guard let camera = AVCaptureDevice.default(for: .video), camera.hasTorch else {
            return "Dieses Gerät hat keine Taschenlampe."
        }
        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            camera.torchMode = camera.torchMode == .on ? .off : .on
            return nil
        } catch {
            return "Die Taschenlampe ist gerade nicht verfügbar."
        }
    }
}
