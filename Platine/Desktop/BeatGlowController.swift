import AppKit
import Combine

/// Une ligne de lumière autour de l'écran, qui pulse au rythme de la musique.
///
/// Performance : quatre dégradés Core Animation (un par bord) dessinés une fois ;
/// seule leur opacité change 30 fois par seconde. Aucun flou recalculé.
final class BeatGlowController {
    static let shared = BeatGlowController()
    private var panel: OverlayPanel?
    private var glowView: GlowView?
    private var cancellables = Set<AnyCancellable>()

    func start() {
        Prefs.shared.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] in self?.update() }
            .store(in: &cancellables)
        MusicController.shared.$isPlaying.removeDuplicates()
            .combineLatest(MusicController.shared.$palette)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in self?.update() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        update()
    }

    private func update() {
        let prefs = Prefs.shared
        guard prefs.glowEnabled, MusicController.shared.isPlaying else {
            glowView?.stop()
            panel?.orderOut(nil)
            panel = nil
            glowView = nil
            return
        }
        if panel == nil {
            let p = OverlayPanel(contentRect: .zero,
                                 level: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow))),
                                 clickThrough: true)
            let v = GlowView()
            p.contentView = v
            panel = p
            glowView = v
        }
        let colors: [NSColor]
        if prefs.glowUseArtworkColor {
            colors = MusicController.shared.palette
        } else {
            let c = NSColor(hex: prefs.glowColorHex) ?? .systemPink
            colors = [c, c, c]
        }
        glowView?.configure(colors: colors, thickness: prefs.glowThickness, intensity: prefs.glowIntensity)
        let frame = NSScreen.named(prefs.glowScreen).frame
        if panel?.frame != frame { panel?.setFrame(frame, display: true) }
        panel?.orderFrontRegardless()
        glowView?.startIfNeeded()
    }
}

final class GlowView: NSView {
    private let container = CALayer()
    private let edges = (0..<4).map { _ in CAGradientLayer() }   // haut, droite, bas, gauche
    private var thickness: CGFloat = 10
    private var intensity: Float = 0.8
    private var timer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(container)
        edges.forEach(container.addSublayer)
        container.opacity = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    deinit { timer?.invalidate() }

    func configure(colors: [NSColor], thickness: Double, intensity: Double) {
        self.thickness = CGFloat(thickness)
        self.intensity = Float(intensity)
        let palette = colors.isEmpty ? [NSColor.systemPink] : colors
        // Du bord (couleur pleine) vers l'intérieur (transparent).
        let directions: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0)),   // haut (repère non retourné : y=1 en haut)
            (CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5)),   // droite
            (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)),   // bas
            (CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)),   // gauche
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, edge) in edges.enumerated() {
            let c = palette[i % palette.count]
            edge.colors = [c.withAlphaComponent(0.95).cgColor, c.withAlphaComponent(0.35).cgColor, c.withAlphaComponent(0).cgColor]
            edge.locations = [0, 0.25, 1]
            edge.startPoint = directions[i].0
            edge.endPoint = directions[i].1
        }
        CATransaction.commit()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let depth = max(thickness * 3, 6)
        let b = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.frame = b
        edges[0].frame = CGRect(x: 0, y: b.height - depth, width: b.width, height: depth)
        edges[1].frame = CGRect(x: b.width - depth, y: 0, width: depth, height: b.height)
        edges[2].frame = CGRect(x: 0, y: 0, width: b.width, height: depth)
        edges[3].frame = CGRect(x: 0, y: 0, width: depth, height: b.height)
        CATransaction.commit()
    }

    func startIfNeeded() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        let s = AudioLevelMonitor.shared.sample()
        let strength = intensity * (0.15 + 0.55 * s.level + 0.5 * s.beat)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        container.opacity = min(1, strength)
        CATransaction.commit()
    }
}
