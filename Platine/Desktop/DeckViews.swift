import AppKit
import SwiftUI

// Lecteurs « cassette » et « CD » : des appareils imaginaires, dessinés par le code.
// Le décor est une image calculée une fois ; seules les pièces mobiles sont des calques.

/// Base commune : géométrie sur une grille de 460 × 360, boutons, horloge de rafraîchissement.
class DeckView: NSView {
    static let design = CGSize(width: 460, height: 360)

    struct State: Equatable {
        var title = "", artist = ""
        var artwork: NSImage?
        var playing = false
        var progress: Double = 0
        var position: Double = 0
        var finish: DeviceFinish = .walnut
    }

    enum Action { case previous, playPause, next }

    var onAction: ((Action) -> Void)?
    private(set) var state = State()
    let body = CALayer()
    private var drawnSize: CGSize = .zero
    private var timer: Timer?
    /// Boutons en coordonnées de la grille.
    var buttons: [(Action, CGRect)] { [] }
    private let pressLayer = CALayer()

    var k: CGFloat { bounds.width / Self.design.width }
    var scale: CGFloat { window?.backingScaleFactor ?? 2 }

    override init(frame: NSRect) {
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
            let t = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in self?.tick() }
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
        if running && layer.speed == 0 {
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

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let hit = buttons.first(where: { scaled($0.1).contains(p) }) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pressLayer.frame = scaled(hit.1)
        pressLayer.isHidden = false
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { self.pressLayer.isHidden = true }
        UISound.play(.click)
        onAction?(hit.0)
    }

    /// Fond commun : caisse arrondie dans la finition choisie, chanfrein et quatre vis.
    func drawCase(_ ctx: CGContext) {
        let r = CGRect(origin: .zero, size: Self.design).insetBy(dx: 8, dy: 8)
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

// MARK: - Cassette

/// Platine cassette : la bande passe réellement d'une bobine à l'autre au fil du morceau,
/// le compteur tourne et les vumètres suivent le son.
final class CassetteDeckView: DeckView {
    private var packs: [CAShapeLayer] = []
    private var hubs: [CALayer] = []
    private var needles: [CALayer] = []
    private var digits: [CATextLayer] = []
    private let glass = CALayer()

    private static let reels = [CGPoint(x: 166, y: 222), CGPoint(x: 294, y: 222)]
    private static let meters = [CGRect(x: 46, y: 46, width: 96, height: 58), CGRect(x: 318, y: 46, width: 96, height: 58)]
    private static let shell = CGRect(x: 82, y: 140, width: 296, height: 176)

    override var buttons: [(Action, CGRect)] {
        [(.previous, CGRect(x: 160, y: 48, width: 42, height: 32)),
         (.playPause, CGRect(x: 208, y: 48, width: 44, height: 32)),
         (.next, CGRect(x: 258, y: 48, width: 42, height: 32))]
    }

    override func buildLayers() {
        for _ in 0..<2 {
            let pack = CAShapeLayer()
            pack.fillColor = Materials.rgb(0.16, 0.09, 0.06)
            pack.strokeColor = Materials.rgb(0.36, 0.22, 0.14)
            layer?.addSublayer(pack)
            packs.append(pack)
            let hub = CALayer()
            layer?.addSublayer(hub)
            hubs.append(hub)
        }
        glass.contentsGravity = .resize
        layer?.addSublayer(glass)
        for _ in 0..<2 {
            let n = CALayer()
            n.backgroundColor = Materials.rgb(0.75, 0.1, 0.06)
            n.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(n)
            needles.append(n)
        }
        for _ in 0..<3 {
            let d = CATextLayer()
            d.alignmentMode = .center
            d.foregroundColor = Materials.gray(0.93)
            layer?.addSublayer(d)
            digits.append(d)
        }
    }

    override func drawBody(_ ctx: CGContext) {
        drawCase(ctx)
        // Logement de la cassette, en creux.
        let well = Self.shell.insetBy(dx: -10, dy: -10)
        ctx.addPath(Materials.roundedRect(well, 12))
        ctx.setFillColor(Materials.gray(0.05))
        ctx.fillPath()
        drawShell(ctx)
        // Vumètres : cadran crème, échelle et zone rouge.
        for (i, m) in Self.meters.enumerated() {
            ctx.addPath(Materials.roundedRect(m.insetBy(dx: -3, dy: -3), 6))
            ctx.setFillColor(Materials.gray(0.1))
            ctx.fillPath()
            ctx.saveGState()
            ctx.addPath(Materials.roundedRect(m, 4))
            ctx.clip()
            Materials.linear(ctx, [Materials.rgb(0.98, 0.93, 0.76), Materials.rgb(0.88, 0.80, 0.58)], [0, 1],
                             from: CGPoint(x: m.midX, y: m.maxY), to: CGPoint(x: m.midX, y: m.minY))
            ctx.restoreGState()
            let pivot = CGPoint(x: m.midX, y: m.minY + 4)
            for t in 0...10 {
                let a = CGFloat.pi / 2 + 0.8 - CGFloat(t) * 0.16
                ctx.setStrokeColor(t > 7 ? Materials.rgb(0.72, 0.1, 0.05) : Materials.gray(0.2))
                ctx.setLineWidth(t % 5 == 0 ? 1.4 : 0.8)
                ctx.move(to: CGPoint(x: pivot.x + cos(a) * 36, y: pivot.y + sin(a) * 36))
                ctx.addLine(to: CGPoint(x: pivot.x + cos(a) * (t % 5 == 0 ? 43 : 40), y: pivot.y + sin(a) * (t % 5 == 0 ? 43 : 40)))
                ctx.strokePath()
            }
            Materials.text(i == 0 ? "VU  G" : "VU  D", in: ctx, center: CGPoint(x: m.midX, y: m.minY + 20), size: 7,
                           color: Materials.gray(0.25), kern: 1)
        }
        for (b, symbol) in zip(buttons, ["◀◀", "▶ ❚❚", "▶▶"]) { drawKey(ctx, b.1, symbol: symbol) }
        // Compteur mécanique.
        let counter = CGRect(x: 200, y: 92, width: 60, height: 20)
        ctx.addPath(Materials.roundedRect(counter.insetBy(dx: -3, dy: -3), 4))
        ctx.setFillColor(Materials.gray(0.35))
        ctx.fillPath()
        for i in 0..<3 {
            let cell = CGRect(x: counter.minX + CGFloat(i) * 20 + 0.5, y: counter.minY, width: 19, height: counter.height)
            ctx.saveGState()
            ctx.clip(to: cell)
            Materials.linear(ctx, [Materials.gray(0.02), Materials.gray(0.2), Materials.gray(0.02)], [0, 0.5, 1],
                             from: CGPoint(x: cell.midX, y: cell.maxY), to: CGPoint(x: cell.midX, y: cell.minY))
            ctx.restoreGState()
        }
        let ink = state.finish.isLight ? Materials.gray(0.2) : Materials.gray(0.82)
        Materials.text("PLATINE  ·  STÉRÉO", in: ctx, center: CGPoint(x: 230, y: 24), size: 9, color: ink, kern: 3)
    }

    /// La cassette : coque fumée, étiquette de papier avec la pochette et le titre écrit à la main.
    private func drawShell(_ ctx: CGContext) {
        let s = Self.shell
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(s, 10))
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(0.24), Materials.gray(0.14)], [0, 1],
                         from: CGPoint(x: s.midX, y: s.maxY), to: CGPoint(x: s.midX, y: s.minY))
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(s.insetBy(dx: 0.6, dy: 0.6), 9.5))
        ctx.setStrokeColor(Materials.gray(1, 0.22))
        ctx.setLineWidth(1.2)
        ctx.strokePath()

        let label = CGRect(x: s.minX + 14, y: s.minY + 36, width: s.width - 28, height: s.height - 48)
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(label, 5))
        ctx.clip()
        ctx.setFillColor(Materials.rgb(0.93, 0.89, 0.79))
        ctx.fill(label)
        // Bande colorée tirée de la pochette.
        let band = CGRect(x: label.minX, y: label.minY, width: label.width, height: 26)
        if let cg = state.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.saveGState()
            ctx.clip(to: band)
            let side = label.width
            ctx.draw(cg, in: CGRect(x: label.minX, y: band.midY - side / 2, width: side, height: side))
            ctx.restoreGState()
        } else {
            for (i, c) in [(0.80, 0.25, 0.16), (0.91, 0.55, 0.18), (0.95, 0.76, 0.30)].enumerated() {
                ctx.setFillColor(Materials.rgb(c.0, c.1, c.2))
                ctx.fill(CGRect(x: band.minX, y: band.minY + CGFloat(2 - i) * 8.7, width: band.width, height: 8.7))
            }
        }
        ctx.setStrokeColor(Materials.rgb(0.35, 0.45, 0.7, 0.35))
        ctx.setLineWidth(0.7)
        for y in [label.maxY - 27, label.maxY - 45] {
            ctx.move(to: CGPoint(x: label.minX + 12, y: y))
            ctx.addLine(to: CGPoint(x: label.maxX - 12, y: y))
        }
        ctx.strokePath()
        ctx.restoreGState()
        let ink = Materials.rgb(0.09, 0.12, 0.35)
        Materials.text(state.title.isEmpty ? "Face A" : state.title, in: ctx, center: CGPoint(x: s.midX, y: label.maxY - 17),
                       size: 15, color: ink, font: "Noteworthy-Bold", maxWidth: label.width - 44)
        Materials.text(state.artist, in: ctx, center: CGPoint(x: s.midX, y: label.maxY - 37),
                       size: 11, color: ink, font: "Noteworthy-Light", maxWidth: label.width - 44)
        Materials.text("A", in: ctx, center: CGPoint(x: label.minX + 14, y: label.maxY - 17), size: 15, weight: .heavy, color: ink)

        // Fenêtre des bobines et pied de la cassette.
        let window = CGRect(x: s.minX + 40, y: Self.reels[0].y - 32, width: s.width - 80, height: 64)
        ctx.addPath(Materials.roundedRect(window, 32))
        ctx.setFillColor(Materials.gray(0.07))
        ctx.fillPath()
        let foot = CGMutablePath()
        foot.move(to: CGPoint(x: s.minX + 52, y: s.minY))
        foot.addLine(to: CGPoint(x: s.minX + 68, y: s.minY + 30))
        foot.addLine(to: CGPoint(x: s.maxX - 68, y: s.minY + 30))
        foot.addLine(to: CGPoint(x: s.maxX - 52, y: s.minY))
        foot.closeSubpath()
        ctx.addPath(foot)
        ctx.setFillColor(Materials.gray(0.19))
        ctx.fillPath()
        for x in [s.midX - 52, s.midX - 22, s.midX + 22, s.midX + 52] {
            ctx.setFillColor(Materials.gray(0.03))
            ctx.fillEllipse(in: CGRect(x: x - 5, y: s.minY + 9, width: 10, height: 10))
        }
        for (i, p) in [CGPoint(x: s.minX + 8, y: s.minY + 8), CGPoint(x: s.maxX - 8, y: s.minY + 8),
                       CGPoint(x: s.minX + 8, y: s.maxY - 8), CGPoint(x: s.maxX - 8, y: s.maxY - 8)].enumerated() {
            Materials.screw(ctx, at: p, radius: 3.2, angle: CGFloat(i) * 0.9)
        }
    }

    override func layoutParts() {
        let hubSide = 40 * k
        for (hub, c) in zip(hubs, Self.reels) {
            hub.bounds = CGRect(x: 0, y: 0, width: hubSide, height: hubSide)
            hub.position = scaled(c)
            hub.contents = Materials.image(hub.bounds.size, scale: scale) { ctx in
                ctx.scaleBy(x: hubSide / 40, y: hubSide / 40)
                ctx.setFillColor(Materials.gray(0.86))
                ctx.fillEllipse(in: CGRect(x: 2, y: 2, width: 36, height: 36))
                ctx.setFillColor(Materials.gray(0.06))
                ctx.fillEllipse(in: CGRect(x: 9, y: 9, width: 22, height: 22))
                ctx.setFillColor(Materials.gray(0.86))
                for i in 0..<6 {   // dents d'entraînement
                    ctx.saveGState()
                    ctx.translateBy(x: 20, y: 20)
                    ctx.rotate(by: CGFloat(i) * .pi / 3)
                    ctx.fill(CGRect(x: -2, y: 5.5, width: 4, height: 6))
                    ctx.restoreGState()
                }
            }
        }
        // Reflet de la vitre par-dessus la cassette.
        let well = Self.shell.insetBy(dx: -10, dy: -10)
        glass.frame = scaled(well)
        glass.contents = Materials.image(glass.bounds.size, scale: scale) { ctx in
            let r = CGRect(origin: .zero, size: glass.bounds.size)
            ctx.addPath(Materials.roundedRect(r, 12 * k))
            ctx.clip()
            Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.11), Materials.gray(1, 0.02), Materials.gray(1, 0)],
                             [0.30, 0.42, 0.55, 0.7], from: CGPoint(x: 0, y: 0), to: CGPoint(x: r.width, y: r.height))
        }
        for (i, needle) in needles.enumerated() {
            let m = Self.meters[i]
            needle.bounds = CGRect(x: 0, y: 0, width: 1.4 * k, height: 42 * k)
            needle.position = scaled(CGPoint(x: m.midX, y: m.minY + 4))
        }
        for (i, d) in digits.enumerated() {
            d.frame = scaled(CGRect(x: 200 + CGFloat(i) * 20, y: 93, width: 20, height: 17))
            d.font = NSFont.monospacedDigitSystemFont(ofSize: 13 * k, weight: .semibold)
            d.fontSize = 13 * k
            d.contentsScale = scale
        }
        tick()
    }

    override func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let p = min(max(state.progress, 0), 1)
        // La surface de bande est conservée : ce qui quitte la bobine gauche arrive sur la droite.
        let inner: CGFloat = 22, outer: CGFloat = 52
        let area = outer * outer - inner * inner
        for (i, pack) in packs.enumerated() {
            let share = i == 0 ? 1 - p : p
            let radius = (inner * inner + area * CGFloat(share)).squareRoot()
            let c = Self.reels[i]
            // La bande reste visible dans la fenêtre seulement.
            let circle = CGPath(ellipseIn: scaled(CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)),
                                transform: nil)
            let window = Materials.roundedRect(scaled(CGRect(x: 122, y: c.y - 32, width: 216, height: 64)), 32 * k)
            pack.path = circle.intersection(window)
        }
        let count = Int(state.position) % 1000
        for (i, d) in digits.enumerated() { d.string = String((count / [100, 10, 1][i]) % 10) }
        CATransaction.commit()
    }

    override func tick() {
        let level = state.playing ? AudioLevelMonitor.shared.sample().level : 0
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.09)
        for (i, needle) in needles.enumerated() {
            // La voie droite suit la gauche avec un léger écart : deux aiguilles jamais jumelles.
            let v = CGFloat(min(max(level * (i == 0 ? 1 : 0.9), 0), 1))
            needle.setAffineTransform(CGAffineTransform(rotationAngle: 0.8 - v * 1.6))
        }
        CATransaction.commit()
    }

    override func setRunning(_ running: Bool) {
        for hub in hubs { spin(hub, period: 2.2, running: running) }
    }
}

// MARK: - CD

/// Lecteur CD de table : disque irisé sous un couvercle, afficheur à cristaux liquides.
final class CDPlayerView: DeckView {
    private let disc = CALayer()
    private let sheen = CAGradientLayer()
    private let ring = CAShapeLayer()
    private let lid = CALayer()
    private let time = CATextLayer()
    private let status = CATextLayer()
    private var bars: [CALayer] = []

    private static let center = CGPoint(x: 164, y: 184)
    private static let radius: CGFloat = 128
    private static let screen = CGRect(x: 310, y: 190, width: 118, height: 112)

    override var buttons: [(Action, CGRect)] {
        [(.previous, CGRect(x: 310, y: 112, width: 36, height: 34)),
         (.playPause, CGRect(x: 351, y: 112, width: 36, height: 34)),
         (.next, CGRect(x: 392, y: 112, width: 36, height: 34))]
    }

    override func buildLayers() {
        layer?.addSublayer(disc)
        sheen.type = .conic
        sheen.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheen.endPoint = CGPoint(x: 0.5, y: 1)
        // Irisation : la lumière se décompose en deux secteurs opposés, qui ne tournent pas avec le disque.
        let hues: [CGFloat] = [0.0, 0.12, 0.3, 0.52, 0.68, 0.82]
        let fan = hues.map { NSColor(hue: $0, saturation: 0.75, brightness: 1, alpha: 0.34).cgColor }
        let clear = Materials.gray(1, 0)
        sheen.colors = [clear] + fan + [clear, clear] + fan + [clear]
        sheen.locations = [0.02, 0.07, 0.10, 0.13, 0.16, 0.19, 0.22, 0.28, 0.52, 0.57, 0.60, 0.63, 0.66, 0.69, 0.72, 0.80]
        sheen.mask = ring
        layer?.addSublayer(sheen)
        layer?.addSublayer(lid)
        for t in [time, status] {
            t.alignmentMode = .center
            t.foregroundColor = Materials.rgb(0.08, 0.16, 0.1)
            layer?.addSublayer(t)
        }
        for _ in 0..<12 {
            let b = CALayer()
            b.backgroundColor = Materials.rgb(0.08, 0.16, 0.1, 0.85)
            layer?.addSublayer(b)
            bars.append(b)
        }
    }

    override func drawBody(_ ctx: CGContext) {
        drawCase(ctx)
        // Berceau du disque, en creux.
        let c = Self.center, r = Self.radius + 14
        ctx.setFillColor(Materials.gray(0.04))
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.setStrokeColor(Materials.gray(0.75))
        ctx.setLineWidth(3)
        ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))

        let s = Self.screen
        ctx.addPath(Materials.roundedRect(s.insetBy(dx: -5, dy: -5), 8))
        ctx.setFillColor(Materials.gray(0.12))
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(s, 4))
        ctx.clip()
        Materials.linear(ctx, [Materials.rgb(0.66, 0.76, 0.60), Materials.rgb(0.55, 0.66, 0.50)], [0, 1],
                         from: CGPoint(x: s.midX, y: s.maxY), to: CGPoint(x: s.midX, y: s.minY))
        ctx.restoreGState()
        let lcd = Materials.rgb(0.08, 0.16, 0.1)
        Materials.text(state.title, in: ctx, center: CGPoint(x: s.midX, y: s.maxY - 16), size: 11, weight: .bold,
                       color: lcd, font: "Menlo-Bold", maxWidth: s.width - 10)
        Materials.text(state.artist, in: ctx, center: CGPoint(x: s.midX, y: s.maxY - 31), size: 9,
                       color: lcd, font: "Menlo", maxWidth: s.width - 10)

        for (b, symbol) in zip(buttons, ["◀◀", "▶❚❚", "▶▶"]) { drawKey(ctx, b.1, symbol: symbol) }
        let ink = state.finish.isLight ? Materials.gray(0.2) : Materials.gray(0.82)
        Materials.text("COMPACT DISC", in: ctx, center: CGPoint(x: 369, y: 68), size: 9, color: ink, kern: 2)
        Materials.text("PLATINE", in: ctx, center: CGPoint(x: 369, y: 50), size: 14, weight: .heavy, color: ink, kern: 4)
    }

    override func layoutParts() {
        let side = Self.radius * 2 * k
        let c = scaled(Self.center)
        disc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        disc.position = c
        disc.contents = Materials.image(disc.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            drawDisc(ctx, radius: Self.radius)
        }
        sheen.bounds = disc.bounds
        sheen.position = c
        ring.frame = sheen.bounds
        ring.fillRule = .evenOdd
        let mask = CGMutablePath()
        mask.addEllipse(in: sheen.bounds.insetBy(dx: 2 * k, dy: 2 * k))
        mask.addEllipse(in: sheen.bounds.insetBy(dx: side * 0.215, dy: side * 0.215))
        ring.path = mask

        // Couvercle transparent et palet central.
        let full = (Self.radius + 14) * 2 * k
        lid.bounds = CGRect(x: 0, y: 0, width: full, height: full)
        lid.position = c
        lid.contents = Materials.image(lid.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            let d = (Self.radius + 14) * 2
            let box = CGRect(x: 0, y: 0, width: d, height: d)
            ctx.saveGState()
            ctx.addEllipse(in: box.insetBy(dx: 2, dy: 2))
            ctx.clip()
            Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.14), Materials.gray(1, 0.01), Materials.gray(1, 0)],
                             [0.45, 0.62, 0.72, 0.9], from: .zero, to: CGPoint(x: d, y: d))
            ctx.restoreGState()
            let m = CGPoint(x: d / 2, y: d / 2)
            ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 4, color: Materials.gray(0, 0.6))
            ctx.setFillColor(Materials.gray(0.7))
            ctx.fillEllipse(in: CGRect(x: m.x - 13, y: m.y - 13, width: 26, height: 26))
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setFillColor(Materials.gray(0.92))
            ctx.fillEllipse(in: CGRect(x: m.x - 8, y: m.y - 6, width: 16, height: 14))
        }

        let s = Self.screen
        time.frame = scaled(CGRect(x: s.minX, y: s.minY + 34, width: s.width, height: 36))
        time.font = NSFont.monospacedDigitSystemFont(ofSize: 28 * k, weight: .medium)
        time.fontSize = 28 * k
        status.frame = scaled(CGRect(x: s.minX, y: s.minY + 24, width: s.width, height: 11))
        status.font = NSFont.systemFont(ofSize: 8 * k, weight: .bold)
        status.fontSize = 8 * k
        for t in [time, status] { t.contentsScale = scale }
        tick()
    }

    private func drawDisc(_ ctx: CGContext, radius r: CGFloat) {
        let c = CGPoint(x: r, y: r)
        func circle(_ radius: CGFloat) -> CGRect { CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2) }
        ctx.saveGState()
        ctx.addEllipse(in: circle(r))
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(0.86), Materials.gray(0.58), Materials.gray(0.80)], [0, 0.55, 1],
                         from: CGPoint(x: 0, y: r * 2), to: CGPoint(x: r * 2, y: 0))
        // Pistes : de très fins cercles.
        var radius = r * 0.97
        while radius > r * 0.4 {
            ctx.setStrokeColor(Materials.gray(1, 0.09))
            ctx.setLineWidth(0.35)
            ctx.strokeEllipse(in: circle(radius))
            radius -= 1.6
        }
        ctx.restoreGState()
        // Face imprimée : la pochette en anneau central.
        if let cg = state.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.saveGState()
            ctx.addEllipse(in: circle(r * 0.56))
            ctx.clip()
            ctx.draw(cg, in: circle(r * 0.56))
            ctx.restoreGState()
        }
        ctx.setFillColor(Materials.gray(0.78, 0.9))
        ctx.fillEllipse(in: circle(r * 0.2))
        ctx.setFillColor(Materials.gray(0.08))
        ctx.fillEllipse(in: circle(r * 0.11))
        ctx.setStrokeColor(Materials.gray(1, 0.5))
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: circle(r - 0.6))
    }

    override func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        time.string = formatTime(state.position)
        status.string = state.playing ? "▶ LECTURE" : "❚❚ PAUSE"
        CATransaction.commit()
    }

    override func tick() {
        let s = state.playing ? AudioLevelMonitor.shared.sample() : (level: 0, beat: 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            let shape = 0.55 + 0.45 * abs(sin(Double(i) * 1.7 + state.position * 3.1))
            let h = max(1.5, CGFloat(Double(s.level) * shape) * 16 + (i < 3 ? CGFloat(s.beat) * 4 : 0))
            bar.frame = scaled(CGRect(x: Self.screen.minX + 12 + CGFloat(i) * 8, y: Self.screen.minY + 6, width: 5, height: h))
        }
        CATransaction.commit()
    }

    override func setRunning(_ running: Bool) { spin(disc, period: 2.4, running: running) }
}

// MARK: - SwiftUI

struct DeckRepresentable: NSViewRepresentable {
    let style: DesktopStyle
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared

    func makeNSView(context: Context) -> DeckView {
        let v: DeckView = style == .cd ? CDPlayerView() : CassetteDeckView()
        v.onAction = {
            switch $0 {
            case .previous: MusicController.shared.previous()
            case .playPause: MusicController.shared.playPause()
            case .next: MusicController.shared.next()
            }
        }
        return v
    }

    func updateNSView(_ view: DeckView, context: Context) {
        view.update(DeckView.State(title: music.track?.title ?? "", artist: music.track?.artist ?? "",
                                   artwork: music.artwork, playing: music.isPlaying, progress: music.progress,
                                   position: music.currentPosition, finish: prefs.deviceFinish))
    }
}
