import SwiftUI
import Combine

// MARK: - Options

enum PreferredPlayer: String, CaseIterable, Identifiable {
    case auto, spotify, music
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return String(localized: "Automatique")
        case .spotify: return "Spotify"
        case .music: return String(localized: "Musique (Apple Music)")
        }
    }
}

enum LyricsStyle: String, CaseIterable, Identifiable {
    case karaoke, highlight, fade, stars, minimal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .karaoke: return String(localized: "Karaoké (mot à mot)")
        case .highlight: return String(localized: "Trois lignes")
        case .fade: return String(localized: "Fondu")
        case .stars: return String(localized: "Constellations")
        case .minimal: return String(localized: "Minimal")
        }
    }
}

enum DesktopStyle: String, CaseIterable, Identifiable, Sendable {
    case off, turntable, cassette, reel, cd, portableCD, minidisc, wheel, stick, radio, jukebox, sleeve, aura, scene
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return String(localized: "Désactivé")
        case .turntable: return String(localized: "Platine vinyle")
        case .cassette: return String(localized: "Lecteur cassette")
        case .cd: return String(localized: "Lecteur CD")
        case .reel: return String(localized: "Magnétophone à bandes")
        case .portableCD: return String(localized: "Baladeur CD")
        case .minidisc: return "MiniDisc"
        case .wheel: return String(localized: "Baladeur à molette")
        case .stick: return String(localized: "Clé MP3")
        case .radio: return String(localized: "Poste de radio")
        case .jukebox: return "Juke-box"
        case .sleeve: return "Pochette"
        case .aura: return "Aura"
        case .scene: return String(localized: "Fond animé")
        }
    }
}

enum DesktopPosition: String, CaseIterable, Identifiable {
    case center, bottomLeft, bottomRight, topLeft, topRight
    var id: String { rawValue }
    var label: String {
        switch self {
        case .center: return String(localized: "Centre")
        case .bottomLeft: return String(localized: "En bas à gauche")
        case .bottomRight: return String(localized: "En bas à droite")
        case .topLeft: return String(localized: "En haut à gauche")
        case .topRight: return String(localized: "En haut à droite")
        }
    }
    var alignment: Alignment {
        switch self {
        case .center: return .center
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        }
    }
}

enum ClockStyle: String, CaseIterable, Identifiable {
    case glass, classic, mono, serif, rounded, thin, bold
    var id: String { rawValue }
    var label: String {
        switch self {
        case .glass: return String(localized: "Verre")
        case .classic: return String(localized: "Classique")
        case .mono: return "Monospace"
        case .serif: return "Serif"
        case .rounded: return String(localized: "Arrondie")
        case .thin: return String(localized: "Fine")
        case .bold: return String(localized: "Grasse")
        }
    }
}

/// Position sur l'écran verrouillé. macOS y met déjà l'heure et son propre lecteur en haut,
/// votre photo et le mot de passe en bas : Platine se place dans l'espace libre entre les deux.
enum LockCardPosition: String, CaseIterable, Identifiable {
    case middle, low
    var id: String { rawValue }
    var label: String { self == .middle ? String(localized: "Au centre") : String(localized: "Juste au-dessus de votre photo") }
}

/// Ce que Platine ajoute à l'écran verrouillé.
enum LockStyle: String, CaseIterable, Identifiable {
    case lyrics, vinyl, card
    var id: String { rawValue }
    var label: String {
        switch self {
        case .lyrics: return String(localized: "Paroles seulement")
        case .vinyl: return String(localized: "Vinyle et paroles")
        case .card: return String(localized: "Lecteur complet")
        }
    }
}

enum KeySoundProfile: String, CaseIterable, Identifiable {
    case off, office, retro, typewriter, bubble
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: return String(localized: "Désactivé")
        case .office: return String(localized: "Bureau")
        case .retro: return String(localized: "Mécanique rétro")
        case .typewriter: return String(localized: "Machine à écrire")
        case .bubble: return String(localized: "Bulles")
        }
    }
}

enum FaceUnlockMode: String, CaseIterable, Identifiable {
    case island, corner
    var id: String { rawValue }
    var label: String { self == .island ? String(localized: "Dans l'île (visible)") : String(localized: "Discret, dans un coin") }
}

// MARK: - Préférences persistées

/// Tous les réglages de Platine. Chaque propriété est sauvegardée dans UserDefaults dès qu'elle change.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    private let d = UserDefaults.standard

    // Général
    @Published var hasOnboarded: Bool { didSet { d.set(hasOnboarded, forKey: "hasOnboarded") } }
    @Published var preferredPlayer: PreferredPlayer { didSet { d.set(preferredPlayer.rawValue, forKey: "preferredPlayer") } }
    @Published var diaryEnabled: Bool { didSet { d.set(diaryEnabled, forKey: "diaryEnabled") } }
    @Published var useAudioCapture: Bool { didSet { d.set(useAudioCapture, forKey: "useAudioCapture") } }
    @Published var browserVideosEnabled: Bool { didSet { d.set(browserVideosEnabled, forKey: "browserVideosEnabled") } }
    /// Assistant de bienvenue vu (version 2 : autorisations et diagnostic).
    @Published var welcomeDone: Bool { didSet { d.set(welcomeDone, forKey: "welcomeDone2") } }
    /// Petits sons d'interface (clics, île, diamant qui se pose).
    @Published var uiSoundsEnabled: Bool { didSet { d.set(uiSoundsEnabled, forKey: "uiSoundsEnabled") } }
    /// Minuteur de sommeil : la musique se met en pause quand le minuteur se termine.
    @Published var timerStopsMusic: Bool { didSet { d.set(timerStopsMusic, forKey: "timerStopsMusic") } }

    // Île
    @Published var islandEnabled: Bool { didSet { d.set(islandEnabled, forKey: "islandEnabled") } }
    @Published var islandScreen: String { didSet { d.set(islandScreen, forKey: "islandScreen") } }
    @Published var islandExpandOnHover: Bool { didSet { d.set(islandExpandOnHover, forKey: "islandExpandOnHover") } }
    @Published var islandHideWhenIdle: Bool { didSet { d.set(islandHideWhenIdle, forKey: "islandHideWhenIdle") } }
    @Published var islandWidth: Double { didSet { d.set(islandWidth, forKey: "islandWidth") } }
    @Published var islandWingWidth: Double { didSet { d.set(islandWingWidth, forKey: "islandWingWidth") } }
    @Published var islandShowVisualizer: Bool { didSet { d.set(islandShowVisualizer, forKey: "islandShowVisualizer") } }
    @Published var islandShowLyricLine: Bool { didSet { d.set(islandShowLyricLine, forKey: "islandShowLyricLine") } }
    @Published var islandUseArtworkColor: Bool { didSet { d.set(islandUseArtworkColor, forKey: "islandUseArtworkColor") } }
    @Published var islandAccentHex: String { didSet { d.set(islandAccentHex, forKey: "islandAccentHex") } }
    @Published var islandShowAirPods: Bool { didSet { d.set(islandShowAirPods, forKey: "islandShowAirPods") } }
    @Published var islandCornerRadius: Double { didSet { d.set(islandCornerRadius, forKey: "islandCornerRadius") } }
    @Published var calendarEnabled: Bool { didSet { d.set(calendarEnabled, forKey: "calendarEnabled") } }
    @Published var shelfEnabled: Bool { didSet { d.set(shelfEnabled, forKey: "shelfEnabled") } }
    @Published var timerEnabled: Bool { didSet { d.set(timerEnabled, forKey: "timerEnabled") } }
    @Published var islandPeekOnTrackChange: Bool { didSet { d.set(islandPeekOnTrackChange, forKey: "islandPeekOnTrackChange") } }
    @Published var islandSystemHUD: Bool { didSet { d.set(islandSystemHUD, forKey: "islandSystemHUD") } }
    /// Liquid Glass : désactivé tant que l'utilisateur ne l'a pas choisi (macOS 26 et après seulement).
    @Published var liquidGlass: Bool { didSet { d.set(liquidGlass, forKey: "liquidGlass") } }
    @Published var islandHaptics: Bool { didSet { d.set(islandHaptics, forKey: "islandHaptics") } }
    @Published var mirrorEnabled: Bool { didSet { d.set(mirrorEnabled, forKey: "mirrorEnabled") } }

    // Paroles
    @Published var lyricsEnabled: Bool { didSet { d.set(lyricsEnabled, forKey: "lyricsEnabled") } }
    @Published var lyricsStyle: LyricsStyle { didSet { d.set(lyricsStyle.rawValue, forKey: "lyricsStyle") } }
    @Published var lyricsFontSize: Double { didSet { d.set(lyricsFontSize, forKey: "lyricsFontSize") } }
    @Published var lyricsOffsetMs: Double { didSet { d.set(lyricsOffsetMs, forKey: "lyricsOffsetMs") } }
    @Published var lyricsOnDesktop: Bool { didSet { d.set(lyricsOnDesktop, forKey: "lyricsOnDesktop") } }
    @Published var lyricsOnLockScreen: Bool { didSet { d.set(lyricsOnLockScreen, forKey: "lyricsOnLockScreen") } }

    // Bureau
    @Published var deviceFinish: DeviceFinish { didSet { d.set(deviceFinish.rawValue, forKey: "deviceFinish") } }
    @Published var desktopStyle: DesktopStyle { didSet { d.set(desktopStyle.rawValue, forKey: "desktopStyle") } }
    @Published var desktopScreen: String { didSet { d.set(desktopScreen, forKey: "desktopScreen") } }
    @Published var desktopPosition: DesktopPosition { didSet { d.set(desktopPosition.rawValue, forKey: "desktopPosition") } }
    @Published var desktopScale: Double { didSet { d.set(desktopScale, forKey: "desktopScale") } }
    @Published var desktopSpinRPM: Double { didSet { d.set(desktopSpinRPM, forKey: "desktopSpinRPM") } }
    @Published var desktopHideWhenPaused: Bool { didSet { d.set(desktopHideWhenPaused, forKey: "desktopHideWhenPaused") } }

    // Beat Glow
    @Published var glowEnabled: Bool { didSet { d.set(glowEnabled, forKey: "glowEnabled") } }
    @Published var glowScreen: String { didSet { d.set(glowScreen, forKey: "glowScreen") } }
    @Published var glowThickness: Double { didSet { d.set(glowThickness, forKey: "glowThickness") } }
    @Published var glowIntensity: Double { didSet { d.set(glowIntensity, forKey: "glowIntensity") } }
    @Published var glowUseArtworkColor: Bool { didSet { d.set(glowUseArtworkColor, forKey: "glowUseArtworkColor") } }
    @Published var glowColorHex: String { didSet { d.set(glowColorHex, forKey: "glowColorHex") } }

    // Écran verrouillé
    @Published var lockEnabled: Bool { didSet { d.set(lockEnabled, forKey: "lockEnabled") } }
    @Published var lockShowClock: Bool { didSet { d.set(lockShowClock, forKey: "lockShowClock") } }
    @Published var clockStyle: ClockStyle { didSet { d.set(clockStyle.rawValue, forKey: "clockStyle") } }
    @Published var lockCardPosition: LockCardPosition { didSet { d.set(lockCardPosition.rawValue, forKey: "lockCardPosition") } }
    @Published var lockLargeArtwork: Bool { didSet { d.set(lockLargeArtwork, forKey: "lockLargeArtwork") } }
    @Published var shortcutsEnabled: Bool { didSet { d.set(shortcutsEnabled, forKey: "shortcutsEnabled"); HotKeys.shared.start() } }
    @Published var exportNowPlaying: Bool { didSet { d.set(exportNowPlaying, forKey: "exportNowPlaying") } }
    @Published var lyricsAutoSync: Bool { didSet { d.set(lyricsAutoSync, forKey: "lyricsAutoSync") } }
    @Published var stageStyle: StageStyle { didSet { d.set(stageStyle.rawValue, forKey: "stageStyle") } }
    @Published var lockStyle: LockStyle { didSet { d.set(lockStyle.rawValue, forKey: "lockStyle") } }

    // Face Unlock
    @Published var faceUnlockEnabled: Bool { didSet { d.set(faceUnlockEnabled, forKey: "faceUnlockEnabled") } }
    @Published var faceThreshold: Double { didSet { d.set(faceThreshold, forKey: "faceThreshold") } }
    @Published var faceUnlockMode: FaceUnlockMode { didSet { d.set(faceUnlockMode.rawValue, forKey: "faceUnlockMode") } }
    @Published var faceRandomGesture: Bool { didSet { d.set(faceRandomGesture, forKey: "faceRandomGesture") } }
    @Published var faceRequireLiveness: Bool { didSet { d.set(faceRequireLiveness, forKey: "faceRequireLiveness") } }

    // Météo
    @Published var weatherEnabled: Bool { didSet { d.set(weatherEnabled, forKey: "weatherEnabled") } }
    @Published var weatherCity: String { didSet { d.set(weatherCity, forKey: "weatherCity") } }
    @Published var weatherCelsius: Bool { didSet { d.set(weatherCelsius, forKey: "weatherCelsius") } }
    @Published var weatherUseLocation: Bool { didSet { d.set(weatherUseLocation, forKey: "weatherUseLocation") } }

    // Sons du clavier
    @Published var keySoundProfile: KeySoundProfile { didSet { d.set(keySoundProfile.rawValue, forKey: "keySoundProfile") } }
    @Published var keySoundVolume: Double { didSet { d.set(keySoundVolume, forKey: "keySoundVolume") } }

    private init() {
        d.register(defaults: [
            "preferredPlayer": PreferredPlayer.auto.rawValue,
            "diaryEnabled": true,
            "useAudioCapture": true,
            "browserVideosEnabled": true,
            "calendarEnabled": true,
            "shelfEnabled": true,
            "timerEnabled": true,
            "islandPeekOnTrackChange": true,
            "islandSystemHUD": true,
            "islandHaptics": true,
            "liquidGlass": false,
            "mirrorEnabled": true,
            "weatherUseLocation": true,
            "islandEnabled": true,
            "islandScreen": "",
            "islandExpandOnHover": true,
            "islandHideWhenIdle": true,
            "islandWidth": 440.0,
            "islandWingWidth": 46.0,
            "islandShowVisualizer": true,
            "islandShowLyricLine": true,
            "islandUseArtworkColor": true,
            "islandAccentHex": "#5D8FC7",
            "islandShowAirPods": true,
            "islandCornerRadius": 26.0,
            "lyricsEnabled": true,
            "lyricsStyle": LyricsStyle.karaoke.rawValue,
            "lyricsFontSize": 30.0,
            "lyricsOffsetMs": 0.0,
            "lyricsOnDesktop": true,
            "lyricsOnLockScreen": true,
            "desktopStyle": DesktopStyle.turntable.rawValue,
            "desktopScreen": "",
            "desktopPosition": DesktopPosition.bottomRight.rawValue,
            "desktopScale": 1.0,
            "desktopSpinRPM": 33.3,
            "desktopHideWhenPaused": false,
            "glowEnabled": true,
            "glowScreen": "",
            "glowThickness": 10.0,
            "glowIntensity": 0.8,
            "glowUseArtworkColor": true,
            "glowColorHex": "#FF5EC4",
            "lockEnabled": true,
            "lockShowClock": false,
            "clockStyle": ClockStyle.glass.rawValue,
            "lockCardPosition": LockCardPosition.middle.rawValue,
            "lockStyle": LockStyle.vinyl.rawValue,
            "shortcutsEnabled": true,
            "lyricsAutoSync": true,
            "lockLargeArtwork": true,
            "faceUnlockEnabled": false,
            "faceThreshold": 0.55,
            "faceUnlockMode": FaceUnlockMode.island.rawValue,
            "faceRequireLiveness": true,
            "weatherEnabled": true,
            "weatherCity": "Paris",
            "weatherCelsius": true,
            "keySoundProfile": KeySoundProfile.off.rawValue,
            "keySoundVolume": 0.6,
            "uiSoundsEnabled": true,
        ])

        hasOnboarded = d.bool(forKey: "hasOnboarded")
        preferredPlayer = PreferredPlayer(rawValue: d.string(forKey: "preferredPlayer") ?? "") ?? .auto
        diaryEnabled = d.bool(forKey: "diaryEnabled")
        useAudioCapture = d.bool(forKey: "useAudioCapture")
        browserVideosEnabled = d.bool(forKey: "browserVideosEnabled")
        welcomeDone = d.bool(forKey: "welcomeDone2")
        uiSoundsEnabled = d.bool(forKey: "uiSoundsEnabled")
        timerStopsMusic = d.bool(forKey: "timerStopsMusic")
        calendarEnabled = d.bool(forKey: "calendarEnabled")
        shelfEnabled = d.bool(forKey: "shelfEnabled")
        timerEnabled = d.bool(forKey: "timerEnabled")
        islandPeekOnTrackChange = d.bool(forKey: "islandPeekOnTrackChange")
        islandSystemHUD = d.bool(forKey: "islandSystemHUD")
        islandHaptics = d.bool(forKey: "islandHaptics")
        liquidGlass = d.bool(forKey: "liquidGlass")
        mirrorEnabled = d.bool(forKey: "mirrorEnabled")
        weatherUseLocation = d.bool(forKey: "weatherUseLocation")

        islandEnabled = d.bool(forKey: "islandEnabled")
        islandScreen = d.string(forKey: "islandScreen") ?? ""
        islandExpandOnHover = d.bool(forKey: "islandExpandOnHover")
        islandHideWhenIdle = d.bool(forKey: "islandHideWhenIdle")
        islandWidth = d.double(forKey: "islandWidth")
        islandWingWidth = d.double(forKey: "islandWingWidth")
        islandShowVisualizer = d.bool(forKey: "islandShowVisualizer")
        islandShowLyricLine = d.bool(forKey: "islandShowLyricLine")
        islandUseArtworkColor = d.bool(forKey: "islandUseArtworkColor")
        islandAccentHex = d.string(forKey: "islandAccentHex") ?? "#5D8FC7"
        islandShowAirPods = d.bool(forKey: "islandShowAirPods")
        islandCornerRadius = d.double(forKey: "islandCornerRadius")

        lyricsEnabled = d.bool(forKey: "lyricsEnabled")
        lyricsStyle = LyricsStyle(rawValue: d.string(forKey: "lyricsStyle") ?? "") ?? .karaoke
        lyricsFontSize = d.double(forKey: "lyricsFontSize")
        lyricsOffsetMs = d.double(forKey: "lyricsOffsetMs")
        lyricsOnDesktop = d.bool(forKey: "lyricsOnDesktop")
        lyricsOnLockScreen = d.bool(forKey: "lyricsOnLockScreen")

        deviceFinish = DeviceFinish(rawValue: d.string(forKey: "deviceFinish") ?? "") ?? .satin
        desktopStyle = DesktopStyle(rawValue: d.string(forKey: "desktopStyle") ?? "") ?? .turntable
        desktopScreen = d.string(forKey: "desktopScreen") ?? ""
        desktopPosition = DesktopPosition(rawValue: d.string(forKey: "desktopPosition") ?? "") ?? .bottomRight
        desktopScale = d.double(forKey: "desktopScale")
        desktopSpinRPM = d.double(forKey: "desktopSpinRPM")
        desktopHideWhenPaused = d.bool(forKey: "desktopHideWhenPaused")

        glowEnabled = d.bool(forKey: "glowEnabled")
        glowScreen = d.string(forKey: "glowScreen") ?? ""
        glowThickness = d.double(forKey: "glowThickness")
        glowIntensity = d.double(forKey: "glowIntensity")
        glowUseArtworkColor = d.bool(forKey: "glowUseArtworkColor")
        glowColorHex = d.string(forKey: "glowColorHex") ?? "#FF5EC4"

        lockEnabled = d.bool(forKey: "lockEnabled")
        lockShowClock = d.bool(forKey: "lockShowClock")
        clockStyle = ClockStyle(rawValue: d.string(forKey: "clockStyle") ?? "") ?? .glass
        // Anciennes valeurs « top »/« bottom » (chevauchaient l'heure ou le mot de passe de macOS) → centre.
        lockCardPosition = LockCardPosition(rawValue: d.string(forKey: "lockCardPosition") ?? "") ?? .middle
        shortcutsEnabled = d.bool(forKey: "shortcutsEnabled")
        exportNowPlaying = d.bool(forKey: "exportNowPlaying")
        lyricsAutoSync = d.bool(forKey: "lyricsAutoSync")
        stageStyle = StageStyle(rawValue: d.string(forKey: "stageStyle") ?? "") ?? .scroll
        lockStyle = LockStyle(rawValue: d.string(forKey: "lockStyle") ?? "") ?? .vinyl
        lockLargeArtwork = d.bool(forKey: "lockLargeArtwork")

        faceUnlockEnabled = d.bool(forKey: "faceUnlockEnabled")
        faceThreshold = d.double(forKey: "faceThreshold")
        faceUnlockMode = FaceUnlockMode(rawValue: d.string(forKey: "faceUnlockMode") ?? "") ?? .island
        faceRandomGesture = d.bool(forKey: "faceRandomGesture")
        faceRequireLiveness = d.bool(forKey: "faceRequireLiveness")

        weatherEnabled = d.bool(forKey: "weatherEnabled")
        weatherCity = d.string(forKey: "weatherCity") ?? "Paris"
        weatherCelsius = d.bool(forKey: "weatherCelsius")

        keySoundProfile = KeySoundProfile(rawValue: d.string(forKey: "keySoundProfile") ?? "") ?? .off
        keySoundVolume = d.double(forKey: "keySoundVolume")
    }
}
