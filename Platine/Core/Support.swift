import AppKit

/// Soutien du projet : Platine est gratuite et open source, les dons sont facultatifs.
/// L'adresse de la page de dons se règle dans `project.yml` (clé `PlatineDonationURL`).
/// Tant qu'elle est vide, aucun bouton n'apparaît.
enum Support {
    static var url: URL? { url(from: Bundle.main.object(forInfoDictionaryKey: "PlatineDonationURL") as? String) }

    /// Seule une adresse https complète est acceptée.
    static func url(from string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }

    static func open() {
        if let url { NSWorkspace.shared.open(url) }
    }
}

/// Retour haptique du trackpad, réservé aux gestes qui le méritent (comme sur l'iPhone).
enum Haptics {
    static func tap() {
        guard Prefs.shared.islandHaptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Ouvre une app d'Apple (Calendrier…) ou un volet des Réglages Système.
enum Launcher {
    static func app(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
    static func privacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") { NSWorkspace.shared.open(url) }
    }
}
