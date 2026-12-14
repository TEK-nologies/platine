import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var diaryWindow: NSWindow?
    private var welcomeWindow: NSWindow?

    /// Pendant les tests automatiques, l'app sert seulement d'hôte : on ne lance rien.
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isRunningTests else { return }
        setupStatusItem()
        Diagnostics.keepPreviousLog()
        Diagnostics.log(String(localized: "=== Lancement de Platine \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "") — accessibilité=\(AXIsProcessTrusted()) écrans=\(NSScreen.screens.map(\.localizedName))"))

        MusicController.shared.start()
        LyricsStore.shared.start()
        AudioLevelMonitor.shared.start()
        WeatherService.shared.start()
        CalendarService.shared.start()
        AirPodsMonitor.shared.start()
        KeySoundService.shared.start()
        ListeningDiary.shared.start()
        SystemEvents.shared.start()

        IslandController.shared.start()
        DesktopController.shared.start()
        BeatGlowController.shared.start()
        LockScreenController.shared.start()
        HotKeys.shared.start()
        NowPlayingExport.shared.start()
        LyricsAutoSync.shared.start()

        Permissions.shared.refresh()
        if !Prefs.shared.welcomeDone {
            openWelcome()
        }
    }

    // MARK: - Liens platine:// (Raccourcis, scripts, Alfred, Raycast…)

    /// platine://play-pause, next, previous, settings, diary, island-toggle, island-open/<onglet>, island-close, stage, stage-style/<style>, snapshot
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "platine" {
            let action = url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let arg = url.host == nil ? nil : url.pathComponents.dropFirst().first
            Diagnostics.log(String(localized: "Lien reçu : platine://\(action)"))
            switch action {
            case "island-open":
                IslandController.shared.scriptOpen(tab: arg.flatMap(IslandTab.init(rawValue:)) ?? .music)
            case "island-close": IslandController.shared.scriptClose()
            case "stage-style":
                if let style = arg.flatMap(StageStyle.init(rawValue:)) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { Prefs.shared.stageStyle = style }
                }
            case "play-pause": MusicController.shared.playPause()
            case "next": MusicController.shared.next()
            case "previous": MusicController.shared.previous()
            case "settings": openSettings()
            case "welcome": openWelcome()
            case "diagnostic": openSettings(section: .mac)
            case "diary": openDiary()
            case "stage", "lyrics-stage": LyricsStageController.shared.toggle()
            case "resync": LyricsAutoSync.shared.recalibrate()
            case "island-toggle": Prefs.shared.islandEnabled.toggle()
            case "snapshot": Snapshots.captureAll()
            case "snapshot-ui": Snapshots.captureUI()
            #if PLATINE_DEMO
            case "record": DemoRecorder.shared.record(seconds: arg.flatMap(Double.init) ?? 60)
            case "record-cursor": DemoRecorder.shared.record(seconds: arg.flatMap(Double.init) ?? 60, cursor: true)
            case "gesture": DemoGestures.run(arg ?? "")
            case "sleeve": NotificationCenter.default.post(name: .platineDemoSleeve, object: nil)
            case "wallpaper": DemoWallpaper.set(arg ?? "restore")
            case "lock": LockScreenController.lockNow()
            case "seek": if let t = arg.flatMap(Double.init) { MusicController.shared.seek(to: t) }
            #endif
            default: break
            }
        }
    }

    // MARK: - Barre des menus

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "Platine")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let music = MusicController.shared
        let nowPlaying = music.track.map { "\($0.title) — \($0.artist)" } ?? String(localized: "Rien en lecture")
        let header = NSMenuItem(title: nowPlaying, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        add(menu, music.isPlaying ? String(localized: "Pause") : String(localized: "Lecture"), #selector(playPause))
        add(menu, String(localized: "Morceau suivant"), #selector(nextTrack))
        add(menu, String(localized: "Morceau précédent"), #selector(previousTrack))
        add(menu, String(localized: "Paroles en grand (Scène)"), #selector(openStage))
        menu.addItem(.separator())
        add(menu, String(localized: "Journal d'écoute…"), #selector(openDiary))
        add(menu, String(localized: "Ce Mac et diagnostic…"), #selector(openDiagnostic))
        add(menu, String(localized: "Assistant de bienvenue…"), #selector(openWelcome))
        add(menu, String(localized: "Réglages…"), #selector(openSettingsMenu), key: ",")
        menu.addItem(.separator())
        if Support.url != nil { add(menu, String(localized: "Soutenir Platine…"), #selector(openSupport)) }
        add(menu, String(localized: "Quitter Platine"), #selector(quit), key: "q")
    }

    @objc private func openSupport() { Support.open() }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
    }

    @objc private func playPause() { MusicController.shared.playPause() }
    @objc private func nextTrack() { MusicController.shared.next() }
    @objc private func previousTrack() { MusicController.shared.previous() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Fenêtres (libérées à la fermeture pour ne rien garder en mémoire)

    @objc private func openSettingsMenu() { openSettings() }
    @objc private func openStage() { LyricsStageController.shared.toggle() }
    @objc private func openDiagnostic() { openSettings(section: .mac) }

    func openSettings(section: SettingsSection? = nil) {
        if let section, settingsWindow != nil {
            // Changer de section : on recrée le contenu pour arriver directement au bon endroit.
            settingsWindow?.contentViewController = NSHostingController(rootView: SettingsView(section: section))
        }
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: String(localized: "Réglages de Platine"), size: NSSize(width: 820, height: 600),
                                        resizable: true, content: SettingsView(section: section ?? .general))
        }
        show(settingsWindow)
    }

    @objc func openWelcome() {
        if welcomeWindow == nil {
            let view = WelcomeView(onFinish: { [weak self] in self?.welcomeWindow?.close() })
            welcomeWindow = makeWindow(title: String(localized: "Bienvenue"), size: NSSize(width: 640, height: 600), resizable: false, content: view)
            welcomeWindow?.titlebarAppearsTransparent = true
            welcomeWindow?.titleVisibility = .hidden
        }
        show(welcomeWindow)
    }

    @objc func openDiary() {
        if diaryWindow == nil {
            diaryWindow = makeWindow(title: String(localized: "Journal d'écoute"), size: NSSize(width: 520, height: 620),
                                     resizable: true, content: DiaryView())
        }
        show(diaryWindow)
    }

    private func makeWindow<V: View>(title: String, size: NSSize, resizable: Bool, content: V) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable) }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.contentViewController = NSHostingController(rootView: content)
        w.setContentSize(size)
        w.delegate = self
        w.center()
        return w
    }

    private func show(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let w = notification.object as? NSWindow else { return }
        if w === settingsWindow {
            // Arrêter un éventuel test de reconnaissance faciale en cours.
            FaceUnlockService.shared.stop()
            settingsWindow = nil
        }
        if w === diaryWindow { diaryWindow = nil }
        if w === welcomeWindow {
            welcomeWindow = nil
            // Fermer l'assistant vaut « plus tard » : il ne revient pas à chaque lancement.
            Prefs.shared.welcomeDone = true
        }
    }
}
