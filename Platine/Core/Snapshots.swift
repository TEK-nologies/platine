import AppKit
import SwiftUI

/// Photographie les fenêtres de Platine en PNG (sans autorisation d'enregistrement d'écran) :
/// ~/Library/Application Support/Platine/Snapshots/. Sert à vérifier le rendu, et à le montrer.
/// Déclenché par platine://snapshot.
enum Snapshots {
    static var directory: URL { AppFiles.subdirectory("Snapshots") }

    /// Île fermée, île ouverte (chaque onglet), bureau, écran verrouillé simulé, puis réglages.
    static func captureAll() {
        let island = IslandController.shared
        let wasEnabled = Prefs.shared.islandEnabled
        if !wasEnabled { Prefs.shared.islandEnabled = true }

        var steps: [(TimeInterval, () -> Void)] = []
        steps.append((1.0, { save(island.windowForSnapshot, "1-ile-fermee") }))
        for (i, tab) in IslandTab.enabled.enumerated() where tab != .mirror {   // pas de caméra pour une capture
            steps.append((0.2, { island.forceExpanded(tab: tab) }))
            steps.append((1.2, { save(island.windowForSnapshot, "2-ile-\(i)-\(tab.rawValue)") }))
        }
        steps.append((0.1, { island.releaseForced() }))
        steps.append((0.6, { island.showPeek(.nowPlaying, duration: 3) }))
        steps.append((0.9, { save(island.windowForSnapshot, "2-ile-apercu") }))
        // Minuteur d'essai (annulé aussitôt) : île fermée avec la bulle, puis onglet ouvert.
        if !TimerStore.shared.isActive {
            steps.append((3.2, { TimerStore.shared.start(minutes: 25) }))
            steps.append((1.0, { save(island.windowForSnapshot, "2-ile-minuteur-bulle") }))
            steps.append((0.1, { island.forceExpanded(tab: .timer) }))
            steps.append((1.0, { save(island.windowForSnapshot, "2-ile-minuteur-ouvert") }))
            steps.append((0.1, { TimerStore.shared.cancel(); island.releaseForced() }))
        }
        let userStyle = Prefs.shared.desktopStyle
        steps.append((2.0, { save(DesktopController.shared.windowForSnapshot, "3-bureau-\(userStyle.rawValue)") }))
        if userStyle != .turntable {
            steps.append((0.1, { Prefs.shared.desktopStyle = .turntable }))
        }
        steps.append((3.0, { save(DesktopController.shared.windowForSnapshot, "3-platine") }))
        if userStyle != .turntable {
            steps.append((0.1, { Prefs.shared.desktopStyle = userStyle }))
        }
        steps.append((0.1, { save(DesktopController.shared.lyricsWindowForSnapshot, "3-paroles") }))
        steps.append((0.1, { renderOffscreen(size: CGSize(width: 520, height: 420), "4-ecran-verrouille") }))
        steps.append((0.1, { renderFaceRings() }))
        steps.append((0.1, { renderStages() }))
        steps.append((0.1, {
            if !wasEnabled { Prefs.shared.islandEnabled = false }
            Diagnostics.log("Captures enregistrées dans \(directory.path)")
        }))

        var delay: TimeInterval = 0
        for (wait, action) in steps {
            delay += wait
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: action)
        }
    }

    /// Fenêtres de réglages et assistant, rendus hors écran (platine://snapshot-ui).
    static func captureUI() {
        let shots: [(String, CGSize, AnyView)] = [
            ("6-bienvenue-1", CGSize(width: 640, height: 600), AnyView(WelcomeView(startPage: 0))),
            ("6-bienvenue-2-mac", CGSize(width: 640, height: 600), AnyView(WelcomeView(startPage: 1))),
            ("6-bienvenue-3-autorisations", CGSize(width: 640, height: 600), AnyView(WelcomeView(startPage: 2))),
            ("6-bienvenue-4-choix", CGSize(width: 640, height: 600), AnyView(WelcomeView(startPage: 3))),
            ("7-reglages-general", CGSize(width: 820, height: 640), AnyView(SettingsView(section: .general))),
            ("7-reglages-autorisations", CGSize(width: 820, height: 640), AnyView(SettingsView(section: .permissions))),
            ("7-reglages-ce-mac", CGSize(width: 820, height: 900), AnyView(SettingsView(section: .mac))),
            ("7-reglages-face", CGSize(width: 820, height: 900), AnyView(SettingsView(section: .face))),
            ("7-reglages-ile", CGSize(width: 820, height: 760), AnyView(SettingsView(section: .island))),
            ("7-reglages-paroles", CGSize(width: 820, height: 640), AnyView(SettingsView(section: .lyrics))),
        ]
        var delay: TimeInterval = 0
        for (name, size, view) in shots {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let w = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height),
                                 styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentViewController = NSHostingController(rootView: view)
                w.setContentSize(size)
                w.orderFrontRegardless()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    save(w, name)
                    w.orderOut(nil)
                }
            }
            delay += 3
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.5) { Diagnostics.log("Captures d'interface enregistrées") }
    }

    private static func save(_ window: NSWindow?, _ name: String) {
        guard let view = window?.contentView, view.bounds.width > 0, view.bounds.height > 0 else {
            Diagnostics.log("Capture \(name) : fenêtre absente")
            return
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        write(rep, name)
    }

    /// Écran entier, réduit de moitié : zones réservées par macOS (heure + lecteur d'Apple en haut,
    /// photo + mot de passe en bas) en gris, et la fenêtre de Platine à sa vraie place.
    private static func renderOffscreen(size: CGSize, _ name: String) {
        MainActor.assumeIsolated {
            let screen = NSScreen.main ?? NSScreen.screens[0]
            let f = screen.frame
            let w = LockScreenController.shared.lockFrame
            let k: CGFloat = 0.5
            let zone = { (text: String) in
                RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.18))
                    .overlay(Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.8)))
            }
            let board = ZStack(alignment: .topLeading) {
                LinearGradient(colors: [.indigo, .purple, .black], startPoint: .top, endPoint: .bottom)
                zone("macOS : date, heure, lecteur d'Apple")
                    .frame(width: 520 * k * 1.4, height: f.height * 0.3 * k)
                    .offset(x: (f.width / 2 - 520 * 0.7) * k, y: f.height * 0.06 * k)
                zone("macOS : votre photo, mot de passe")
                    .frame(width: 320 * k, height: f.height * 0.14 * k)
                    .offset(x: (f.width / 2 - 160) * k, y: f.height * 0.80 * k)
                LockScreenView(preview: true)
                    .frame(width: w.width, height: w.height)
                    .overlay(Rectangle().stroke(.yellow.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
                    .scaleEffect(k, anchor: .topLeading)
                    .offset(x: (w.minX - f.minX) * k, y: (f.maxY - w.maxY) * k)
            }
            .frame(width: f.width * k, height: f.height * k, alignment: .topLeading)
            .clipped()
            let renderer = ImageRenderer(content: board)
            renderer.scale = 1
            guard let cg = renderer.cgImage else { return }
            write(NSBitmapImageRep(cgImage: cg), name)
        }
    }

    /// Mode Scène dans ses trois styles (rendu hors écran, 1440×900).
    private static func renderStages() {
        MainActor.assumeIsolated {
            let prefs = Prefs.shared
            let saved = prefs.stageStyle
            for style in StageStyle.allCases {
                prefs.stageStyle = style
                let renderer = ImageRenderer(content: LyricsStageView(preview: true).frame(width: 1440, height: 900))
                renderer.scale = 1
                if let cg = renderer.cgImage { write(NSBitmapImageRep(cgImage: cg), "8-scene-\(style.rawValue)") }
            }
            prefs.stageStyle = saved
        }
    }

    /// Planche de l'anneau Face Unlock dans ses quatre états.
    private static func renderFaceRings() {
        MainActor.assumeIsolated {
            let board = HStack(spacing: 40) {
                ForEach(Array(zip(["Scan", "Enregistrement", "Reconnu", "Refusé"],
                                  [FaceUnlockService.Phase.scanning, .enrolling, .matched, .failed("Non")])), id: \.0) { label, phase in
                    VStack(spacing: 12) {
                        FaceScanRing(phase: phase, progress: 0.62, size: 120)
                        Text(label).foregroundStyle(.white)
                    }
                }
            }
            .padding(30)
            .background(Color.black)
            let renderer = ImageRenderer(content: board)
            renderer.scale = 2
            guard let cg = renderer.cgImage else { return }
            write(NSBitmapImageRep(cgImage: cg), "5-face-unlock")
        }
    }

    private static func write(_ rep: NSBitmapImageRep, _ name: String) {
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: directory.appendingPathComponent(name + ".png"))
    }
}
