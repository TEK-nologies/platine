import AppKit
import SwiftUI
import Combine

/// Lecteur sur l'écran verrouillé + déclenchement de Face Unlock.
///
/// La fenêtre est créée et confiée à l'espace « au-dessus du verrouillage » (SkyLight) dès le
/// lancement, invisible. Au verrouillage, on ne fait que la rendre visible : une fenêtre créée
/// pendant que la session est verrouillée n'est pas toujours affichée par macOS.
final class LockScreenController: ObservableObject {
    static let shared = LockScreenController()

    @Published private(set) var isLocked = false
    /// Horloge interne de l'écran verrouillé (macOS y met les TimelineView en pause).
    @Published private(set) var now = Date()
    private var window: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var ticker: Timer?
    private var watchdog: Timer?
    private var activity: NSObjectProtocol?
    private var lockPoll: Timer?

    func start() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(locked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(unlocked), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensWoke),
                                                          name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.prepareWindow() }
            .store(in: &cancellables)
        Prefs.shared.objectWillChange
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] in self?.prepareWindow(); self?.updateVisibility() }
            .store(in: &cancellables)
        MusicController.shared.$track.map { $0 != nil }.removeDuplicates()
            .combineLatest(FaceUnlockService.shared.$phase)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.updateVisibility() }
            .store(in: &cancellables)
        prepareWindow()
        // Filet de sécurité : macOS n'envoie pas toujours l'avis « écran verrouillé » (verrouillage par
        // certaines touches ou par le système). On lit l'état de la session toutes les 2 s (coût négligeable).
        let poll = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, !self.isLocked, Self.sessionIsLocked else { return }
            Diagnostics.log("Verrouillage détecté par la vérification de secours (aucun avis de macOS)")
            self.locked()
        }
        poll.tolerance = 1
        RunLoop.main.add(poll, forMode: .common)
        lockPoll = poll
        if Self.sessionIsLocked { DispatchQueue.main.async { self.locked() } }
    }

    /// Verrouille la session comme ⌃⌘Q (fonction du framework privé `login`, chargée à la demande).
    static func lockNow() {
        typealias LockFn = @convention(c) () -> Int32
        if let h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
           let sym = dlsym(h, "SACLockScreenImmediate") {
            _ = unsafeBitCast(sym, to: LockFn.self)()
        }
    }

    /// État réel du verrouillage, lu auprès de la session (sert de filet si une notification se perd).
    static var sessionIsLocked: Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? ((dict["CGSSessionScreenIsLocked"] as? Int) == 1)
    }

    @objc private func locked() {
        guard !isLocked else { return }
        isLocked = true
        Diagnostics.log("Session verrouillée — SkyLight disponible=\(SkyLightBridge.shared.isAvailable)")
        // Empêcher macOS de mettre Platine en veille (App Nap) tant que l'écran est verrouillé.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                         reason: String(localized: "Lecteur sur l'écran verrouillé"))
        now = Date()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.now = Date() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
        let w = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            if !Self.sessionIsLocked { self?.unlocked() }
        }
        RunLoop.main.add(w, forMode: .common)
        watchdog = w
        updateVisibility()
        let face = FaceUnlockService.shared
        if Prefs.shared.faceUnlockEnabled && !face.isReady {
            Diagnostics.log("Face Unlock activé mais pas prêt — il manque : \(face.missingSteps.joined(separator: ", "))")
        }
        if Prefs.shared.faceUnlockEnabled && face.isReady {
            // Caméra externe ou écran qui ne s'éteint pas : on attend que vous partiez puis reveniez.
            FaceUnlockService.shared.startPresenceWatch()
        }
    }

    @objc private func unlocked() {
        guard isLocked else { return }
        isLocked = false
        Diagnostics.log("Session déverrouillée")
        ticker?.invalidate(); ticker = nil
        watchdog?.invalidate(); watchdog = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        updateVisibility()
        let face = FaceUnlockService.shared
        if face.purpose == .unlockMac || face.purpose == .presence { face.stop() }
        face.resetFailures()
    }

    @objc private func screensWoke() {
        Diagnostics.log("Écran rallumé (verrouillé=\(isLocked))")
        if isLocked { startFaceScanIfNeeded() }
    }

    private func startFaceScanIfNeeded() {
        let face = FaceUnlockService.shared
        guard Prefs.shared.faceUnlockEnabled, face.isReady, face.phase != .scanning else { return }
        // Laisser l'écran de verrouillage s'afficher avant de lancer la caméra.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard self.isLocked else { return }
            face.startScan(for: .unlockMac, timeout: 20)
        }
    }

    // MARK: - Fenêtre

    /// Cadre de la fenêtre sur l'écran verrouillé (utilisé aussi par les captures de contrôle).
    var lockFrame: NSRect { frame }

    private var frame: NSRect {
        let prefs = Prefs.shared
        let screen = NSScreen.main ?? NSScreen.screens[0]
        // macOS affiche son heure et son lecteur dans le tiers haut, votre photo et le mot de passe
        // dans le cinquième bas. La fenêtre reste dans la bande libre entre les deux, sans jamais
        // les recouvrir (elle intercepterait sinon les clics sur le champ du mot de passe).
        let f = screen.frame
        let height: CGFloat = min(320, f.height * 0.3)
        let width: CGFloat = 560
        let y: CGFloat = prefs.lockCardPosition == .middle
            ? f.minY + f.height * 0.43 - height / 2
            : f.minY + f.height * 0.25
        return NSRect(x: f.midX - width / 2, y: y, width: width, height: height)
    }

    /// Crée (une fois) la fenêtre et la place dans l'espace au-dessus de l'écran verrouillé.
    private func prepareWindow() {
        guard Prefs.shared.lockEnabled else { window?.orderOut(nil); window = nil; return }
        if let window {
            if window.frame != frame { window.setFrame(frame, display: false) }
            return
        }
        let w = OverlayPanel(contentRect: frame, level: .screenSaver, clickThrough: true)
        w.contentView = NSHostingView(rootView: LockScreenView())
        w.alphaValue = 0
        w.setFrame(frame, display: false)
        w.orderFrontRegardless()
        let moved = SkyLightBridge.shared.moveToLockScreen(w)
        Diagnostics.log("Fenêtre d'écran verrouillé préparée (SkyLight=\(moved))", key: "lock-window")
        window = w
    }

    private func updateVisibility() {
        guard let window else { return }
        let prefs = Prefs.shared
        let face = FaceUnlockService.shared
        let showFace = prefs.faceUnlockEnabled && face.purpose == .unlockMac && face.phase != .idle
        let wanted = isLocked && prefs.lockEnabled && (MusicController.shared.track != nil || showFace)
        window.ignoresMouseEvents = !wanted
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            window.animator().alphaValue = wanted ? 1 : 0
        }
        if isLocked { Diagnostics.log("Écran verrouillé : lecteur \(wanted ? "affiché" : "caché") frame=\(window.frame)") }
    }
}

struct LockScreenView: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var face = FaceUnlockService.shared
    @ObservedObject var lock = LockScreenController.shared
    /// Les captures d'écran (platine://snapshot) affichent la vue même quand le Mac n'est pas verrouillé.
    var preview = false

    private var accent: Color { Color(nsColor: music.accentColor) }

    var body: some View {
        // Fenêtre préparée en permanence : rien n'est dessiné (ni animé) tant que le Mac n'est pas verrouillé.
        if lock.isLocked || preview { content } else { Color.clear }
    }

    private var content: some View {
        VStack(spacing: 14) {
            if prefs.faceUnlockEnabled && prefs.faceUnlockMode == .island && face.purpose == .unlockMac && face.phase != .idle {
                FaceScanRing(phase: face.phase, progress: face.enrollProgress, size: 64)
                    .transition(.scale.combined(with: .opacity))
            }
            if music.track != nil {
                switch prefs.lockStyle {
                case .lyrics: lyricsOnly
                case .vinyl: vinyl
                case .card: card
                }
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: face.phase)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: music.track?.title)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: prefs.lockCardPosition == .middle ? .center : .bottom)
        .preferredColorScheme(.dark)
    }

    private var lyricsLines: some View {
        LyricsView(style: prefs.lyricsStyle == .stars ? .karaoke : prefs.lyricsStyle,
                   fontSize: 20, accent: accent, showStatus: false, driven: true, tick: lock.now)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
    }

    /// macOS montre déjà le titre et les commandes : Platine n'ajoute que les paroles.
    private var lyricsOnly: some View {
        lyricsLines.frame(maxWidth: 520).foregroundStyle(.white)
    }

    /// Un vinyle qui tourne avec la pochette en étiquette, et les paroles dessous.
    private var vinyl: some View {
        VStack(spacing: 14) {
            Group {
                if preview { VinylDisc(artwork: music.artwork, size: 132) }   // captures : rendu SwiftUI pur
                else { SpinningDisc(artwork: music.artwork, size: 132, playing: music.isPlaying, rpm: 33.3) }
            }
                .frame(width: 132, height: 132)
                .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
            if prefs.lyricsEnabled && prefs.lyricsOnLockScreen { lyricsLines.frame(maxWidth: 520) }
        }
        .foregroundStyle(.white)
    }

    private var card: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                ArtworkView(image: music.artwork, cornerRadius: 14)
                    .frame(width: prefs.lockLargeArtwork ? 110 : 64, height: prefs.lockLargeArtwork ? 110 : 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text(music.track?.title ?? "").font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text(music.track?.artist ?? "").font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    if music.track?.hasTimeline == true { ProgressBar(tint: accent, driven: true, tick: lock.now) }
                    HStack { Spacer(); PlaybackControls(size: 15); Spacer() }
                }
            }
            if prefs.lyricsEnabled && prefs.lyricsOnLockScreen {
                LyricsView(style: prefs.lyricsStyle == .stars ? .karaoke : prefs.lyricsStyle,
                           fontSize: 16, accent: accent, showStatus: false, driven: true, tick: lock.now)
                    .lineLimit(2)
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        // Le flou (matériau) n'existe pas au-dessus de l'écran verrouillé : verre translucide simple.
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black.opacity(0.28)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(.white.opacity(0.18)))
        .padding(.horizontal, 10)
    }
}
