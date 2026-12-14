import AppKit
import AVFoundation
import EventKit
import CoreLocation
import CoreBluetooth
import ApplicationServices

/// Toutes les autorisations de Platine au même endroit : état réel, demande, et retour dans Platine
/// dès que l'autorisation est donnée dans Réglages Système.
final class Permissions: ObservableObject {
    static let shared = Permissions()

    enum Kind: String, CaseIterable, Identifiable {
        case spotify, music, audio, accessibility, camera, calendar, location, bluetooth
        var id: String { rawValue }

        var title: String {
            switch self {
            case .spotify: return String(localized: "Piloter Spotify")
            case .music: return String(localized: "Piloter Musique")
            case .audio: return String(localized: "Écouter le son du Mac")
            case .accessibility: return String(localized: "Accessibilité")
            case .camera: return String(localized: "Caméra")
            case .calendar: return String(localized: "Calendrier")
            case .location: return "Position"
            case .bluetooth: return "Bluetooth"
            }
        }

        var symbol: String {
            switch self {
            case .spotify, .music: return "music.note"
            case .audio: return "waveform"
            case .accessibility: return "accessibility"
            case .camera: return "camera"
            case .calendar: return "calendar"
            case .location: return "location"
            case .bluetooth: return "airpods"
            }
        }

        /// À quoi elle sert, en une phrase.
        var purpose: String {
            switch self {
            case .spotify: return String(localized: "Lire le morceau en cours et commander la lecture dans Spotify.")
            case .music: return String(localized: "Lire le morceau en cours et commander la lecture dans Musique.")
            case .audio: return String(localized: "Animer l'île et le contour de l'écran au vrai rythme. Rien n'est enregistré.")
            case .accessibility: return String(localized: "Sons du clavier dans toutes les apps, et Face Unlock qui tape votre mot de passe.")
            case .camera: return String(localized: "Face Unlock et le miroir de l'île, seulement quand vous les utilisez.")
            case .calendar: return String(localized: "Vos prochains événements dans l'île.")
            case .location: return String(localized: "La météo de l'endroit où vous êtes (sinon : une ville au choix).")
            case .bluetooth: return String(localized: "Vos AirPods et leur batterie quand ils se connectent.")
            }
        }

        /// Indispensable au cœur de l'app, ou seulement pour une fonction.
        var essential: Bool { self == .spotify || self == .music || self == .audio }

        /// Volet de Réglages Système à ouvrir.
        var settingsAnchor: String {
            switch self {
            case .spotify, .music: return "Privacy_Automation"
            case .audio: return "Privacy_AudioCapture"
            case .accessibility: return "Privacy_Accessibility"
            case .camera: return "Privacy_Camera"
            case .calendar: return "Privacy_Calendars"
            case .location: return "Privacy_LocationServices"
            case .bluetooth: return "Privacy_Bluetooth"
            }
        }
    }

    enum State: Equatable {
        case granted, denied, notAsked
        /// L'app à piloter n'est pas lancée (on ne peut pas savoir) ou pas installée.
        case appNotRunning, appMissing
        /// Matériel absent (pas de caméra…).
        case unavailable

        var label: String {
            switch self {
            case .granted: return String(localized: "Autorisé")
            case .denied: return String(localized: "Refusé")
            case .notAsked: return String(localized: "Pas encore demandé")
            case .appNotRunning: return String(localized: "Lancez l'app pour vérifier")
            case .appMissing: return String(localized: "App non installée")
            case .unavailable: return String(localized: "Indisponible sur ce Mac")
            }
        }
    }

    @Published private(set) var states: [Kind: State] = [:]
    /// Autorisation que l'on attend (Réglages Système ouverts) : Platine revient au premier plan quand elle arrive.
    @Published private(set) var waitingFor: Kind?
    private var pollTimer: Timer?
    private var waitDeadline = Date.distantPast
    private let automationQueue = DispatchQueue(label: "platine.permissions.automation")

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    func state(_ kind: Kind) -> State { states[kind] ?? .notAsked }

    // MARK: - Lecture de l'état

    func refresh() {
        var s: [Kind: State] = states
        s[.accessibility] = AXIsProcessTrusted() ? .granted : .notAsked
        s[.camera] = Self.cameraState()
        s[.calendar] = Self.calendarState()
        s[.location] = Self.locationState()
        s[.bluetooth] = Self.bluetoothState()
        s[.audio] = Self.audioState()
        if s != states { states = s }
        refreshAutomation()
    }

    private func refreshAutomation() {
        automationQueue.async { [weak self] in
            let spotify = Self.automationState(bundleID: "com.spotify.client", ask: false)
            let music = Self.automationState(bundleID: "com.apple.Music", ask: false)
            DispatchQueue.main.async {
                guard let self else { return }
                var s = self.states
                s[.spotify] = spotify
                s[.music] = music
                if s != self.states { self.states = s }
                self.checkWaiting()
            }
        }
    }

    private static func cameraState() -> State {
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: SystemInfo.cameraTypes, mediaType: .video, position: .unspecified)
        if session.devices.isEmpty { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .notAsked
        }
    }

    private static func calendarState() -> State {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess, .writeOnly: return .granted
        case .denied, .restricted: return .denied
        default: return .notAsked
        }
    }

    private static func locationState() -> State {
        if !CLLocationManager.locationServicesEnabled() { return .denied }
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorized: return .granted
        case .denied, .restricted: return .denied
        default: return .notAsked
        }
    }

    private static func bluetoothState() -> State {
        switch CBManager.authorization {
        case .allowedAlways: return .granted
        case .denied, .restricted: return .denied
        default: return .notAsked
        }
    }

    // L'autorisation « Enregistrement audio » n'a pas d'API publique de lecture.
    // On passe par le service TCC (même méthode que l'exemple open source AudioCap), sans planter s'il manque.
    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @escaping (Bool) -> Void) -> Void
    private static let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    /// Réponse brute de macOS pour l'écoute du son (0 = autorisé, 1 = refusé, autre = pas encore demandé).
    static func audioPreflight() -> Int? {
        guard let tcc, let sym = dlsym(tcc, "TCCAccessPreflight") else { return nil }
        return Int(unsafeBitCast(sym, to: PreflightFn.self)("kTCCServiceAudioCapture" as CFString, nil))
    }

    private static func audioState() -> State {
        if AudioLevelMonitor.shared.isReceiving { return .granted }
        guard let tcc, let sym = dlsym(tcc, "TCCAccessPreflight") else { return .notAsked }
        let preflight = unsafeBitCast(sym, to: PreflightFn.self)
        switch preflight("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .notAsked
        }
    }

    /// Autorisation d'envoyer des Apple Events à une app. Ne jamais appeler sur le fil principal (peut bloquer).
    private static func automationState(bundleID: String, ask: Bool) -> State {
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) == nil { return .appMissing }
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .notAsked }
        let status = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        case OSStatus(procNotFound): return .appNotRunning
        default: return .notAsked
        }
    }

    // MARK: - Demande

    /// Bouton « Autoriser » : fait apparaître la demande de macOS quand c'est encore possible,
    /// sinon ouvre le bon volet de Réglages Système. Platine revient au premier plan dès que c'est accordé.
    func request(_ kind: Kind) {
        let current = state(kind)
        switch kind {
        case .spotify, .music:
            let id = kind == .spotify ? "com.spotify.client" : "com.apple.Music"
            if current == .appMissing { return }
            if current == .appNotRunning, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] _, _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.request(kind) }
                }
                return
            }
            if current == .denied { openSettings(kind); return }
            automationQueue.async { [weak self] in
                _ = Self.automationState(bundleID: id, ask: true)
                DispatchQueue.main.async { self?.refresh() }
            }
        case .accessibility:
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            openSettings(kind)
        case .camera:
            if current == .notAsked {
                AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            } else { openSettings(kind) }
        case .calendar:
            if current == .notAsked {
                Prefs.shared.calendarEnabled = true
                CalendarService.shared.requestAccessIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }
            } else { openSettings(kind) }
        case .location:
            if current == .notAsked {
                Prefs.shared.weatherEnabled = true
                Prefs.shared.weatherUseLocation = true
                WeatherService.shared.refresh()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }
            } else { openSettings(kind) }
        case .bluetooth:
            if current == .notAsked {
                // Créer un gestionnaire Bluetooth fait apparaître la demande de macOS.
                bluetoothProbe = CBCentralManager(delegate: nil, queue: nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refresh() }
            } else { openSettings(kind) }
        case .audio:
            if current == .notAsked, let tcc = Self.tcc, let sym = dlsym(tcc, "TCCAccessRequest") {
                let req = unsafeBitCast(sym, to: RequestFn.self)
                req("kTCCServiceAudioCapture" as CFString, nil) { [weak self] _ in
                    DispatchQueue.main.async { self?.refresh() }
                }
            } else { openSettings(kind) }
        }
        startWaiting(for: kind)
    }

    private var bluetoothProbe: CBCentralManager?

    func openSettings(_ kind: Kind) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind.settingsAnchor)") {
            NSWorkspace.shared.open(url)
        }
        startWaiting(for: kind)
    }

    // MARK: - Retour dans Platine

    private func startWaiting(for kind: Kind) {
        waitingFor = kind
        waitDeadline = Date().addingTimeInterval(180)
        pollTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            if Date() > self.waitDeadline { self.stopWaiting(); return }
            self.refresh()
        }
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func checkWaiting() {
        guard let kind = waitingFor, state(kind) == .granted else { return }
        stopWaiting()
        Diagnostics.log(String(localized: "Autorisation accordée : \(kind.title)"))
        UISound.play(.success)
        // Revenir là où l'utilisateur a cliqué.
        NSApp.activate(ignoringOtherApps: true)
    }

    private func stopWaiting() {
        pollTimer?.invalidate()
        pollTimer = nil
        waitingFor = nil
    }

    /// Résumé pour le rapport de diagnostic.
    var summary: [(String, String)] {
        Kind.allCases.map { ($0.title, state($0).label) }
    }
}
