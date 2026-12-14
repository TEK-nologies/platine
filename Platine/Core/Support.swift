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
