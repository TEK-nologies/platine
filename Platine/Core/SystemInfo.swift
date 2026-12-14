import AppKit
import AVFoundation
import IOKit
import CoreAudio
import LocalAuthentication

/// Ce que Platine sait de ce Mac : modèle, puce, écrans, caméras, USB, sortie audio, lecteurs installés.
/// Sert à adapter l'app (encoche ou non, caméra ou non…) et au rapport de diagnostic.
/// Aucune donnée personnelle (ni numéro de série, ni nom d'utilisateur, ni nom du Mac).
struct SystemInfo {
    struct Display: Hashable {
        let name: String
        let pixels: String
        let hasNotch: Bool
        let isMain: Bool
    }

    struct Camera: Hashable {
        let name: String
        let kind: String
    }

    struct USBDevice: Hashable {
        let name: String
        let vendor: String
    }

    let macName: String
    let modelID: String
    let chip: String
    let architecture: String
    let memoryGB: Int
    let macOS: String
    let displays: [Display]
    let cameras: [Camera]
    let usb: [USBDevice]
    let audioOutput: String
    let touchID: Bool
    let players: [(name: String, installed: Bool)]
    let appVersion: String
    let lockScreenAPI: Bool

    static let cameraTypes: [AVCaptureDevice.DeviceType] = {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external]
        types.append(.continuityCamera)
        return types
    }()

    static func current() -> SystemInfo {
        let product = deviceTreeString("product-name")
        let soc = deviceTreeString("product-soc-name")
        let model = sysctlString("hw.model") ?? "Mac"
        var arch = "Apple Silicon"
        #if arch(x86_64)
        arch = isTranslated() ? "Apple Silicon (Rosetta)" : "Intel"
        #endif
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let version = "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
        let players: [(String, String)] = [
            ("Spotify", "com.spotify.client"), ("Musique", "com.apple.Music"),
            ("Safari", "com.apple.Safari"), ("Chrome", "com.google.Chrome"), ("Arc", "company.thebrowser.Browser"),
            ("Brave", "com.brave.Browser"), ("Edge", "com.microsoft.edgemac"),
        ]
        return SystemInfo(
            macName: product ?? marketingFallback(model),
            modelID: model,
            chip: soc ?? sysctlString("machdep.cpu.brand_string") ?? "Inconnue",
            architecture: arch,
            memoryGB: Int(ProcessInfo.processInfo.physicalMemory / 1_073_741_824),
            macOS: version,
            displays: NSScreen.screens.map { s in
                let scale = s.backingScaleFactor
                return Display(name: s.localizedName,
                               pixels: "\(Int(s.frame.width * scale)) × \(Int(s.frame.height * scale))",
                               hasNotch: s.notchSize != nil,
                               isMain: s == NSScreen.screens.first)
            },
            cameras: AVCaptureDevice.DiscoverySession(deviceTypes: cameraTypes, mediaType: .video, position: .unspecified)
                .devices.map { d in
                    let kind: String
                    switch d.deviceType {
                    case .builtInWideAngleCamera: kind = String(localized: "intégrée")
                    case .continuityCamera: kind = String(localized: "iPhone (Continuité)")
                    default: kind = "externe (USB)"
                    }
                    return Camera(name: friendlyCameraName(d.localizedName), kind: kind)
                },
            usb: usbDevices(),
            audioOutput: defaultOutputName() ?? String(localized: "Inconnue"),
            touchID: LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
            players: players.map { ($0.0, NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.1) != nil) },
            appVersion: (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "?",
            lockScreenAPI: SkyLightBridge.shared.isAvailable
        )
    }

    var hasNotch: Bool { displays.contains(where: \.hasNotch) }

    // MARK: - Lecture du matériel

    /// Beaucoup de webcams s'annoncent « USB Camera VID:1133 PID:2075 » : on remplace par le nom du fabricant.
    static func friendlyCameraName(_ raw: String) -> String {
        let vendors: [Int: String] = [1133: "Logitech", 1118: "Microsoft", 5426: "Razer", 4057: "Elgato", 1452: "Apple",
                                      11669: "Anker", 3141: "Insta360", 10429: "OBSBOT", 1266: "Creative", 2830: "AVerMedia"]
        guard let r = raw.range(of: #"VID:(\d+)"#, options: .regularExpression) else { return raw }
        let id = Int(raw[r].dropFirst(4)) ?? 0
        guard let vendor = vendors[id] else { return raw }
        return "Webcam \(vendor) (\(raw))"
    }

    /// Nom commercial (« MacBook Air (M3, 2024) ») lu dans l'arbre des périphériques des Mac Apple Silicon.
    private static func deviceTreeString(_ key: String) -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let data = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Data else { return nil }
        let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "\0 "))
        return s.isEmpty ? nil : s
    }

    private static func marketingFallback(_ model: String) -> String {
        if model.hasPrefix("MacBookAir") { return "MacBook Air" }
        if model.hasPrefix("MacBookPro") { return "MacBook Pro" }
        if model.hasPrefix("Macmini") { return "Mac mini" }
        if model.hasPrefix("iMac") { return "iMac" }
        if model.hasPrefix("MacPro") { return "Mac Pro" }
        return model
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    private static func isTranslated() -> Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &value, &size, nil, 0) == 0 && value == 1
    }

    /// Périphériques USB branchés (hors concentrateurs), pour voir d'un coup d'œil si une caméra est bien reconnue.
    private static func usbDevices() -> [USBDevice] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [USBDevice] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            func prop(_ key: String) -> String? {
                IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            }
            guard let name = prop(String(localized: "USB Product Name")) ?? prop("kUSBProductString") else { continue }
            if name.localizedCaseInsensitiveContains("hub") { continue }
            result.append(USBDevice(name: name, vendor: prop(String(localized: "USB Vendor Name")) ?? prop("kUSBVendorString") ?? ""))
        }
        return result
    }

    private static func defaultOutputName() -> String? {
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return nil }
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }
}

// MARK: - Vérifications

/// Un point vérifié, avec qui est en cause s'il y a un souci : l'app, un réglage de macOS, ou le Mac lui-même.
struct HealthCheck: Identifiable {
    enum Level { case ok, info, warning }
    enum Owner: String { case app = "Platine", setting = "Réglage de macOS", mac = "Ce Mac", other = "Autre app ou réseau" }

    let id = UUID()
    let title: String
    let detail: String
    let level: Level
    let owner: Owner?
    var fix: (() -> Void)? = nil
    var fixLabel: String? = nil
}

enum HealthChecks {
    static func run(_ info: SystemInfo) -> [HealthCheck] {
        var out: [HealthCheck] = []
        let perms = Permissions.shared
        let music = MusicController.shared

        // Lecteurs
        let installed = info.players.filter(\.installed).map(\.name)
        if !installed.contains("Spotify") && !installed.contains(String(localized: "Musique")) {
            out.append(.init(title: String(localized: "Aucun lecteur compatible"), detail: String(localized: "Installez Spotify ou utilisez l'app Musique."), level: .warning, owner: .mac))
        } else {
            out.append(.init(title: String(localized: "Lecteurs installés"), detail: installed.joined(separator: ", "), level: .ok, owner: nil))
        }
        if let err = music.lastError {
            out.append(.init(title: String(localized: "Le lecteur ne répond pas"), detail: err, level: .warning, owner: .other,
                             fix: { perms.openSettings(.spotify) }, fixLabel: "Automatisation…"))
        }

        // Autorisations essentielles
        for kind in [Permissions.Kind.spotify, .music, .audio] {
            let s = perms.state(kind)
            if s == .denied {
                out.append(.init(title: String(localized: "\(kind.title) : refusé"), detail: kind.purpose, level: .warning, owner: .setting,
                                 fix: { perms.request(kind) }, fixLabel: "Autoriser…"))
            }
        }

        // Écran
        if info.hasNotch {
            out.append(.init(title: String(localized: "Écran avec encoche"), detail: String(localized: "L'île se loge dans l'encoche."), level: .ok, owner: nil))
        } else {
            out.append(.init(title: "Pas d'encoche", detail: String(localized: "L'île s'affiche en haut de l'écran, sous forme de pastille noire. Tout fonctionne pareil."), level: .info, owner: nil))
        }

        // Caméra
        if info.cameras.isEmpty {
            out.append(.init(title: String(localized: "Aucune caméra"), detail: String(localized: "Face Unlock et le miroir ne sont pas disponibles. Branchez une webcam USB ou utilisez un iPhone (Caméra de Continuité)."), level: .info, owner: .mac))
        } else if perms.state(.camera) == .denied {
            out.append(.init(title: String(localized: "Caméra refusée"), detail: String(localized: "Face Unlock et le miroir en ont besoin."), level: .warning, owner: .setting,
                             fix: { perms.request(.camera) }, fixLabel: "Autoriser…"))
        }

        // Face Unlock
        let face = FaceUnlockService.shared
        if Prefs.shared.faceUnlockEnabled {
            if perms.state(.accessibility) != .granted {
                out.append(.init(title: String(localized: "Face Unlock ne peut pas taper le mot de passe"), detail: String(localized: "Il faut l'autorisation Accessibilité."), level: .warning, owner: .setting,
                                 fix: { perms.request(.accessibility) }, fixLabel: "Autoriser…"))
            }
            if !face.hasPassword || !face.isEnrolled {
                out.append(.init(title: String(localized: "Face Unlock pas terminé"), detail: String(localized: "Enregistrez le mot de passe et votre visage dans Réglages › Face Unlock."), level: .warning, owner: .app))
            }
        }
        if info.touchID {
            out.append(.init(title: String(localized: "Touch ID présent"), detail: String(localized: "Ce Mac a Touch ID : plus sûr que Face Unlock pour déverrouiller."), level: .info, owner: nil))
        }

        // Écran verrouillé
        if !info.lockScreenAPI {
            out.append(.init(title: String(localized: "Écran verrouillé indisponible"), detail: String(localized: "Cette version de macOS ne laisse pas Platine s'afficher sur l'écran verrouillé."), level: .info, owner: .mac))
        }

        // Paroles
        switch LyricsStore.shared.status {
        case .notFound:
            out.append(.init(title: String(localized: "Paroles introuvables pour ce morceau"), detail: String(localized: "LRCLIB ne les a pas. Ce n'est pas une panne."), level: .info, owner: .other))
        default: break
        }
        if let err = AudioLevelMonitor.shared.captureError {
            out.append(.init(title: String(localized: "Écoute du son bloquée"), detail: err, level: .warning, owner: .setting,
                             fix: { perms.request(.audio) }, fixLabel: "Autoriser…"))
        }
        return out
    }

    /// Rapport texte à copier (pour demander de l'aide). Sans numéro de série ni nom d'utilisateur.
    static func report(_ info: SystemInfo, checks: [HealthCheck], network: String) -> String {
        var r: [String] = []
        r.append("Platine \(info.appVersion) — rapport de diagnostic")
        r.append("Mac : \(info.macName) (\(info.modelID)), \(info.chip), \(info.architecture), \(info.memoryGB) Go")
        r.append("Système : \(info.macOS)")
        r.append("Écrans : " + info.displays.map { "\($0.name) \($0.pixels)\($0.hasNotch ? " encoche" : "")" }.joined(separator: " ; "))
        r.append("Caméras : " + (info.cameras.isEmpty ? "aucune" : info.cameras.map { "\($0.name) (\($0.kind))" }.joined(separator: " ; ")))
        r.append("USB : " + (info.usb.isEmpty ? "aucun" : info.usb.map(\.name).joined(separator: " ; ")))
        r.append("Sortie audio : \(info.audioOutput)")
        r.append("Lecteurs : " + info.players.map { "\($0.name)=\($0.installed ? "oui" : "non")" }.joined(separator: " "))
        r.append("Écran verrouillé (SkyLight) : \(info.lockScreenAPI ? "disponible" : "indisponible")")
        r.append("Réseau (LRCLIB / Open-Meteo) : \(network)")
        r.append("")
        r.append("Autorisations :")
        for (k, v) in Permissions.shared.summary { r.append("  \(k) : \(v)") }
        r.append("")
        r.append("Vérifications :")
        for c in checks {
            let mark = c.level == .ok ? "✓" : c.level == .info ? "i" : "!"
            r.append("  [\(mark)] \(c.title) — \(c.detail)\(c.owner.map { " (\($0.rawValue))" } ?? "")")
        }
        r.append("")
        r.append("Dernières lignes du journal :")
        if let log = try? String(contentsOf: Diagnostics.fileURL, encoding: .utf8) {
            r.append(contentsOf: log.split(separator: "\n").suffix(40).map(String.init))
        }
        return r.joined(separator: "\n")
    }

    /// Vérifie que les deux services en ligne répondent.
    static func checkNetwork() async -> String {
        @Sendable func ok(_ url: String) async -> Bool {
            var req = URLRequest(url: URL(string: url)!)
            req.timeoutInterval = 6
            guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
            return ((resp as? HTTPURLResponse)?.statusCode ?? 500) < 500
        }
        async let lrclib = ok("https://lrclib.net/api/search?q=test")
        async let meteo = ok("https://api.open-meteo.com/v1/forecast?latitude=48.85&longitude=2.35&current=temperature_2m")
        let (a, b) = await (lrclib, meteo)
        return "LRCLIB \(a ? "joignable" : "injoignable"), Open-Meteo \(b ? "joignable" : "injoignable")"
    }
}
