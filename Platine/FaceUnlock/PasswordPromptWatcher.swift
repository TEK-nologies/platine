import AppKit

/// Propose Face Unlock quand macOS affiche une demande de mot de passe
/// (« … veut apporter des modifications », installation, réglages verrouillés…).
/// Ces fenêtres appartiennent au processus système SecurityAgent.
final class PasswordPromptWatcher {
    static let shared = PasswordPromptWatcher()
    static let securityAgentBundleID = "com.apple.SecurityAgent"

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(appActivated(_:)),
                       name: NSWorkspace.didActivateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(appDeactivated(_:)),
                       name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    }

    private static func bundleID(_ note: Notification) -> String? {
        (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
    }

    @objc private func appActivated(_ note: Notification) {
        guard Self.bundleID(note) == Self.securityAgentBundleID else { return }
        let face = FaceUnlockService.shared
        Diagnostics.log("Demande de mot de passe macOS détectée (Face Unlock prêt=\(face.isReady))")
        guard Prefs.shared.faceForPasswordPrompts, face.isReady,
              face.phase != .scanning, face.phase != .enrolling else { return }
        // Laisser la fenêtre s'afficher et prendre le focus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.securityAgentBundleID else { return }
            face.startScan(for: .fillPassword, timeout: 12)
        }
    }

    @objc private func appDeactivated(_ note: Notification) {
        guard Self.bundleID(note) == Self.securityAgentBundleID else { return }
        // Demande fermée (ou annulée) : on arrête la caméra si elle cherchait encore.
        if FaceUnlockService.shared.purpose == .fillPassword && FaceUnlockService.shared.phase == .scanning {
            FaceUnlockService.shared.stop()
        }
    }
}
