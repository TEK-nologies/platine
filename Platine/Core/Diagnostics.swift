import AppKit

/// Journal de diagnostic : ~/Library/Application Support/Platine/diagnostic.log
/// Garde les 400 dernières lignes ; sert à comprendre ce que l'app voit quand « rien ne marche ».
enum Diagnostics {
    private static let queue = DispatchQueue(label: "platine.diagnostics")
    private static var lines: [String] = []
    private static var last: [String: String] = [:]

    /// Au lancement : le journal de la fois d'avant est gardé à côté (utile après un plantage).
    static func keepPreviousLog() {
        let old = AppFiles.supportDirectory.appendingPathComponent("diagnostic-precedent.log")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: fileURL, to: old)
    }

    static var fileURL: URL { AppFiles.supportDirectory.appendingPathComponent("diagnostic.log") }

    /// Écrit une ligne. Avec `key`, n'écrit que si la valeur a changé (évite de remplir le fichier toutes les 2 s).
    static func log(_ message: String, key: String? = nil) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        queue.async {
            if let key {
                if last[key] == message { return }
                last[key] = message
            }
            lines.append("\(stamp) \(message)")
            if lines.count > 400 { lines.removeFirst(lines.count - 400) }
            try? (lines.joined(separator: "\n") + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
        }
    }
}
