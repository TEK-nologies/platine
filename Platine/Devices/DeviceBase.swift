import AppKit
import SwiftUI

// Appareils de musique imaginaires, dessinés par le code (aucune image livrée avec l'app).
// Le décor est une image calculée une fois ; seules les pièces mobiles sont des calques.

/// Base commune : géométrie sur une grille de 460 × 360, boutons, horloge de rafraîchissement.
class DeckView: NSView {
    /// Grille de dessin de l'appareil ; chaque appareil peut en choisir une autre.
    class var design: CGSize { CGSize(width: 460, height: 360) }
    var design: CGSize { type(of: self).design }

    struct State: Equatable {
        var title = "", artist = ""
        var artwork: NSImage?
        var playing = false
        var progress: Double = 0
        var position: Double = 0
        /// Durée du morceau en secondes (0 = inconnue).
        var duration: Double = 0
        var finish: DeviceFinish = .walnut
    }

    /// `seek` : aller à une fraction (0…1) du morceau.
    enum Action: Equatable { case previous, playPause, next, seek(Double) }

    var onAction: ((Action) -> Void)?
    private(set) var state = State()
    let body = CALayer()
    private var drawnSize: CGSize = .zero
    private var timer: Timer?
    /// Boutons en coordonnées de la grille.
    var buttons: [(Action, CGRect)] { [] }
    private let pressLayer = CALayer()

    var k: CGFloat { bounds.width / design.width }
    var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    required override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        body.shadowOpacity = 0.55
        body.shadowRadius = 20
        body.shadowOffset = CGSize(width: 0, height: -12)
        layer?.addSublayer(body)
        buildLayers()
        pressLayer.backgroundColor = Materials.gray(0, 0.28)
        pressLayer.cornerRadius = 4
        pressLayer.isHidden = true
        layer?.addSublayer(pressLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    deinit { timer?.invalidate() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(_ new: State) {
        let old = state
        state = new
        let redraw = old.artwork !== new.artwork || old.title != new.title || old.artist != new.artist
            || old.finish != new.finish || drawnSize != bounds.size
        if redraw { rebuild() }
        if old.playing != new.playing || redraw { setRunning(new.playing) }
        refresh()
        if new.playing, timer == nil {
            let t = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
                // Bureau recouvert par des fenêtres : rien à redessiner, on épargne la batterie.
                guard let self, self.window?.occlusionState.contains(.visible) != false else { return }
                self.tick()
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !new.playing {
            timer?.invalidate()
            timer = nil
            tick()
        }
    }

    override func layout() {
        super.layout()
        if drawnSize != bounds.size { rebuild(); setRunning(state.playing); refresh() }
    }

    private func rebuild() {
        guard bounds.width > 10 else { return }
        drawnSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.frame = bounds
        body.contents = Materials.image(bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            drawBody(ctx)
        }
        layoutParts()
        CATransaction.commit()
    }

    func scaled(_ r: CGRect) -> CGRect { CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k) }
    func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }

    // À fournir par chaque appareil.
    func buildLayers() {}
    func drawBody(_ ctx: CGContext) {}
    func layoutParts() {}
    func refresh() {}
    func tick() {}
    func setRunning(_ running: Bool) {}

    /// Rotation sans fin, gelée à la pause exactement où elle en est.
    func spin(_ layer: CALayer, period: Double, running: Bool) {
        if layer.animation(forKey: "spin") == nil {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0
            a.toValue = -2 * Double.pi
            a.duration = period
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            layer.add(a, forKey: "spin")
            layer.speed = 0
            layer.timeOffset = 0
        }
        if running && layer.speed == 0 && !Motion.reduced {
            let paused = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !running && layer.speed != 0 {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        }
    }

    /// Point de la souris, en coordonnées de la grille.
    func gridPoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x / max(k, 0.01), y: p.y / max(k, 0.01))
    }

    override func mouseDown(with event: NSEvent) {
        let p = gridPoint(event)
        guard let hit = buttons.first(where: { $0.1.contains(p) }) else { dragging = beginDrag(at: p); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pressLayer.frame = scaled(hit.1)
        pressLayer.isHidden = false
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { self.pressLayer.isHidden = true }
        UISound.play(.click)
        onAction?(hit.0)
    }

    private var dragging = false
    override func mouseDragged(with event: NSEvent) { if dragging { drag(to: gridPoint(event)) } }
    override func mouseUp(with event: NSEvent) { if dragging { dragging = false; endDrag(at: gridPoint(event)) } }
    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 10 : event.scrollingDeltaY
        if !scroll(by: delta, at: gridPoint(event)) { super.scrollWheel(with: event) }
    }

    // Gestes propres à un appareil (molette, aiguille de radio…). Points en coordonnées de la grille.
    func beginDrag(at point: CGPoint) -> Bool { false }
    func drag(to point: CGPoint) {}
    func endDrag(at point: CGPoint) {}
    func scroll(by delta: CGFloat, at point: CGPoint) -> Bool { false }

    /// Demande d'aller à une fraction du morceau.
    func seek(_ fraction: Double) {
        guard state.duration > 0 else { return }
        onAction?(.seek(min(max(fraction, 0), 1)))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? {
        state.title.isEmpty ? "Lecteur" : "Lecteur : \(state.title), \(state.artist)"
    }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [(String(localized: "Lecture ou pause"), Action.playPause), ("Suivant", .next), (String(localized: "Précédent"), .previous)].map { name, action in
            NSAccessibilityCustomAction(name: name) { [weak self] in self?.onAction?(action); return true }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { timer?.invalidate(); timer = nil }
    }

    /// Fond commun : caisse arrondie dans la finition choisie, chanfrein et quatre vis.
    func drawCase(_ ctx: CGContext) {
        let r = CGRect(origin: .zero, size: design).insetBy(dx: 8, dy: 8)
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(r, 18))
        ctx.clip()
        Materials.fill(ctx, r, finish: state.finish)
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(r.insetBy(dx: 0.75, dy: 0.75), 17.25))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.55 : 0.16))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        for (i, c) in [CGPoint(x: 24, y: 24), CGPoint(x: 436, y: 24), CGPoint(x: 24, y: 336), CGPoint(x: 436, y: 336)].enumerated() {
            Materials.screw(ctx, at: c, radius: 5, angle: CGFloat(i) * 1.1 + 0.4)
        }
    }

    /// Touche de piano chromée avec son pictogramme.
    func drawKey(_ ctx: CGContext, _ r: CGRect, symbol: String) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 4, color: Materials.gray(0, 0.55))
        ctx.addPath(Materials.roundedRect(r, 4))
        ctx.setFillColor(Materials.gray(0.6))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(r, 4))
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(0.92), Materials.gray(0.62), Materials.gray(0.74), Materials.gray(0.5)],
                         [0, 0.45, 0.62, 1], from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
        ctx.restoreGState()
        Materials.text(symbol, in: ctx, center: CGPoint(x: r.midX, y: r.midY), size: 12, weight: .bold, color: Materials.gray(0.14))
    }
}

