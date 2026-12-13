import AppKit
import SwiftUI
import Combine
import CoreImage

/// Le bureau : trois fenêtres indépendantes.
/// - `player` : la platine (ou la pochette), interactive, juste au-dessus des icônes du bureau
///   et sous les fenêtres des apps ; sa taille ne dépend que des réglages (rien ne la fait bouger) ;
/// - `lyrics` : les paroles, fenêtre séparée collée à la platine, qui laisse passer les clics
///   et s'efface quand la souris approche ;
/// - `background` : le fond animé / l'aura, plein écran, derrière tout.
final class DesktopController {
    static let shared = DesktopController()
    private var player: OverlayPanel?
    private var lyrics: OverlayPanel?
    private var background: OverlayPanel?
    private var cancellables = Set<AnyCancellable>()

    var windowForSnapshot: NSWindow? { player }
    var lyricsWindowForSnapshot: NSWindow? { lyrics }

    func start() {
        Prefs.shared.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] in self?.update() }
            .store(in: &cancellables)
        MusicController.shared.$track.map { $0 != nil }.removeDuplicates()
            .combineLatest(MusicController.shared.$isPlaying.removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.update() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        update()
    }

    static func playerSize(_ style: DesktopStyle, scale: CGFloat) -> CGSize {
        let base: CGSize
        switch style {
        case .turntable: base = CGSize(width: 460, height: 360)
        case .cassette, .reel, .cd, .portableCD, .minidisc, .wheel, .stick, .radio, .jukebox:
            base = style.deviceClass?.design ?? CGSize(width: 460, height: 360)
        case .sleeve: base = CGSize(width: 580, height: 340)
        case .aura, .scene: base = CGSize(width: 320, height: 360)
        case .off: base = .zero
        }
        return CGSize(width: base.width * scale, height: base.height * scale)
    }

    private func update() {
        let prefs = Prefs.shared
        let music = MusicController.shared
        let visible = prefs.desktopStyle != .off && music.track != nil && (music.isPlaying || !prefs.desktopHideWhenPaused)
        guard visible else {
            // Libérer les fenêtres (et leur mémoire) quand elles ne servent pas.
            [player, lyrics, background].forEach { $0?.orderOut(nil) }
            player = nil; lyrics = nil; background = nil
            stopLyricsFade()
            return
        }
        let screen = NSScreen.named(prefs.desktopScreen).visibleFrame
        let size = Self.playerSize(prefs.desktopStyle, scale: CGFloat(prefs.desktopScale))
        let margin: CGFloat = 50
        let x: CGFloat, y: CGFloat
        switch prefs.desktopPosition {
        case .center: x = screen.midX - size.width / 2; y = screen.midY - size.height / 2
        case .bottomLeft: x = screen.minX + margin; y = screen.minY + margin
        case .bottomRight: x = screen.maxX - size.width - margin; y = screen.minY + margin
        case .topLeft: x = screen.minX + margin; y = screen.maxY - size.height - margin
        case .topRight: x = screen.maxX - size.width - margin; y = screen.maxY - size.height - margin
        }
        let playerFrame = NSRect(x: x, y: y, width: size.width, height: size.height)

        // Platine : au-dessus des icônes du bureau (pour être cliquable), sous les fenêtres des apps.
        if player == nil {
            let p = OverlayPanel(contentRect: .zero,
                                 level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1),
                                 clickThrough: false)
            p.acceptsMouseMovedEvents = true
            p.contentView = NSHostingView(rootView: DesktopPlayerView())
            player = p
        }
        if player?.frame != playerFrame { player?.setFrame(playerFrame, display: true) }
        player?.orderFrontRegardless()

        // Paroles : collées à la platine (au-dessus si elle est en bas, en dessous si elle est en haut),
        // pas plus larges qu'elle, sans fond ni ombre ; elles s'effacent quand la souris approche.
        if prefs.lyricsEnabled && prefs.lyricsOnDesktop {
            let font = Self.lyricsFont
            let lines: CGFloat = prefs.lyricsStyle == .highlight ? 4.6 : (prefs.lyricsStyle == .stars ? 6.2 : 2.7)
            let w = min(max(size.width, 380), 560), h = font * lines
            var lx = playerFrame.midX - w / 2
            lx = min(max(lx, screen.minX + 10), screen.maxX - w - 10)
            let below = prefs.desktopPosition == .topLeft || prefs.desktopPosition == .topRight
            var ly = below ? playerFrame.minY - h : playerFrame.maxY
            ly = min(max(ly, screen.minY), screen.maxY - h)   // grand appareil : les paroles restent à l'écran
            let frame = NSRect(x: lx, y: ly, width: w, height: h)
            if lyrics == nil {
                let l = OverlayPanel(contentRect: .zero,
                                     level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1),
                                     clickThrough: true)
                l.contentView = NSHostingView(rootView: DesktopLyricsView(anchorBottom: !below))
                lyrics = l
                startLyricsFade()
            }
            if lyrics?.frame != frame { lyrics?.setFrame(frame, display: true) }
            lyrics?.orderFrontRegardless()
        } else {
            lyrics?.orderOut(nil)
            lyrics = nil
            stopLyricsFade()
        }

        // Fond animé / aura : plein écran, derrière les icônes.
        if prefs.desktopStyle == .aura || prefs.desktopStyle == .scene {
            if background == nil {
                let b = OverlayPanel(contentRect: .zero,
                                     level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1),
                                     clickThrough: true)
                b.contentView = NSHostingView(rootView: DesktopBackgroundView())
                background = b
            }
            let full = NSScreen.named(prefs.desktopScreen).frame
            if background?.frame != full { background?.setFrame(full, display: true) }
            background?.orderFrontRegardless()
        } else {
            background?.orderOut(nil)
            background = nil
        }
    }

    /// Taille des paroles sur le bureau : plus discrète que dans l'île ou sur l'écran verrouillé.
    static var lyricsFont: CGFloat { min(CGFloat(Prefs.shared.lyricsFontSize) * 0.75, 28) }

    // MARK: - Paroles qui s'effacent à l'approche de la souris

    private var fadeMonitors: [Any] = []
    private var lyricsFaded = false

    private func startLyricsFade() {
        guard fadeMonitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.mouseNearLyrics() }) {
            fadeMonitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in self?.mouseNearLyrics(); return e }) {
            fadeMonitors.append(l)
        }
    }

    private func stopLyricsFade() {
        fadeMonitors.forEach(NSEvent.removeMonitor)
        fadeMonitors = []
        lyricsFaded = false
    }

    /// La souris s'approche (ou glisse un fichier) : les paroles deviennent presque transparentes
    /// pour laisser voir et utiliser ce qu'il y a dessous.
    private func mouseNearLyrics() {
        guard let lyrics else { return }
        let near = lyrics.frame.insetBy(dx: -40, dy: -40).contains(NSEvent.mouseLocation)
        guard near != lyricsFaded else { return }
        lyricsFaded = near
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = near ? 0.18 : 0.45
            lyrics.animator().alphaValue = near ? 0.08 : 1
        }
    }
}

/// Contenu de la fenêtre interactive : platine, pochette ou couverture.
struct DesktopPlayerView: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Group {
            switch prefs.desktopStyle {
            case .turntable:
                TurntableRepresentable()
            case .cassette, .reel, .cd, .portableCD, .minidisc, .wheel, .stick, .radio, .jukebox:
                DeckRepresentable(style: prefs.desktopStyle).id(prefs.desktopStyle)
            case .sleeve:
                sleeve
            case .aura, .scene:
                cover
            case .off:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
    }

    private var sleeve: some View {
        SleeveView()
            .offset(x: -60)   // pochette à gauche, le disque sort vers la droite sans être coupé
            .scaleEffect(prefs.desktopScale)
    }

    private var cover: some View {
        VStack(spacing: 14) {
            ArtworkView(image: music.artwork, cornerRadius: 18)
                .frame(width: 260, height: 260)
                .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                .onTapGesture { music.playPause() }
            Text(music.track?.title ?? "").font(.system(size: 20, weight: .bold)).foregroundStyle(.white).lineLimit(1)
            Text(music.track?.artist ?? "").font(.system(size: 15)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        .scaleEffect(prefs.desktopScale)
    }
}

/// Pochette et disque : le disque sort quand la musique joue et rentre à la pause.
/// - L'état « sorti » attend un court instant avant de changer : les lecteurs signalent parfois
///   une pause d'une fraction de seconde entre deux morceaux, et le disque ne fait plus d'allers-retours.
/// - Au changement de morceau, le disque rentre avec l'ancienne étiquette, change, puis ressort.
struct SleeveView: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared
    @State private var out = false
    @State private var discArt: NSImage?
    @State private var settle: DispatchWorkItem?
    @State private var swapping = false

    var body: some View {
        ZStack {
            SpinningDisc(artwork: discArt, size: 260, playing: music.isPlaying && out && !swapping, rpm: prefs.desktopSpinRPM)
                .frame(width: 280, height: 280)
                .shadow(color: .black.opacity(out ? 0.35 : 0), radius: 8, x: 4)
                .offset(x: out && !swapping ? 128 : 12)
                .animation(.spring(response: 0.7, dampingFraction: 0.86), value: out)
                .animation(.easeInOut(duration: 0.42), value: swapping)
            ArtworkView(image: music.artwork, cornerRadius: 4)
                .frame(width: 280, height: 280)
                .overlay(
                    // Ouverture de la pochette et léger reflet du carton.
                    LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .clipShape(RoundedRectangle(cornerRadius: 4)))
                .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
                .contentShape(Rectangle())
                .onTapGesture { UISound.play(.click); music.playPause() }
        }
        .onAppear {
            discArt = music.artwork
            out = music.isPlaying
        }
        .onChange(of: music.isPlaying) { _, playing in
            settle?.cancel()
            let work = DispatchWorkItem { out = music.isPlaying }
            settle = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (playing ? 0.15 : 0.6), execute: work)
        }
        .onChange(of: music.artwork) { _, art in
            guard out else { discArt = art; return }
            swapping = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                discArt = music.artwork
                swapping = false
            }
        }
        #if PLATINE_DEMO
        // Outil de tournage : le disque rentre dans la pochette et ressort, sans changer de morceau.
        .onReceive(NotificationCenter.default.publisher(for: .platineDemoSleeve)) { _ in
            guard out else { return }
            swapping = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { swapping = false }
        }
        #endif
    }
}

#if PLATINE_DEMO
extension Notification.Name { static let platineDemoSleeve = Notification.Name("platine.demo.sleeve") }
#endif

/// Paroles du bureau, dans leur propre fenêtre : elles ne déplacent jamais la platine.
struct DesktopLyricsView: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var lyrics = LyricsStore.shared
    var anchorBottom: Bool

    var body: some View {
        VStack {
            if !anchorBottom { Spacer(minLength: 0) }
            if lyrics.status == .synced {
                LyricsView(style: prefs.lyricsStyle, fontSize: DesktopController.lyricsFont,
                           accent: Color(nsColor: music.accentColor))
                    .padding(.horizontal, 12)
            }
            if anchorBottom { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
    }
}

struct DesktopBackgroundView: View {
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        SceneBackground(artwork: music.artwork, colors: music.palette,
                        showArtwork: prefs.desktopStyle == .aura, playing: music.isPlaying)
            .ignoresSafeArea()
    }
}

// MARK: - Disque qui tourne (Core Animation)

struct SpinningDisc: NSViewRepresentable {
    var artwork: NSImage?
    var size: CGFloat
    var playing: Bool
    var rpm: Double

    func makeNSView(context: Context) -> SpinView { SpinView() }
    func updateNSView(_ view: SpinView, context: Context) {
        view.update(artwork: artwork, size: size, playing: playing, rpm: rpm)
    }
}

final class SpinView: NSView {
    private let disc = CALayer()          // sillons + étiquette : tourne
    private let sheen = CAGradientLayer() // reflets de la lampe : ne tournent PAS (c'est ce qui fait « vrai »)
    private let sheenMask = CAShapeLayer()
    private var renderedArtwork: NSImage?
    private var renderedSize: CGFloat = 0
    private var rendered = false
    private var rpm: Double = 0
    private var playing = false
    private var rampTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(disc)
        sheen.type = .conic
        sheen.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheen.endPoint = CGPoint(x: 0.5, y: 0)
        // Deux éventails de lumière opposés, comme sur un vinyle photographié sous une lampe.
        let c = { (a: CGFloat) in NSColor.white.withAlphaComponent(a).cgColor }
        sheen.colors = [c(0), c(0.06), c(0.27), c(0.06), c(0), c(0), c(0.05), c(0.2), c(0.05), c(0), c(0)]
        sheen.locations = [0, 0.05, 0.1, 0.15, 0.23, 0.5, 0.55, 0.6, 0.65, 0.73, 1]
        sheen.setAffineTransform(CGAffineTransform(rotationAngle: 0.55))
        sheen.mask = sheenMask
        layer?.addSublayer(sheen)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    deinit { rampTimer?.invalidate() }

    func update(artwork: NSImage?, size: CGFloat, playing: Bool, rpm: Double) {
        if !rendered || artwork !== renderedArtwork || size != renderedSize {
            // Le disque (sillons + pochette) n'est dessiné qu'une fois par morceau.
            rendered = true
            renderedArtwork = artwork
            renderedSize = size
            let renderer = ImageRenderer(content: VinylDisc(artwork: artwork, size: size))
            renderer.scale = window?.backingScaleFactor ?? 2
            disc.contents = renderer.cgImage
            needsLayout = true
        }
        if rpm != self.rpm {
            self.rpm = rpm
            installAnimation()
        }
        if playing != self.playing {
            self.playing = playing
            // Inertie du plateau : ~0,9 s pour démarrer, ~1,4 s pour s'arrêter.
            ramp(to: playing ? 1 : 0, duration: playing ? 0.9 : 1.4)
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        disc.bounds = CGRect(x: 0, y: 0, width: renderedSize, height: renderedSize)
        disc.position = center
        sheen.bounds = disc.bounds
        sheen.position = center
        // Anneau : les reflets couvrent les sillons, pas l'étiquette centrale.
        let ring = CGMutablePath()
        ring.addEllipse(in: disc.bounds.insetBy(dx: 2, dy: 2))
        ring.addEllipse(in: disc.bounds.insetBy(dx: renderedSize * 0.32, dy: renderedSize * 0.32))
        sheenMask.path = ring
        sheenMask.fillRule = .evenOdd
        sheenMask.frame = disc.bounds
        CATransaction.commit()
    }

    private func installAnimation() {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi
        spin.duration = 60 / max(rpm, 1)
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        disc.removeAnimation(forKey: "spin")
        disc.add(spin, forKey: "spin")
        if !playing { setSpeed(0) }
    }

    /// Change la vitesse sans saut : le disque repart exactement de l'angle où il est.
    private func setSpeed(_ speed: Float) {
        let now = disc.convertTime(CACurrentMediaTime(), from: nil)
        disc.timeOffset = now
        disc.beginTime = CACurrentMediaTime()
        disc.speed = speed
    }

    private func ramp(to target: Float, duration: TimeInterval) {
        rampTimer?.invalidate()
        let start = disc.speed
        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let p = min(1, (CACurrentMediaTime() - began) / duration)
            let eased = Float(p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2)   // ease-in-out
            self.setSpeed(start + (target - start) * eased)
            if p >= 1 { t.invalidate(); self.rampTimer = nil }
        }
        RunLoop.main.add(timer, forMode: .common)
        rampTimer = timer
    }

}

/// Vinyle vu de dessus : bord lisse, centaines de sillons fins, plages séparées par des bandes
/// plus brillantes, zone de fin lisse, étiquette (la pochette) et trou central.
struct VinylDisc: View {
    var artwork: NSImage?
    var size: CGFloat

    /// Débuts des plages (fraction du rayon) : bandes sans sillons, plus lisses.
    private static let trackGaps: [CGFloat] = [0.84, 0.73, 0.63, 0.53]

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let r = sz.width / 2
                let c = CGPoint(x: r, y: r)
                func ring(_ radius: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
                }
                ctx.fill(ring(r), with: .color(Color(white: 0.025)))
                // Sillons : la densité varie par bandes (passages forts ou calmes), comme à la gravure.
                var random = SeededRandom(seed: 42)
                var radius = r * 0.955
                let step = max(0.85, r * 0.0055)
                var band = 0.04, left = 0
                while radius > r * 0.37 {
                    let f = radius / r
                    if left == 0 { band = 0.018 + 0.06 * random.next(); left = 3 + Int(random.next() * 14) }
                    left -= 1
                    if !Self.trackGaps.contains(where: { abs(f - $0) < 0.012 }) {
                        let a = band + 0.022 * random.next()
                        ctx.stroke(ring(radius), with: .color(.white.opacity(a)), lineWidth: 0.55)
                    }
                    radius -= step
                }
                for g in Self.trackGaps {
                    ctx.stroke(ring(r * g), with: .color(Color(white: 0.02)), lineWidth: r * 0.018)
                    ctx.stroke(ring(r * g + r * 0.01), with: .color(.white.opacity(0.11)), lineWidth: 0.6)
                }
                // Poussières et fines rayures : on voit le disque tourner.
                for _ in 0..<70 {
                    let a = random.next() * 2 * .pi, d = r * (0.38 + 0.57 * random.next())
                    let p = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: 0.9, height: 0.9)),
                             with: .color(.white.opacity(0.1 + 0.3 * random.next())))
                }
                // Plage de sortie lisse avec sa spirale, puis bord relevé et brillant.
                ctx.fill(ring(r * 0.36), with: .color(Color(white: 0.05)))
                for f in [0.352, 0.338, 0.325] {
                    ctx.stroke(ring(r * f), with: .color(.white.opacity(0.07)), lineWidth: 0.5)
                }
                ctx.stroke(ring(r * 0.968), with: .color(Color(white: 0.1)), lineWidth: r * 0.022)
                ctx.stroke(ring(r * 0.957), with: .color(.white.opacity(0.14)), lineWidth: 0.6)
                ctx.stroke(ring(r - 0.8), with: .color(.white.opacity(0.28)), lineWidth: 1.2)
            }
            ArtworkView(image: artwork, cornerRadius: size)
                .frame(width: size * 0.33, height: size * 0.33)
            // Étiquette collée : un léger creux au centre et un bord qui accroche la lumière.
            Circle().fill(RadialGradient(colors: [.black.opacity(0.28), .clear], center: .center,
                                         startRadius: 0, endRadius: size * 0.07))
                .frame(width: size * 0.33, height: size * 0.33)
            Circle().stroke(Color.white.opacity(0.22), lineWidth: 1)
                .frame(width: size * 0.33, height: size * 0.33)
            Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.8)
                .frame(width: size * 0.29, height: size * 0.29)
            Circle().fill(Color.black)
                .overlay(Circle().stroke(Color(white: 0.6), lineWidth: 0.8))
                .frame(width: size * 0.028, height: size * 0.028)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Fond animé / aura (Core Animation)

struct SceneBackground: NSViewRepresentable {
    var artwork: NSImage?
    var colors: [NSColor]
    var showArtwork: Bool
    var playing: Bool

    func makeNSView(context: Context) -> SceneView { SceneView() }
    func updateNSView(_ view: SceneView, context: Context) {
        view.update(artwork: showArtwork ? artwork : nil, colors: colors, playing: playing)
    }
}

final class SceneView: NSView {
    private let artLayer = CALayer()
    private let blobContainer = CALayer()
    private var blobs: [CALayer] = []
    private var currentArtwork: NSImage?
    private var artworkApplied = false
    private var currentColors: [NSColor] = []
    private var pulseTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.04, alpha: 1).cgColor
        artLayer.contentsGravity = .resizeAspectFill
        artLayer.opacity = 0.55
        layer?.addSublayer(artLayer)
        layer?.addSublayer(blobContainer)
        for _ in 0..<3 {
            let b = CALayer()
            blobContainer.addSublayer(b)
            blobs.append(b)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    deinit { pulseTimer?.invalidate() }

    func update(artwork: NSImage?, colors: [NSColor], playing: Bool) {
        if !artworkApplied || artwork !== currentArtwork {
            artworkApplied = true
            currentArtwork = artwork
            artLayer.contents = artwork.flatMap(Self.blurred)
        }
        if colors != currentColors {
            currentColors = colors
            for (i, b) in blobs.enumerated() {
                b.contents = Self.softBlob(colors.isEmpty ? .systemBlue : colors[i % colors.count])
            }
        }
        if playing, pulseTimer == nil {
            let t = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in self?.pulse() }
            RunLoop.main.add(t, forMode: .common)
            pulseTimer = t
        } else if !playing {
            pulseTimer?.invalidate()
            pulseTimer = nil
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        artLayer.frame = bounds.insetBy(dx: -80, dy: -80)
        blobContainer.frame = bounds
        let r = min(bounds.width, bounds.height) * 0.55
        for (i, b) in blobs.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
            b.position = CGPoint(x: bounds.midX, y: bounds.midY)
            // Chaque tache dérive lentement sur une ellipse (animation infinie, côté serveur graphique).
            let path = CGMutablePath()
            path.addEllipse(in: bounds.insetBy(dx: bounds.width * (0.18 + 0.05 * CGFloat(i)),
                                               dy: bounds.height * (0.2 + 0.04 * CGFloat(i))))
            let drift = CAKeyframeAnimation(keyPath: "position")
            drift.path = path
            drift.duration = 45 + Double(i) * 17
            drift.repeatCount = .infinity
            drift.timeOffset = Double(i) * 13
            drift.calculationMode = .paced
            if Motion.reduced { b.removeAnimation(forKey: "drift") } else { b.add(drift, forKey: "drift") }
        }
        CATransaction.commit()
    }

    private func pulse() {
        guard !Motion.reduced, window?.occlusionState.contains(.visible) == true else { return }
        let s = AudioLevelMonitor.shared.sample()
        let scale = 1 + 0.10 * CGFloat(s.level) + 0.07 * CGFloat(s.beat)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blobContainer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        blobContainer.opacity = Float(0.65 + 0.35 * Double(s.level))
        CATransaction.commit()
    }

    /// Pochette réduite puis floutée une seule fois (au lieu de flouter l'écran entier à chaque image).
    private static func blurred(_ image: NSImage) -> CGImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let input = CIImage(cgImage: cg)
        let scale = 256 / max(input.extent.width, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let output = small.clampedToExtent().applyingGaussianBlur(sigma: 18).cropped(to: small.extent)
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output, from: small.extent)
    }

    /// Tache de couleur douce (dégradé radial), dessinée une fois par couleur.
    private static func softBlob(_ color: NSColor) -> CGImage? {
        let size = 256
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let c = color.usingColorSpace(.sRGB) ?? color
        let colors = [c.withAlphaComponent(0.75).cgColor, c.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return nil }
        let center = CGPoint(x: size / 2, y: size / 2)
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                               endRadius: CGFloat(size) / 2, options: [])
        return ctx.makeImage()
    }
}

#if PLATINE_DEMO
extension DesktopController {
    /// Outil de tournage : même effet que la souris qui s'approche des paroles.
    func demoFadeLyrics(_ near: Bool) {
        guard let lyrics, near != lyricsFaded else { return }
        lyricsFaded = near
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = near ? 0.18 : 0.45
            lyrics.animator().alphaValue = near ? 0.08 : 1
        }
    }
}
#endif
