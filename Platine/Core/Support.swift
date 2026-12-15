import AppKit

/// Soutien du projet : Platine est gratuite et open source, les dons sont facultatifs.
/// L'adresse de la page de dons est écrite dans le code, pas dans un fichier de réglages du paquet :
/// modifier `Platine.app` après coup ne peut donc pas la dévier. Seuls les sites de la liste blanche
/// s'ouvrent. (Un fork du code peut bien sûr mettre son propre lien : seules les versions publiées sur
/// github.com/TEK-nologies/platine/releases sont les nôtres, voir SECURITY.md.)
enum Support {
    /// Page de dons officielle (Ko-fi). L'argent ne passe jamais par l'app.
    static let official = URL(string: "https://ko-fi.com/teknologie")!

    /// Seuls ces sites peuvent être ouverts depuis l'app.
    static let allowedHosts: Set<String> = ["ko-fi.com", "github.com"]

    static var url: URL? { url(from: official.absoluteString) }

    /// Seule une adresse https complète, sur un site de la liste blanche, est acceptée.
    static func url(from string: String?) -> URL? {
        guard let string, let url = URL(string: string), url.scheme == "https",
              url.user == nil, url.password == nil, url.port == nil,
              let host = url.host()?.lowercased(), allowedHosts.contains(host) else { return nil }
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
