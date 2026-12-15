import AppKit
import SwiftUI
import Combine

enum IslandTab: String, CaseIterable, Identifiable {
    case music, calendar, weather, timer, shelf, mirror, system
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .calendar: return "calendar"
        case .weather: return "cloud.sun.fill"
        case .timer: return "timer"
        case .shelf: return "tray.full"
        case .mirror: return "person.crop.square"
        case .system: return "slider.horizontal.3"
        }
    }

    var title: String {
        switch self {
        case .music: return String(localized: "Musique")
        case .calendar: return String(localized: "Agenda")
        case .weather: return String(localized: "Météo")
        case .timer: return String(localized: "Minuteur et chronomètre")
        case .shelf: return String(localized: "Étagère")
        case .mirror: return String(localized: "Miroir")
        case .system: return String(localized: "Réglages du Mac")
        }
    }

    /// Onglets activés dans les réglages.
    static var enabled: [IslandTab] {
        let p = Prefs.shared
        return allCases.filter { tab in
            switch tab {
            case .calendar: return p.calendarEnabled
            case .weather: return p.weatherEnabled
            case .mirror: return p.mirrorEnabled
            case .timer: return p.timerEnabled
            case .shelf: return p.shelfEnabled
            default: return true
            }
        }
    }
}

enum IslandHUD: Equatable {
    case airpods(AirPodsInfo)
}

/// Aperçu passager : l'île s'élargit un instant sans s'ouvrir complètement.
enum IslandPeek: Equatable {
    case nowPlaying
    case volume(Float)
    case charging(Int)
    case timerDone
}

final class IslandState: ObservableObject {
    enum Mode { case hidden, compact, peek, expanded }
    @Published var mode: Mode = .hidden
    @Published var tab: IslandTab = .music { didSet { if tab != oldValue { onResize?() } } }
    /// Appelé quand la hauteur de l'île ouverte va changer (avant que la vue ne l'anime).
    var onResize: (() -> Void)?
    @Published var hud: IslandHUD?
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var hasNotch = true
    /// Scan Face Unlock en cours : l'île s'ouvre sur l'anneau de reconnaissance.
    @Published var peek: IslandPeek?
    /// Souris au-dessus de l'île fermée : elle gonfle un peu, comme sous le doigt.
    @Published var hovering = false

    var compactSize: CGSize {
        let wing = Prefs.shared.islandWingWidth
        // Sans encoche, le milieu de l'île affiche le titre : il lui faut de la place.
        let base = hasNotch ? notchSize.width : 230
        return CGSize(width: base + wing * 2, height: notchSize.height)
    }

    /// Taille « rentrée » : l'île sort de l'encoche (ou d'un point au centre) et y retourne.
    var hiddenSize: CGSize {
        CGSize(width: hasNotch ? notchSize.width : notchSize.height, height: notchSize.height)
    }

    var header: CGFloat { max(notchSize.height - 6, 18) }

    /// Hauteur ajustée au contenu de l'onglet ouvert (pas de grand vide en bas).
    var expandedSize: CGSize {
        let prefs = Prefs.shared
        let width = max(prefs.islandWidth, compactSize.width + 40)
        return CGSize(width: width, height: header + 10 + contentHeight(for: tab) + 14)
    }

    private func contentHeight(for tab: IslandTab) -> CGFloat {
        let prefs = Prefs.shared
        switch tab {
        case .music:
            return 118 + (prefs.islandShowLyricLine && prefs.lyricsEnabled ? 30 : 0)
        case .calendar:
            let rows = CalendarService.shared.isAuthorized ? max(CalendarService.shared.items.count, 1) : 2
            return CGFloat(min(rows, 4)) * 36 + 6
        case .weather: return 84
        case .mirror: return 170
        case .system: return SystemControls.hasAdjustableBrightness ? 92 : 62
        case .timer: return 70
        case .shelf: return ShelfStore.shared.files.isEmpty ? 70 : 96
        }
    }

    var peekSize: CGSize {
        CGSize(width: max(compactSize.width + 150, 340), height: notchSize.height + 46)
    }

    var currentSize: CGSize {
        switch mode {
        case .expanded: return expandedSize
        case .peek: return peekSize
        case .compact:
            let c = compactSize
            return hovering ? CGSize(width: c.width + 10, height: c.height + 3) : c
        case .hidden: return hiddenSize
        }
    }

    /// Deuxième activité (minuteur pendant la musique) : petite bulle détachée à droite de l'île.
    var showsBubble: Bool {
        mode == .compact && hud == nil && TimerStore.shared.isActive && MusicController.shared.track != nil
    }
    var bubbleDiameter: CGFloat { notchSize.height }
    static let bubbleGap: CGFloat = 6
}

/// Gère la fenêtre de l'île : position sous l'encoche, survol, passage compact ↔ ouvert.
final class IslandController {
    static let shared = IslandController()

    let state = IslandState()
    private var panel: OverlayPanel?
    private var mouseMonitors: [Any] = []
    private var forcedOpen = false   // captures d'écran : île ouverte sans la souris
    private var hoverWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    private var lastTrackID: String?
    /// Fermée à la main (geste) : ne pas rouvrir au survol tant que la souris n'est pas sortie.
    private var suppressHoverUntilExit = false
    private var lastTabSwipe = Date.distantPast
    private var collapseWork: DispatchWorkItem?
    private var hudWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    func start() {
        let p = OverlayPanel(contentRect: .zero,
                             level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 2),
                             clickThrough: true)
        p.contentView = NSHostingView(rootView: IslandRootView(state: state))
        panel = p

        // Réagir aux mouvements de la souris plutôt que l'interroger en boucle : zéro réveil quand elle ne bouge pas.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.tick() }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.tick(); return e }) {
            mouseMonitors.append(local)
        }
        // Gestes au trackpad / à la molette sur l'île.
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in self?.scrolled(e) }) {
            mouseMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in self?.scrolled(e); return e }) {
            mouseMonitors.append(l)
        }
        // Filet de sécurité très léger (2 fois par seconde, rien si l'île est cachée).
        let fallback = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        fallback.tolerance = 0.2
        RunLoop.main.add(fallback, forMode: .common)

        Prefs.shared.objectWillChange
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] in self?.relayout() }
            .store(in: &cancellables)
        MusicController.shared.$track
            .receive(on: RunLoop.main)
            .sink { [weak self] track in
                guard let self else { return }
                self.updateMode()
                // Nouveau morceau : aperçu de 2,5 s (pas au lancement, pas si l'île est ouverte).
                if let id = track?.id, self.lastTrackID != nil, id != self.lastTrackID, Prefs.shared.islandPeekOnTrackChange {
                    self.showPeek(.nowPlaying, duration: 2.5)
                }
                self.lastTrackID = track?.id ?? self.lastTrackID
            }
            .store(in: &cancellables)
        TimerStore.shared.$endDate.map { _ in () }
            .merge(with: TimerStore.shared.$pausedRemaining.map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.updateMode() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.relayout() }
            .store(in: &cancellables)
        // Changer d'onglet (ou de nombre d'événements) change la hauteur de l'île ouverte.
        state.onResize = { [weak self] in
            guard let self, self.state.mode == .expanded else { return }
            self.coverPanel(self.state.expandedSize)
        }
        CalendarService.shared.$items.map { _ in () }
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                guard let self, self.state.mode == .expanded else { return }
                // Nouvelle hauteur : la fenêtre la contient d'abord, la forme s'anime ensuite.
                self.coverPanel(self.state.expandedSize)
                withAnimation(Self.morph) { self.objectWillChangeIsland() }
            }
            .store(in: &cancellables)
        AirPodsMonitor.shared.$lastConnected
            .compactMap { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] info in
                guard Prefs.shared.islandShowAirPods else { return }
                self?.showHUD(.airpods(info), duration: 4)
            }
            .store(in: &cancellables)

        relayout()
    }

    // MARK: - HUD temporaire

    func showHUD(_ hud: IslandHUD, duration: TimeInterval) {
        hudWork?.cancel()
        state.hud = hud
        updateMode()
        let work = DispatchWorkItem { [weak self] in
            self?.state.hud = nil
            self?.updateMode()
        }
        hudWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    // MARK: - Captures (platine://snapshot)

    var windowForSnapshot: NSWindow? { panel }

    /// platine://island-open/<onglet> et island-close : pour les scripts et la vidéo de démonstration.
    func scriptOpen(tab: IslandTab) {
        guard Prefs.shared.islandEnabled else { return }
        shortcutWork?.cancel()
        peekWork?.cancel()
        forcedOpen = true
        withAnimation(Self.open) { state.tab = tab }
        if state.mode != .expanded { setMode(.expanded) }
    }

    func scriptClose() {
        guard state.mode == .expanded else { return }
        forcedOpen = false
        if state.tab == .mirror { state.tab = .music }
        setMode(restingMode)
    }

    func forceExpanded(tab: IslandTab) {
        forcedOpen = true
        state.tab = tab
        setMode(.expanded)
    }

    func releaseForced() {
        forcedOpen = false
        state.tab = .music
        setMode(restingMode)
    }

    func showPeek(_ peek: IslandPeek, duration: TimeInterval) {
        guard Prefs.shared.islandEnabled, state.mode != .expanded else { return }
        peekWork?.cancel()
        withAnimation(Self.morph) { state.peek = peek }
        setMode(.peek)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.state.mode == .peek { self.setMode(self.restingMode) }
            self.state.peek = nil
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// Fichiers glissés au-dessus de l'île : elle s'ouvre sur l'étagère.
    func openForDrop() {
        guard state.mode != .expanded else { state.tab = .shelf; return }
        state.tab = .shelf
        setMode(.expanded)
    }

    private func scrolled(_ e: NSEvent) {
        guard Prefs.shared.islandEnabled, state.mode != .hidden else { return }
        guard hotRect.contains(NSEvent.mouseLocation) else { return }
        let dy = e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 8)
        let dx = e.scrollingDeltaX * (e.hasPreciseScrollingDeltas ? 1 : 8)
        if state.mode != .expanded, dy > 6 {
            setMode(.expanded)                                   // glisser vers le bas : ouvrir
        } else if state.mode == .expanded, dy < -10 {
            suppressHoverUntilExit = true                        // glisser vers le haut : fermer
            if state.tab == .mirror { state.tab = .music }
            setMode(restingMode)
        } else if state.mode == .expanded, abs(dx) > 12, abs(dx) > abs(dy),
                  Date().timeIntervalSince(lastTabSwipe) > 0.45 {
            lastTabSwipe = Date()                                 // glisser sur le côté : onglet suivant
            let tabs = IslandTab.enabled
            if let i = tabs.firstIndex(of: state.tab) {
                state.tab = tabs[(i + (dx < 0 ? 1 : tabs.count - 1)) % tabs.count]
            }
        }
    }

    private var shortcutWork: DispatchWorkItem?

    /// Raccourci clavier global : ouvre l'île sur la musique, ou la referme.
    /// Ouverte au clavier, elle reste 6 s (ou tant que la souris est dessus).
    func toggleFromShortcut() {
        guard Prefs.shared.islandEnabled else { return }
        shortcutWork?.cancel()
        if state.mode == .expanded {
            forcedOpen = false
            suppressHoverUntilExit = hotRect.contains(NSEvent.mouseLocation)
            if state.tab == .mirror { state.tab = .music }
            setMode(restingMode)
            return
        }
        peekWork?.cancel()
        state.tab = .music
        forcedOpen = true
        setMode(.expanded)
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.forcedOpen, self.state.mode == .expanded else { return }
            self.forcedOpen = false
            if !self.hotRect.contains(NSEvent.mouseLocation) { self.setMode(self.restingMode) }
        }
        shortcutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    func expandByClick() {
        guard state.mode == .compact || state.mode == .peek else { return }
        peekWork?.cancel()
        setMode(.expanded)
    }

    /// Bulle du minuteur touchée : l'île s'ouvre sur le minuteur.
    func openTimer() {
        state.tab = .timer
        setMode(.expanded)
    }

    // MARK: - Géométrie

    private var screen: NSScreen { NSScreen.named(Prefs.shared.islandScreen) }

    private func relayout() {
        let s = screen
        if let notch = s.notchSize {
            state.hasNotch = true
            state.notchSize = notch
        } else {
            state.hasNotch = false
            state.notchSize = CGSize(width: 0, height: max(s.menuBarHeight, 28))
        }
        updateMode()
        applyFrame()
    }

    private func frame(for size: CGSize) -> NSRect {
        let s = screen.frame
        return NSRect(x: s.midX - size.width / 2, y: s.maxY - size.height, width: size.width, height: size.height)
    }

    /// La fenêtre entoure l'île au plus près (moins de pixels à recomposer à chaque image du visualiseur).
    /// Pendant une animation, elle est d'abord agrandie pour contenir l'ancienne et la nouvelle forme,
    /// puis réajustée une fois le ressort terminé : l'animation n'est jamais coupée ni saccadée.
    private func panelSize(for size: CGSize) -> CGSize {
        CGSize(width: size.width + 2 * (state.bubbleDiameter + IslandState.bubbleGap) + 24, height: size.height + 8)
    }

    private var settleWork: DispatchWorkItem?

    private func coverPanel(_ sizes: CGSize...) {
        guard let panel else { return }
        let needed = sizes.map(panelSize(for:))
        let union = CGSize(width: needed.map(\.width).max() ?? 0, height: needed.map(\.height).max() ?? 0)
        if panel.frame.width < union.width || panel.frame.height < union.height {
            panel.setFrame(frame(for: CGSize(width: max(panel.frame.width, union.width),
                                             height: max(panel.frame.height, union.height))), display: true)
        }
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.fitPanel() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    private func fitPanel() {
        guard let panel, state.mode != .hidden else { return }
        let f = frame(for: panelSize(for: state.currentSize))
        if panel.frame != f { panel.setFrame(f, display: true) }
    }

    private func applyFrame() {
        guard let panel else { return }
        if state.mode == .hidden { return }
        fitPanel()
        if !panel.isVisible {
            panel.orderFrontRegardless()
            Diagnostics.log("Île \(state.mode) frame=\(panel.frame) écran=\(screen.localizedName) encoche=\(state.hasNotch ? "\(state.notchSize)" : "non")",
                            key: "island")
        }
    }

    /// Zone cliquable : la forme noire (et la bulle). Ailleurs, la fenêtre laisse passer les clics
    /// vers la barre des menus et les apps.
    private var hotRect: NSRect {
        var r = frame(for: state.currentSize).insetBy(dx: -6, dy: -4)
        if state.showsBubble { r.size.width += state.bubbleDiameter + IslandState.bubbleGap }
        return r
    }

    private func objectWillChangeIsland() { state.objectWillChange.send() }

    // Les ressorts du système : un léger rebond à l'ouverture, aucun à la fermeture.
    // Avec « Réduire les animations », un simple fondu court les remplace.
    static var open: Animation { Motion.reduced ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.26) }
    static var close: Animation { Motion.reduced ? .easeOut(duration: 0.2) : .smooth(duration: 0.38) }
    static var morph: Animation { Motion.reduced ? .easeOut(duration: 0.2) : .snappy(duration: 0.42) }

    // MARK: - Mode

    private var restingMode: IslandState.Mode {
        let prefs = Prefs.shared
        guard prefs.islandEnabled else { return .hidden }
        if state.hud != nil || MusicController.shared.track != nil || TimerStore.shared.isActive
            || !prefs.islandHideWhenIdle { return .compact }
        return .hidden
    }

    private func updateMode() {
        if !Prefs.shared.islandEnabled {
            setMode(.hidden)
        } else if state.mode != .expanded {
            setMode(restingMode)
        }
    }

    private func setMode(_ mode: IslandState.Mode) {
        guard mode != state.mode else { return }
        collapseWork?.cancel()
        if mode == .expanded && Prefs.shared.islandHaptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        if mode == .expanded { UISound.play(.open) } else if state.mode == .expanded { UISound.play(.close) }
        let growing = mode == .expanded || mode == .peek || (state.mode == .hidden && mode == .compact)
        let oldSize = state.currentSize
        let newSize: CGSize
        switch mode {
        case .expanded: newSize = state.expandedSize
        case .peek: newSize = state.peekSize
        case .compact: newSize = state.compactSize
        case .hidden: newSize = state.hiddenSize
        }
        if state.mode == .hidden {
            // Sortir de l'encoche : la fenêtre apparaît avec la forme rentrée, puis le ressort l'ouvre.
            applyFrameForShow()
            coverPanel(oldSize, newSize)
            DispatchQueue.main.async {
                withAnimation(Self.open) { self.state.hovering = false; self.state.mode = mode }
            }
            return
        }
        coverPanel(oldSize, newSize)
        withAnimation(growing ? Self.open : Self.close) {
            state.hovering = false
            state.mode = mode
        }
        if mode == .hidden {
            // Retirer la fenêtre seulement quand l'île est rentrée dans l'encoche.
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.state.mode == .hidden else { return }
                self.panel?.orderOut(nil)
                Diagnostics.log("Île cachée (activée=\(Prefs.shared.islandEnabled), morceau=\(MusicController.shared.track != nil))", key: "island")
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        }
    }

    private func applyFrameForShow() {
        guard let panel else { return }
        let f = frame(for: panelSize(for: state.hiddenSize))
        if panel.frame != f { panel.setFrame(f, display: true) }
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        Diagnostics.log("Île affichée frame=\(panel.frame) écran=\(screen.localizedName) encoche=\(state.hasNotch ? "\(state.notchSize)" : "non")",
                        key: "island")
    }

    /// Suivi de la souris (plus fiable que le survol SwiftUI dans un panneau non actif).
    /// Appelé à chaque mouvement de la souris.
    private func tick() {
        guard Prefs.shared.islandEnabled, state.mode != .hidden else { return }
        let mouse = NSEvent.mouseLocation
        let inside = hotRect.contains(mouse)
        // Hors de la forme noire, les clics traversent la fenêtre (barre des menus utilisable).
        if let panel, panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        guard !forcedOpen else { return }
        if !inside { suppressHoverUntilExit = false }

        let hover = inside && state.mode == .compact && !suppressHoverUntilExit
        if hover != state.hovering {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { state.hovering = hover }
        }

        if state.mode == .expanded {
            if !inside {
                // Le miroir ne doit jamais rester allumé une fois l'île refermée.
                if state.tab == .mirror { state.tab = .music }
                setMode(restingMode)
            }
        } else if inside && Prefs.shared.islandExpandOnHover && !suppressHoverUntilExit {
            // Petite intention de survol : la souris qui ne fait que passer n'ouvre pas l'île.
            guard hoverWork == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.hoverWork = nil
                if self.hotRect.contains(NSEvent.mouseLocation) && (self.state.mode == .compact || self.state.mode == .peek) {
                    self.peekWork?.cancel()
                    self.state.peek = nil
                    self.setMode(.expanded)
                }
            }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }
    }
}
