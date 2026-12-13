import AppIntents
import AppKit

// Ambiances par mode de concentration : macOS appelle ce filtre quand un mode s'active
// (y compris un mode déclenché sur l'iPhone, si le partage entre appareils est activé),
// puis de nouveau avec des réglages vides quand il se désactive.

/// Ce qu'une ambiance change. `nil` = « comme d'habitude ».
struct Ambiance: Equatable, Codable {
    var style: String?
    var finish: String?
    var wallpaper: URL?
    var isEmpty: Bool { style == nil && finish == nil && wallpaper == nil }
}

/// Réglages d'avant la première ambiance, pour y revenir.
struct AmbianceBaseline: Codable, Equatable {
    var style: String
    var finish: String
    /// Fond d'écran par identifiant d'écran, seulement s'il a été remplacé.
    var wallpapers: [String: URL] = [:]
}

/// Ce dont le moteur d'ambiance a besoin : remplacé par une doublure dans les tests.
protocol AmbianceHost: AnyObject {
    var style: String { get set }
    var finish: String { get set }
    var wallpapers: [String: URL] { get }
    func setWallpapers(_ urls: [String: URL])
    func setWallpaperEverywhere(_ url: URL)
}

final class AmbianceEngine {
    private let host: AmbianceHost
    private let store: UserDefaults
    private static let key = "ambianceBaseline"

    init(host: AmbianceHost, store: UserDefaults) {
        self.host = host
        self.store = store
    }

    private(set) var baseline: AmbianceBaseline? {
        get { store.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AmbianceBaseline.self, from: $0) } }
        set { store.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key) }
    }

    func apply(_ ambiance: Ambiance) {
        if let base = baseline {
            // D'un mode à un autre : on repart des réglages habituels.
            host.style = base.style
            host.finish = base.finish
            if !base.wallpapers.isEmpty { host.setWallpapers(base.wallpapers) }
        }
        guard !ambiance.isEmpty else { baseline = nil; return }
        var base = baseline ?? AmbianceBaseline(style: host.style, finish: host.finish)
        if let wallpaper = ambiance.wallpaper {
            if base.wallpapers.isEmpty { base.wallpapers = host.wallpapers }
            host.setWallpaperEverywhere(wallpaper)
        } else {
            base.wallpapers = [:]
        }
        baseline = base
        if let style = ambiance.style { host.style = style }
        if let finish = ambiance.finish { host.finish = finish }
    }
}

/// L'hôte réel : les préférences de Platine et le fond d'écran de macOS.
final class SystemAmbianceHost: AmbianceHost {
    var style: String {
        get { Prefs.shared.desktopStyle.rawValue }
        set { if let s = DesktopStyle(rawValue: newValue) { Prefs.shared.desktopStyle = s } }
    }
    var finish: String {
        get { Prefs.shared.deviceFinish.rawValue }
        set { if let f = DeviceFinish(rawValue: newValue) { Prefs.shared.deviceFinish = f } }
    }

    private static func id(_ screen: NSScreen) -> String {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
    }

    var wallpapers: [String: URL] {
        Dictionary(NSScreen.screens.compactMap { s in
            NSWorkspace.shared.desktopImageURL(for: s).map { (Self.id(s), $0) }
        }, uniquingKeysWith: { a, _ in a })
    }

    func setWallpapers(_ urls: [String: URL]) {
        for screen in NSScreen.screens {
            guard let url = urls[Self.id(screen)] else { continue }
            set(url, on: screen)
        }
    }

    func setWallpaperEverywhere(_ url: URL) {
        NSScreen.screens.forEach { set(url, on: $0) }
    }

    private func set(_ url: URL, on screen: NSScreen) {
        do {
            try NSWorkspace.shared.setDesktopImageURL(url, for: screen,
                                                      options: NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:])
        } catch {
            Diagnostics.log("Ambiance : fond d'écran refusé (\(error.localizedDescription))")
        }
    }
}

enum AmbianceWallpapers {
    /// Copie l'image choisie dans le dossier de Platine : le fichier d'origine peut bouger.
    static func store(_ data: Data, filename: String) -> URL? {
        let ext = (filename as NSString).pathExtension.lowercased()
        var hash: UInt64 = 1469598103934665603
        for byte in data { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        let url = AppFiles.subdirectory("Fonds").appendingPathComponent("\(String(hash, radix: 16)).\(ext.isEmpty ? "jpg" : ext)")
        if !FileManager.default.fileExists(atPath: url.path) {
            guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        }
        return url
    }
}

// MARK: - Filtre de concentration

extension DesktopStyle: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Appareil" }
    static var caseDisplayRepresentations: [DesktopStyle: DisplayRepresentation] {
        [.off: "Rien sur le bureau", .turntable: "Platine vinyle", .cassette: "Cassette", .cd: "Lecteur CD",
         .reel: "Magnétophone à bandes", .portableCD: "Baladeur CD", .minidisc: "MiniDisc", .wheel: "Baladeur à molette",
         .stick: "Clé MP3", .radio: "Poste de radio", .jukebox: "Juke-box",
         .sleeve: "Pochette", .aura: "Aura", .scene: "Fond animé"]
    }
}

extension DeviceFinish: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Finition" }
    static var caseDisplayRepresentations: [DeviceFinish: DisplayRepresentation] {
        [.satin: "Noir satiné", .walnut: "Noyer", .aluminium: "Aluminium brossé", .ivory: "Ivoire laqué"]
    }
}

struct PlatineFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Ambiance Platine"
    static var description: IntentDescription? = IntentDescription(
        "Choisit l'appareil, sa finition et le fond d'écran pendant ce mode de concentration.")

    @Parameter(title: "Appareil") var device: DesktopStyle?
    @Parameter(title: "Finition") var finish: DeviceFinish?
    @Parameter(title: "Fond d'écran", supportedTypeIdentifiers: ["public.image"]) var wallpaper: IntentFile?

    var displayRepresentation: DisplayRepresentation {
        let parts = [device.map { DesktopStyle.caseDisplayRepresentations[$0]?.title },
                     finish.map { DeviceFinish.caseDisplayRepresentations[$0]?.title }]
            .compactMap { $0 ?? nil }.map { String(localized: $0) }
            + (wallpaper == nil ? [] : ["fond d'écran"])
        let subtitle = parts.isEmpty ? "Rien à changer" : parts.joined(separator: " · ")
        return DisplayRepresentation(title: "Ambiance Platine", subtitle: "\(subtitle)")
    }

    @MainActor func perform() async throws -> some IntentResult {
        let url = wallpaper.flatMap { AmbianceWallpapers.store($0.data, filename: $0.filename) }
        let ambiance = Ambiance(style: device?.rawValue, finish: finish?.rawValue, wallpaper: url)
        Diagnostics.log("Concentration : \(ambiance.isEmpty ? "retour aux réglages habituels" : "ambiance appliquée")")
        AmbianceEngine(host: SystemAmbianceHost(), store: .standard).apply(ambiance)
        return .result()
    }
}
