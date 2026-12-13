import AppKit
import SwiftUI

// MARK: - Outils communs aux appareils à bande (cassette et magnétophone)

/// Calculs sans dessin : bande, vumètres, compteur.
enum TapeKit {
    /// Rayon de la galette de bande : la surface de bande se conserve d'une bobine à l'autre.
    static func packRadius(share: Double, inner: CGFloat, outer: CGFloat) -> CGFloat {
        let s = CGFloat(min(max(share, 0), 1))
        return (inner * inner + (outer * outer - inner * inner) * s).squareRoot()
    }

    /// Loi d'un vrai vumètre : la déviation suit la tension, pas les décibels. +3 = bout de l'échelle.
    static func vuFraction(dB: Double) -> CGFloat { CGFloat(min(max(pow(10, (dB - 3) / 20), 0), 1)) }

    /// Déviation de l'aiguille pour un niveau normalisé 0…1 (les crêtes entrent dans le rouge).
    static func needleFraction(level: Float) -> CGFloat {
        let v = CGFloat(min(max(level, 0), 1))
        return min(pow(v, 1.35) * 0.92, 1)
    }

    /// Les trois chiffres d'un compteur mécanique, qui repasse de 999 à 000.
    static func counterDigits(position: Double, zero: Double) -> [Int] {
        let raw = Int((position - zero).rounded(.down)) % 1000
        let n = raw < 0 ? raw + 1000 : raw
        return [n / 100, (n / 10) % 10, n % 10]
    }

    /// Galette de bande : spires serrées et reflet, dessinées à la taille maximale puis réduites.
    static func drawPack(_ ctx: CGContext, center c: CGPoint, radius: CGFloat) {
        ctx.setFillColor(Materials.rgb(0.23, 0.12, 0.065))
        ctx.fillEllipse(in: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        var r = SeededRandom(seed: 11)
        var ring = radius * 0.2
        while ring < radius - 1 {
            ctx.setStrokeColor(r.next() < 0.55 ? Materials.rgb(0.10, 0.05, 0.02, 0.7) : Materials.rgb(0.52, 0.32, 0.18, 0.55))
            ctx.setLineWidth(0.5 + CGFloat(r.next()))
            ctx.strokeEllipse(in: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2))
            ring += 0.9 + CGFloat(r.next()) * 1.8
        }
        ctx.setStrokeColor(Materials.rgb(0.66, 0.43, 0.25))
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: CGRect(x: c.x - radius + 0.8, y: c.y - radius + 0.8, width: radius * 2 - 1.6, height: radius * 2 - 1.6))
    }

    /// Tangente commune extérieure à deux cercles : la normale (unitaire) du côté demandé.
    static func tangentNormal(_ c1: CGPoint, _ r1: CGFloat, _ c2: CGPoint, _ r2: CGFloat,
                              towards side: CGVector) -> CGFloat {
        let dx = c2.x - c1.x, dy = c2.y - c1.y
        let length = max(hypot(dx, dy), 0.001)
        let base = atan2(dy, dx), spread = acos(min(max((r1 - r2) / length, -1), 1))
        let a = base + spread, b = base - spread
        return cos(a) * side.dx + sin(a) * side.dy >= cos(b) * side.dx + sin(b) * side.dy ? a : b
    }
}

/// Rotation continue d'une pièce (sens direct), dont on peut changer la vitesse sans à-coup.
final class TapeSpinner {
    let layer: CALayer
    private(set) var period: Double = 0
    private(set) var running = false
    private var origin: CGFloat = 0
    private var since: CFTimeInterval = 0

    init(_ layer: CALayer) { self.layer = layer }

    func angle(at now: CFTimeInterval) -> CGFloat {
        guard running, period > 0 else { return origin }
        return (origin + CGFloat((now - since) / period) * 2 * .pi).truncatingRemainder(dividingBy: 2 * .pi)
    }

    /// Ne relance l'animation que si l'état change ou si la vitesse varie de plus de 4 %.
    func set(period newPeriod: Double, running newRunning: Bool) {
        let run = newRunning && !Motion.reduced && newPeriod > 0
        if run == running, !run || abs(newPeriod - period) < period * 0.04 { return }
        apply(angle: angle(at: CACurrentMediaTime()), period: newPeriod, running: run)
    }

    /// Fait tourner la pièce à la main.
    func nudge(by delta: CGFloat) {
        apply(angle: angle(at: CACurrentMediaTime()) + delta, period: period, running: running)
    }

    private func apply(angle: CGFloat, period newPeriod: Double, running newRunning: Bool) {
        origin = angle
        period = newPeriod
        running = newRunning
        since = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "tape")
        layer.setValue(angle, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
        guard newRunning else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = angle
        a.toValue = angle + 2 * .pi
        a.duration = newPeriod
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        layer.add(a, forKey: "tape")
    }
}

extension DeckView {
    /// Calque dont le dessin s'écrit en coordonnées de la grille.
    func tapePlace(_ layer: CALayer, _ rect: CGRect, draw: (CGContext) -> Void) {
        let frame = scaled(rect)
        layer.bounds = CGRect(origin: .zero, size: frame.size)
        layer.position = CGPoint(x: frame.minX + frame.width * layer.anchorPoint.x,
                                 y: frame.minY + frame.height * layer.anchorPoint.y)
        layer.contentsScale = scale
        layer.contents = Materials.image(frame.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -rect.minX, y: -rect.minY)
            draw(ctx)
        }
    }

    /// Creux fraisé dans la façade : bord sombre en haut, liseré clair en bas (lumière d'en haut à gauche).
    func tapeRecess(_ ctx: CGContext, _ r: CGRect, radius: CGFloat, floor: CGColor) {
        ctx.addPath(Materials.roundedRect(r.offsetBy(dx: 0.8, dy: -1.2), radius))
        ctx.setFillColor(Materials.gray(1, state.finish.isLight ? 0.75 : 0.2))
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(r, radius))
        ctx.clip()
        ctx.setFillColor(floor)
        ctx.fill(r)
        Materials.linear(ctx, [Materials.gray(0, 0.55), Materials.gray(0, 0)], [0, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.maxY - 12))
        ctx.restoreGState()
    }

    /// Plaque en relief (boîtier de vumètre, capot…), avec ombre portée et chanfrein.
    func tapeSlab(_ ctx: CGContext, _ path: CGPath, top: CGColor, bottom: CGColor, lift: CGFloat = 3) {
        let r = path.boundingBox
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: lift * 0.5 * k, height: -lift * k), blur: lift * 1.6 * k,
                      color: Materials.gray(0, 0.5))
        ctx.addPath(path)
        ctx.setFillColor(bottom)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        Materials.linear(ctx, [top, bottom], [0, 1], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.minX, y: r.minY))
        ctx.addPath(path)
        ctx.setStrokeColor(Materials.gray(1, 0.3))
        ctx.setLineWidth(1.4)
        ctx.translateBy(x: 0.4, y: -0.9)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

/// Vumètre à aiguille : cadran gradué de -20 à +3, zone rouge, vitre.
final class TapeVUMeter {
    struct Style {
        var face: (CGColor, CGColor)
        var ink: CGColor
        var red: CGColor
        var needle: CGColor
    }

    static let sweep: CGFloat = 0.76
    let face = CALayer()
    let needle = CALayer()
    private let glass = CALayer()
    private var value: CGFloat = 0

    func add(to parent: CALayer) {
        face.masksToBounds = true
        needle.anchorPoint = CGPoint(x: 0.5, y: 0)
        face.addSublayer(needle)
        face.addSublayer(glass)
        parent.addSublayer(face)
    }

    static func angle(fraction: CGFloat) -> CGFloat { sweep - fraction * 2 * sweep }

    func layout(_ rect: CGRect, style: Style, channel: String, in view: DeckView) {
        let size = rect.size
        let local = CGRect(origin: .zero, size: size)
        let pivot = CGPoint(x: size.width / 2, y: -size.height * 0.16)
        // Le rayon tient à la fois dans la hauteur et dans la largeur du cadran.
        let radius = min(size.height * 0.88, (size.width / 2 - 11) / sin(Self.sweep))
        view.tapePlace(face, rect) { ctx in
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.addPath(Materials.roundedRect(local, 4))
            ctx.clip()
            Materials.linear(ctx, [style.face.0, style.face.1], [0, 1],
                             from: CGPoint(x: 0, y: size.height), to: .zero)
            // Ampoule derrière le cadran.
            Materials.radial(ctx, [Materials.gray(1, 0.32), Materials.gray(1, 0)], [0, 1],
                             center: CGPoint(x: size.width / 2, y: size.height * 0.45), radius: size.width * 0.55)
            func point(_ fraction: CGFloat, _ r: CGFloat) -> CGPoint {
                let a = CGFloat.pi / 2 + Self.angle(fraction: fraction)
                return CGPoint(x: pivot.x + cos(a) * r, y: pivot.y + sin(a) * r)
            }
            let zero = TapeKit.vuFraction(dB: 0)
            ctx.setStrokeColor(style.ink)
            ctx.setLineWidth(1)
            ctx.addArc(center: pivot, radius: radius * 0.84, startAngle: .pi / 2 + Self.angle(fraction: 0),
                       endAngle: .pi / 2 + Self.angle(fraction: zero), clockwise: true)
            ctx.strokePath()
            ctx.setStrokeColor(style.red)
            ctx.setLineWidth(3.6)
            ctx.addArc(center: pivot, radius: radius * 0.86, startAngle: .pi / 2 + Self.angle(fraction: zero),
                       endAngle: .pi / 2 + Self.angle(fraction: 1), clockwise: true)
            ctx.strokePath()
            let labelled: Set<Int> = [-20, -10, -7, -5, -3, 0, 3]
            for dB in [-20, -10, -7, -5, -3, -2, -1, 0, 1, 2, 3] {
                let f = TapeKit.vuFraction(dB: Double(dB))
                let major = labelled.contains(dB)
                ctx.setStrokeColor(dB >= 0 ? style.red : style.ink)
                ctx.setLineWidth(major ? 1.2 : 0.7)
                ctx.move(to: point(f, radius * 0.84))
                ctx.addLine(to: point(f, radius * (major ? 0.93 : 0.9)))
                ctx.strokePath()
                if major {
                    Materials.text(dB > 0 ? "+\(dB)" : "\(abs(dB))", in: ctx, center: point(f, radius * 1.01),
                                   size: max(6, size.width * 0.058), color: dB >= 0 ? style.red : style.ink,
                                   font: "DINCondensed-Bold")
                }
            }
            Materials.text("VU", in: ctx, center: CGPoint(x: size.width / 2, y: size.height * 0.34),
                           size: size.height * 0.2, color: style.ink, font: "Futura-Medium", kern: 1)
            Materials.text(channel, in: ctx, center: CGPoint(x: 12, y: size.height * 0.16),
                           size: size.height * 0.13, color: style.ink, font: "Futura-Medium")
            // Cache du mécanisme, en bas.
            let hood = CGRect(x: size.width / 2 - size.width * 0.17, y: -size.height * 0.2,
                              width: size.width * 0.34, height: size.height * 0.36)
            ctx.setFillColor(Materials.gray(0.1))
            ctx.fillEllipse(in: hood)
            Materials.screw(ctx, at: CGPoint(x: size.width / 2, y: size.height * 0.07), radius: 2.2, angle: 0.7)
        }
        let k = view.k
        let start = size.height * 0.17 - pivot.y
        needle.bounds = CGRect(x: 0, y: 0, width: 2.4 * k, height: radius * 0.97 * k)
        needle.position = CGPoint(x: pivot.x * k, y: pivot.y * k)
        needle.contents = Materials.image(needle.bounds.size, scale: view.scale) { ctx in
            let h = radius * 0.97 * k, w = 2.4 * k, base = start * k
            ctx.setFillColor(style.needle)
            ctx.move(to: CGPoint(x: w * 0.1, y: base))
            ctx.addLine(to: CGPoint(x: w * 0.38, y: h))
            ctx.addLine(to: CGPoint(x: w * 0.62, y: h))
            ctx.addLine(to: CGPoint(x: w * 0.9, y: base))
            ctx.fillPath()
        }
        view.tapePlace(glass, local) { ctx in
            ctx.addPath(Materials.roundedRect(local, 4))
            ctx.clip()
            Materials.linear(ctx, [Materials.gray(0, 0.45), Materials.gray(0, 0)], [0, 1],
                             from: CGPoint(x: 0, y: size.height), to: CGPoint(x: 0, y: size.height - 9))
            let shine = CGMutablePath()
            shine.addLines(between: [CGPoint(x: size.width * 0.06, y: size.height), CGPoint(x: size.width * 0.34, y: size.height),
                                     CGPoint(x: size.width * 0.14, y: 0), CGPoint(x: 0, y: 0), CGPoint(x: 0, y: size.height * 0.6)])
            ctx.addPath(shine)
            ctx.setFillColor(Materials.gray(1, 0.13))
            ctx.fillPath()
        }
        set(value, animated: false)
    }

    /// Balistique d'aiguille : elle rejoint le niveau en quelques images, sans sauter.
    func drive(_ target: CGFloat) {
        value += (target - value) * (target > value ? 0.55 : 0.3)
        if target == 0 { value = 0 }
        set(value, animated: true)
    }

    private func set(_ fraction: CGFloat, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.07)
        needle.setAffineTransform(CGAffineTransform(rotationAngle: Self.angle(fraction: fraction)))
        CATransaction.commit()
    }
}

/// Touche à piano vue de dessus : face supérieure, tranche avant, et l'enfoncement quand elle reste engagée.
struct TapeKeyStyle {
    var top: CGColor
    var bottom: CGColor
    var side: CGColor
    var ink: CGColor

    static func draw(_ ctx: CGContext, _ r: CGRect, style: TapeKeyStyle, symbol: String, label: String,
                     down: Bool, accent: CGColor? = nil) {
        let travel: CGFloat = down ? 6 : 0
        let lip: CGFloat = down ? 3 : 9
        let face = CGRect(x: r.minX, y: r.minY + lip, width: r.width, height: r.height - 9 - (down ? travel - 6 : 0))
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1, height: down ? -1 : -4), blur: down ? 2 : 6, color: Materials.gray(0, 0.6))
        ctx.addPath(Materials.roundedRect(CGRect(x: r.minX, y: r.minY, width: r.width, height: face.maxY - r.minY), 4))
        ctx.setFillColor(style.side)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(face, 3.5))
        ctx.clip()
        Materials.linear(ctx, [style.top, style.bottom], [0, 1], from: CGPoint(x: face.midX, y: face.maxY),
                         to: CGPoint(x: face.midX, y: face.minY))
        // Cuvette pour le doigt.
        Materials.linear(ctx, [Materials.gray(0, 0.14), Materials.gray(1, 0.14)], [0, 1],
                         from: CGPoint(x: face.midX, y: face.minY + face.height * 0.5),
                         to: CGPoint(x: face.midX, y: face.minY))
        ctx.setFillColor(Materials.gray(1, 0.45))
        ctx.fill(CGRect(x: face.minX + 2, y: face.maxY - 1.4, width: face.width - 4, height: 1.4))
        if down {
            Materials.linear(ctx, [Materials.gray(0, 0.45), Materials.gray(0, 0.12)], [0, 1],
                             from: CGPoint(x: face.midX, y: face.maxY), to: CGPoint(x: face.midX, y: face.minY))
        }
        ctx.restoreGState()
        Materials.text(symbol, in: ctx, center: CGPoint(x: face.midX, y: face.midY + 7), size: 12, weight: .bold,
                       color: accent ?? style.ink)
        Materials.text(label, in: ctx, center: CGPoint(x: face.midX, y: face.midY - 10), size: 8.5,
                       color: style.ink, font: "DINCondensed-Bold", kern: 0.6, maxWidth: face.width - 4)
    }
}

// MARK: - Cassette

/// Platine à cassette à chargement par le dessus : vraie face de cassette, porte vitrée, vumètres,
/// touches à piano, compteur, niveau et sélecteur de réducteur de bruit.
final class CassetteDeckView: DeckView {
    override class var design: CGSize { CGSize(width: 540, height: 450) }

    enum Control: CaseIterable { case eject, rewind, play, forward, stop, pause, reset, dolby, level, door }

    static let shell = CGRect(x: 40, y: 170, width: 330, height: 208)
    private static let packOuter: CGFloat = 62
    static let doorRect = CGRect(x: 24, y: 152, width: 362, height: 244)
    static let reels = [CGPoint(x: 135, y: 286), CGPoint(x: 275, y: 286)]
    private static let window = CGRect(x: 90, y: 252, width: 230, height: 68)
    private static let meters = [CGRect(x: 404, y: 316, width: 112, height: 76), CGRect(x: 404, y: 228, width: 112, height: 76)]
    private static let dolbyRect = CGRect(x: 404, y: 176, width: 112, height: 36)
    private static let counterRect = CGRect(x: 406, y: 147, width: 60, height: 20)
    private static let resetCenter = CGPoint(x: 500, y: 157)
    private static let knobCenter = CGPoint(x: 460, y: 84)
    private static let keyOrder: [Control] = [.eject, .rewind, .play, .forward, .stop, .pause]

    /// La touche de lecture est plus large que les autres.
    static func keyRect(_ i: Int) -> CGRect {
        let widths: [CGFloat] = [52, 54, 74, 54, 54, 54]
        let x = 26 + widths.prefix(i).reduce(0, +) + CGFloat(i) * 3.4
        return CGRect(x: x, y: 52, width: widths[i], height: 66)
    }

    /// Zones cliquables propres à l'appareil, en coordonnées de la grille.
    var controls: [(Control, CGRect)] {
        var list = Self.keyOrder.enumerated().map { ($0.element, Self.keyRect($0.offset)) }
        list.append((.reset, CGRect(x: Self.resetCenter.x - 12, y: Self.resetCenter.y - 12, width: 24, height: 24)))
        list.append((.dolby, Self.dolbyRect))
        list.append((.level, CGRect(x: Self.knobCenter.x - 34, y: Self.knobCenter.y - 34, width: 68, height: 68)))
        list.append((.door, Self.doorRect))
        return list
    }

    /// Accès au volume du Mac (remplaçable pour les essais).
    var readVolume: () -> Float? = { SystemControls.volume }
    var writeVolume: (Float) -> Void = { SystemControls.volume = $0 }

    private(set) var ejected = false
    private(set) var stopped = false
    private(set) var dolby = UserDefaults.standard.integer(forKey: "cassette.dolby")
    private var counterZero: Double = 0
    private var wasPlaying = false
    private var lastTitle = ""
    private var held: Control?
    private var level: Float = 0.6
    private var dragStart: (y: CGFloat, value: Float) = (0, 0)

    private let cassette = CALayer()
    private let back = CALayer()
    private let well = CALayer()
    private var packs: [CALayer] = []
    private var hubs: [CALayer] = []
    private var spinners: [TapeSpinner] = []
    private let front = CALayer()
    private let door = CALayer()
    private var keys: [CALayer] = []
    private var keyDown: [Bool?] = []
    private var keyImages: [(CGImage?, CGImage?)] = []
    private let meterViews = [TapeVUMeter(), TapeVUMeter()]
    private var digits: [CATextLayer] = []
    private let resetCap = CALayer()
    private let dolbyCap = CALayer()
    private let knob = CALayer()
    private let lamp = CALayer()

    override func buildLayers() {
        guard let layer else { return }
        layer.addSublayer(cassette)
        cassette.addSublayer(back)
        well.masksToBounds = true   // les galettes ne se voient que dans la fenêtre
        cassette.addSublayer(well)
        for _ in 0..<2 {
            let pack = CALayer()
            well.addSublayer(pack)
            packs.append(pack)
        }
        for _ in 0..<2 {
            let hub = CALayer()
            cassette.addSublayer(hub)
            hubs.append(hub)
            spinners.append(TapeSpinner(hub))
        }
        cassette.addSublayer(front)
        door.anchorPoint = CGPoint(x: 0.5, y: 1)
        layer.addSublayer(door)
        for _ in Self.keyOrder {
            let key = CALayer()
            layer.addSublayer(key)
            keys.append(key)
        }
        keyDown = Array(repeating: nil, count: keys.count)
        meterViews.forEach { $0.add(to: layer) }
        for _ in 0..<3 {
            let d = CATextLayer()
            d.alignmentMode = .center
            d.foregroundColor = Materials.gray(0.95)
            layer.addSublayer(d)
            digits.append(d)
        }
        [resetCap, dolbyCap, knob, lamp].forEach { layer.addSublayer($0) }
    }

    // MARK: Finitions

    private var ink: CGColor { state.finish.isLight ? Materials.gray(0.16) : Materials.gray(0.86) }

    private var meterStyle: TapeVUMeter.Style {
        let red = Materials.rgb(0.78, 0.12, 0.07)
        switch state.finish {
        case .satin:
            return .init(face: (Materials.rgb(0.07, 0.10, 0.11), Materials.rgb(0.03, 0.05, 0.06)),
                         ink: Materials.rgb(0.55, 0.92, 0.86), red: Materials.rgb(1, 0.36, 0.25),
                         needle: Materials.rgb(1, 0.55, 0.15))
        case .walnut:
            return .init(face: (Materials.rgb(0.99, 0.92, 0.70), Materials.rgb(0.90, 0.78, 0.50)),
                         ink: Materials.gray(0.14), red: red, needle: Materials.gray(0.08))
        case .aluminium:
            return .init(face: (Materials.rgb(0.95, 0.96, 0.95), Materials.rgb(0.82, 0.85, 0.85)),
                         ink: Materials.gray(0.12), red: red, needle: Materials.rgb(0.75, 0.08, 0.05))
        case .ivory:
            return .init(face: (Materials.rgb(1, 0.78, 0.42), Materials.rgb(0.92, 0.56, 0.20)),
                         ink: Materials.rgb(0.22, 0.09, 0.02), red: Materials.rgb(0.62, 0.05, 0.02),
                         needle: Materials.rgb(0.2, 0.06, 0.02))
        }
    }

    private var keyStyle: TapeKeyStyle {
        switch state.finish {
        case .satin:
            return .init(top: Materials.gray(0.27), bottom: Materials.gray(0.14), side: Materials.gray(0.05),
                         ink: Materials.gray(0.9))
        case .walnut:
            return .init(top: Materials.gray(0.93), bottom: Materials.gray(0.64), side: Materials.gray(0.36),
                         ink: Materials.gray(0.12))
        case .aluminium:
            return .init(top: Materials.gray(0.86), bottom: Materials.gray(0.70), side: Materials.gray(0.44),
                         ink: Materials.gray(0.1))
        case .ivory:
            return .init(top: Materials.rgb(0.36, 0.22, 0.16), bottom: Materials.rgb(0.24, 0.13, 0.09),
                         side: Materials.rgb(0.12, 0.06, 0.04), ink: Materials.rgb(0.97, 0.93, 0.83))
        }
    }

    /// Teinte de la coque de la cassette.
    private var shellTone: (CGColor, CGColor, CGColor) {
        switch state.finish {
        case .satin: return (Materials.gray(0.30, 0.96), Materials.gray(0.16, 0.97), Materials.gray(0.88))
        case .walnut: return (Materials.rgb(0.34, 0.27, 0.23), Materials.rgb(0.19, 0.14, 0.12), Materials.rgb(0.93, 0.86, 0.72))
        case .aluminium: return (Materials.rgb(0.55, 0.60, 0.64), Materials.rgb(0.34, 0.39, 0.43), Materials.gray(0.97))
        case .ivory: return (Materials.rgb(0.93, 0.89, 0.78), Materials.rgb(0.78, 0.72, 0.59), Materials.rgb(0.28, 0.2, 0.12))
        }
    }

    // MARK: Décor fixe

    private static let deckTop = CGRect(x: 8, y: 34, width: 524, height: 408)
    private static let deckFront = CGRect(x: 8, y: 10, width: 524, height: 48)

    override func drawBody(_ ctx: CGContext) {
        // Épaisseur : la tranche avant, puis le dessus.
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(Self.deckFront, 12))
        ctx.clip()
        Materials.fill(ctx, Self.deckFront, finish: state.finish, seed: 21)
        ctx.setFillColor(Materials.gray(0, 0.42))
        ctx.fill(Self.deckFront)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(Self.deckTop, 14))
        ctx.clip()
        Materials.fill(ctx, Self.deckTop, finish: state.finish)
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(Self.deckTop.insetBy(dx: 0.8, dy: 0.8), 13.2))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.7 : 0.2))
        ctx.setLineWidth(1.6)
        ctx.strokePath()
        for x in [46.0, 494.0] as [CGFloat] {   // pieds
            ctx.addPath(Materials.roundedRect(CGRect(x: x - 20, y: 2, width: 40, height: 10), 3))
            ctx.setFillColor(Materials.gray(0.06))
            ctx.fillPath()
        }

        // Bandeau : marque et type d'appareil.
        Materials.text("PLATINE", in: ctx, center: CGPoint(x: 70, y: 419), size: 17, color: ink,
                       font: "Futura-Bold", kern: 3.5)
        ctx.setFillColor(ink.copy(alpha: 0.5) ?? ink)
        ctx.fill(CGRect(x: 134, y: 411, width: 1, height: 17))
        Materials.text("MAGNÉTOCASSETTE  STÉRÉO", in: ctx, center: CGPoint(x: 238, y: 419), size: 10, color: ink,
                       font: "Futura-Medium", kern: 1.2)
        Materials.text("MARCHE", in: ctx, center: CGPoint(x: 466, y: 419), size: 8.5, color: ink,
                       font: "DINCondensed-Bold", kern: 1)
        tapeRecess(ctx, CGRect(x: 494, y: 412, width: 15, height: 15), radius: 7.5, floor: Materials.gray(0.1))

        // Puits de la cassette, avec le mécanisme au fond.
        tapeRecess(ctx, Self.doorRect, radius: 12, floor: Materials.gray(0.055))
        for c in Self.reels {   // broches d'entraînement visibles quand la cassette se soulève
            ctx.setFillColor(Materials.gray(0.3))
            ctx.fillEllipse(in: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18))
        }

        // Charnières de la porte.
        for x in [Self.doorRect.minX + 46, Self.doorRect.maxX - 76] {
            let hinge = CGRect(x: x, y: Self.doorRect.maxY - 3, width: 30, height: 9)
            tapeSlab(ctx, Materials.roundedRect(hinge, 3), top: Materials.gray(0.85), bottom: Materials.gray(0.4), lift: 1.5)
            ctx.setFillColor(Materials.gray(0.15))
            ctx.fill(CGRect(x: x + 14.3, y: hinge.minY, width: 1.4, height: hinge.height))
        }

        // Boîtiers des vumètres.
        for m in Self.meters {
            tapeSlab(ctx, Materials.roundedRect(m.insetBy(dx: -5, dy: -5), 7),
                     top: Materials.gray(0.24), bottom: Materials.gray(0.07), lift: 2)
        }

        // Sélecteur de réducteur de bruit.
        Materials.text("RÉDUCTEUR DE BRUIT  NR", in: ctx, center: CGPoint(x: Self.dolbyRect.midX, y: Self.dolbyRect.maxY - 5),
                       size: 9, color: ink, font: "DINCondensed-Bold", kern: 0.5)
        tapeRecess(ctx, CGRect(x: 412, y: 189, width: 96, height: 13), radius: 6, floor: Materials.gray(0.04))
        for (i, t) in ["ARRÊT", "B", "C"].enumerated() {
            Materials.text(t, in: ctx, center: CGPoint(x: 428 + CGFloat(i) * 32, y: 181), size: 9, color: ink,
                           font: "DINCondensed-Bold")
        }

        // Compteur et remise à zéro.
        let c = Self.counterRect
        tapeRecess(ctx, c.insetBy(dx: -3, dy: -3), radius: 3, floor: Materials.gray(0.3))
        for i in 0..<3 {
            let cell = CGRect(x: c.minX + CGFloat(i) * 20 + 0.6, y: c.minY, width: 18.8, height: c.height)
            ctx.saveGState()
            ctx.clip(to: cell)
            Materials.linear(ctx, [Materials.gray(0), Materials.gray(0.24), Materials.gray(0)], [0, 0.5, 1],
                             from: CGPoint(x: cell.midX, y: cell.maxY), to: CGPoint(x: cell.midX, y: cell.minY))
            ctx.restoreGState()
        }
        Materials.text("COMPTEUR", in: ctx, center: CGPoint(x: c.midX, y: 140), size: 8, color: ink,
                       font: "DINCondensed-Bold", kern: 0.8)
        Materials.text("0", in: ctx, center: CGPoint(x: Self.resetCenter.x, y: 140), size: 8, color: ink,
                       font: "DINCondensed-Bold")
        tapeRecess(ctx, CGRect(x: Self.resetCenter.x - 9, y: Self.resetCenter.y - 9, width: 18, height: 18),
                   radius: 9, floor: Materials.gray(0.05))

        // Niveau : graduations autour du bouton.
        for i in 0...10 {
            let a = CGFloat.pi * 1.25 - CGFloat(i) / 10 * .pi * 1.5
            ctx.setStrokeColor(ink)
            ctx.setLineWidth(i % 5 == 0 ? 1.6 : 0.8)
            ctx.move(to: CGPoint(x: Self.knobCenter.x + cos(a) * 33, y: Self.knobCenter.y + sin(a) * 33))
            ctx.addLine(to: CGPoint(x: Self.knobCenter.x + cos(a) * 38, y: Self.knobCenter.y + sin(a) * 38))
            ctx.strokePath()
        }
        Materials.text("NIVEAU", in: ctx, center: CGPoint(x: Self.knobCenter.x, y: 48), size: 9.5, color: ink,
                       font: "DINCondensed-Bold", kern: 1.5)

        // Logement du clavier.
        tapeRecess(ctx, CGRect(x: 22, y: 48, width: 366, height: 76), radius: 6, floor: Materials.gray(0.045))

        // Tranche avant : prise casque et fentes d'aération.
        Materials.text("CASQUE", in: ctx, center: CGPoint(x: 76, y: 23), size: 8.5, color: Materials.gray(0.92),
                       font: "DINCondensed-Bold", kern: 1)
        ctx.setFillColor(Materials.gray(0.75))
        ctx.fillEllipse(in: CGRect(x: 99, y: 15, width: 16, height: 16))
        ctx.setFillColor(Materials.gray(0.03))
        ctx.fillEllipse(in: CGRect(x: 102.5, y: 18.5, width: 9, height: 9))
        for i in 0..<3 {
            ctx.addPath(Materials.roundedRect(CGRect(x: 330, y: 17 + CGFloat(i) * 5, width: 120, height: 2.2), 1.1))
            ctx.setFillColor(Materials.gray(0, 0.55))
            ctx.fillPath()
        }
        Materials.text("CHARGEMENT PAR LE DESSUS  ·  4,75 cm/s  ·  40 – 14 000 Hz", in: ctx,
                       center: CGPoint(x: 205, y: 138), size: 9, color: ink, font: "DINCondensed-Bold", kern: 0.6)
        for x in [22.0, 518.0] as [CGFloat] {
            Materials.screw(ctx, at: CGPoint(x: x, y: 24), radius: 4, angle: x / 90)
        }
    }

    // MARK: Cassette

    /// Fond de la coque, vu à travers la fenêtre.
    private func drawShellBack(_ ctx: CGContext) {
        ctx.addPath(Materials.roundedRect(Self.shell, 9))
        ctx.setFillColor(Materials.gray(0.09))
        ctx.fillPath()
        let w = Self.window
        // Graduation de la bande restante, imprimée sur le fond.
        for i in 0...12 {
            ctx.setFillColor(Materials.gray(0.75, 0.7))
            ctx.fill(CGRect(x: w.midX - 30 + CGFloat(i) * 5, y: w.minY + 6, width: 0.8, height: i % 6 == 0 ? 8 : 4))
        }
        Materials.text("100   50    0", in: ctx, center: CGPoint(x: w.midX, y: w.minY + 20), size: 7,
                       color: Materials.gray(0.7), font: "DINCondensed-Bold")
    }

    /// Face avant : coque, étiquette, fenêtre, trapèze du bas, ouvertures et vis.
    private func drawShellFront(_ ctx: CGContext) {
        let s = Self.shell, w = Self.window
        let tone = shellTone
        let outline = Materials.roundedRect(s, 9)
        ctx.saveGState()
        let holed = CGMutablePath()
        holed.addPath(outline)
        holed.addPath(Materials.roundedRect(w, 7))
        ctx.addPath(holed)
        ctx.clip(using: .evenOdd)
        Materials.linear(ctx, [tone.0, tone.1], [0, 1], from: CGPoint(x: s.minX, y: s.maxY), to: CGPoint(x: s.midX, y: s.minY))
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(s.insetBy(dx: 0.7, dy: 0.7), 8.4))
        ctx.setStrokeColor(Materials.gray(1, 0.35))
        ctx.setLineWidth(1.4)
        ctx.strokePath()
        // Joint des deux demi-coques.
        ctx.addPath(Materials.roundedRect(s.insetBy(dx: 4, dy: 4), 6))
        ctx.setStrokeColor(Materials.gray(0, 0.25))
        ctx.setLineWidth(0.8)
        ctx.strokePath()

        drawLabel(ctx)

        // Cadre et vitre de la fenêtre.
        ctx.addPath(Materials.roundedRect(w.insetBy(dx: -3, dy: -3), 9))
        ctx.setStrokeColor(tone.1.copy(alpha: 1) ?? tone.1)
        ctx.setLineWidth(5)
        ctx.strokePath()
        ctx.addPath(Materials.roundedRect(w.insetBy(dx: -0.5, dy: -0.5), 7))
        ctx.setStrokeColor(Materials.gray(0, 0.6))
        ctx.setLineWidth(1)
        ctx.strokePath()
        ctx.addPath(Materials.roundedRect(w.insetBy(dx: -6, dy: -6), 11))
        ctx.setStrokeColor(Materials.gray(1, 0.3))
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(w, 7))
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(0, 0.5), Materials.gray(0, 0)], [0, 1],
                         from: CGPoint(x: w.midX, y: w.maxY), to: CGPoint(x: w.midX, y: w.maxY - 10))
        ctx.restoreGState()

        drawFoot(ctx)

        for (i, p) in [CGPoint(x: s.minX + 9, y: s.minY + 9), CGPoint(x: s.maxX - 9, y: s.minY + 9),
                       CGPoint(x: s.minX + 9, y: s.maxY - 9), CGPoint(x: s.maxX - 9, y: s.maxY - 9)].enumerated() {
            ctx.setFillColor(Materials.gray(0, 0.45))
            ctx.fillEllipse(in: CGRect(x: p.x - 5.4, y: p.y - 5.4, width: 10.8, height: 10.8))
            Materials.screw(ctx, at: p, radius: 3.8, angle: CGFloat(i) * 0.9 + 0.3)
        }
    }

    private func drawLabel(_ ctx: CGContext) {
        let s = Self.shell, w = Self.window
        let label = CGRect(x: s.minX + 17, y: s.minY + 52, width: s.width - 34, height: s.height - 61)
        let paper = Materials.roundedRect(label, 6)
        let holed = CGMutablePath()
        holed.addPath(paper)
        holed.addPath(Materials.roundedRect(w.insetBy(dx: -9, dy: -7), 12))
        ctx.saveGState()
        ctx.addPath(holed)
        ctx.clip(using: .evenOdd)
        ctx.setFillColor(Materials.rgb(0.94, 0.91, 0.82))
        ctx.fill(label)
        var r = SeededRandom(seed: 5)
        for _ in 0..<1400 {   // grain du papier
            ctx.setFillColor(Materials.rgb(0.35, 0.28, 0.15, 0.12 * CGFloat(r.next())))
            ctx.fill(CGRect(x: label.minX + CGFloat(r.next()) * label.width, y: label.minY + CGFloat(r.next()) * label.height,
                            width: 0.7, height: 0.7))
        }
        // Décor sous et autour de la fenêtre : la pochette, ou trois filets.
        let picture = CGRect(x: label.minX, y: label.minY + 12, width: label.width, height: w.maxY + 7 - label.minY - 12)
        if let cg = state.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.saveGState()
            ctx.clip(to: picture)
            ctx.draw(cg, in: CGRect(x: label.minX, y: picture.midY - label.width / 2, width: label.width, height: label.width))
            ctx.restoreGState()
        } else {
            let stripes = [Materials.rgb(0.78, 0.22, 0.14), Materials.rgb(0.91, 0.52, 0.16), Materials.rgb(0.95, 0.75, 0.28)]
            for (i, c) in stripes.enumerated() {
                ctx.setFillColor(c)
                ctx.fill(CGRect(x: label.minX, y: w.midY + 6 - CGFloat(i) * 15, width: label.width, height: 12))
            }
        }
        // Ligne de fin d'étiquette.
        Materials.text("C-60", in: ctx, center: CGPoint(x: label.maxX - 24, y: label.minY + 4), size: 8,
                       color: Materials.gray(0.15), font: "Futura-Bold")
        ctx.restoreGState()

        let pen = Materials.rgb(0.08, 0.11, 0.38)
        ctx.setStrokeColor(Materials.rgb(0.35, 0.42, 0.62, 0.55))
        ctx.setLineWidth(0.7)
        for y in [label.maxY - 26, w.maxY + 9] {
            ctx.move(to: CGPoint(x: label.minX + 36, y: y))
            ctx.addLine(to: CGPoint(x: label.maxX - 10, y: y))
        }
        ctx.strokePath()
        let title = state.title.isEmpty ? "" : state.title
        Materials.text(title, in: ctx, center: CGPoint(x: s.midX + 12, y: label.maxY - 16), size: 15,
                       color: pen, font: "Noteworthy-Bold", maxWidth: label.width - 56)
        Materials.text(state.artist, in: ctx, center: CGPoint(x: s.midX + 12, y: w.maxY + 18), size: 10.5,
                       color: pen, font: "Noteworthy-Light", maxWidth: label.width - 56)
        // Repère de face.
        let mark = CGRect(x: label.minX + 8, y: label.maxY - 30, width: 22, height: 22)
        ctx.addPath(Materials.roundedRect(mark, 3))
        ctx.setFillColor(Materials.gray(0.1))
        ctx.fillPath()
        Materials.text("A", in: ctx, center: CGPoint(x: mark.midX, y: mark.midY), size: 16,
                       color: Materials.rgb(0.94, 0.91, 0.82), font: "Futura-Bold")
    }

    /// Le trapèze du bas : ouvertures des cabestans, du galet et de la tête, bande visible entre elles.
    private func drawFoot(_ ctx: CGContext) {
        let s = Self.shell
        let tone = shellTone
        let foot = CGMutablePath()
        foot.addLines(between: [CGPoint(x: s.minX + 40, y: s.minY), CGPoint(x: s.minX + 58, y: s.minY + 46),
                                CGPoint(x: s.maxX - 58, y: s.minY + 46), CGPoint(x: s.maxX - 40, y: s.minY)])
        foot.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2 * k), blur: 3 * k, color: Materials.gray(0, 0.45))
        ctx.addPath(foot)
        ctx.setFillColor(tone.1.copy(alpha: 1) ?? tone.1)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(foot)
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(1, 0.16), Materials.gray(0, 0.12)], [0, 1],
                         from: CGPoint(x: s.midX, y: s.minY + 46), to: CGPoint(x: s.midX, y: s.minY))
        ctx.restoreGState()
        ctx.addPath(foot)
        ctx.setStrokeColor(Materials.gray(1, 0.28))
        ctx.setLineWidth(1)
        ctx.strokePath()

        // Ouvertures du bord inférieur : galet (à droite), tête (au centre), effacement (à gauche).
        let openings = [CGRect(x: s.midX - 100, y: s.minY, width: 40, height: 17),
                        CGRect(x: s.midX - 36, y: s.minY, width: 72, height: 19),
                        CGRect(x: s.midX + 60, y: s.minY, width: 40, height: 17)]
        for o in openings {
            ctx.addPath(Materials.roundedRect(CGRect(x: o.minX, y: o.minY - 4, width: o.width, height: o.height + 4), 3))
            ctx.saveGState()
            ctx.clip()
            ctx.clip(to: o)
            ctx.setFillColor(Materials.gray(0.02))
            ctx.fill(o)
            ctx.restoreGState()
        }
        // Blindage et presseur de feutre sur son ressort, derrière la bande.
        ctx.setFillColor(Materials.gray(0.55))
        ctx.fill(CGRect(x: s.midX - 26, y: s.minY + 14, width: 52, height: 3))
        ctx.setStrokeColor(Materials.rgb(0.80, 0.55, 0.25))
        ctx.setLineWidth(1.4)
        ctx.move(to: CGPoint(x: s.midX - 24, y: s.minY + 14))
        ctx.addQuadCurve(to: CGPoint(x: s.midX + 24, y: s.minY + 14), control: CGPoint(x: s.midX, y: s.minY + 3))
        ctx.strokePath()
        ctx.setFillColor(Materials.rgb(0.79, 0.68, 0.46))
        ctx.fill(CGRect(x: s.midX - 9, y: s.minY + 8, width: 18, height: 6))
        // La bande, visible dans chaque ouverture.
        for o in openings {
            ctx.setFillColor(Materials.rgb(0.42, 0.23, 0.12))
            ctx.fill(CGRect(x: o.minX, y: s.minY + 3.5, width: o.width, height: 4.5))
            ctx.setFillColor(Materials.rgb(0.75, 0.52, 0.33))
            ctx.fill(CGRect(x: o.minX, y: s.minY + 7, width: o.width, height: 1))
        }
        // Trous des cabestans et des pions de centrage.
        for dx in [-78.0, 78.0] as [CGFloat] { hole(ctx, CGPoint(x: s.midX + dx, y: s.minY + 30), 8.5) }
        for dx in [-46.0, 46.0] as [CGFloat] { hole(ctx, CGPoint(x: s.midX + dx, y: s.minY + 31), 4.6) }
        Materials.screw(ctx, at: CGPoint(x: s.midX, y: s.minY + 34), radius: 3.8, angle: 1.9)
    }

    private func hole(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat) {
        ctx.setFillColor(Materials.gray(1, 0.3))
        ctx.fillEllipse(in: CGRect(x: c.x - r - 1.4, y: c.y - r - 2.4, width: r * 2 + 2.8, height: r * 2 + 2.8))
        ctx.setFillColor(Materials.gray(0.02))
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    private func drawHub(_ ctx: CGContext) {
        // Dessiné autour de l'origine.
        ctx.setFillColor(Materials.rgb(0.93, 0.92, 0.88))
        ctx.fillEllipse(in: CGRect(x: -21, y: -21, width: 42, height: 42))
        ctx.setStrokeColor(Materials.gray(0.55))
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: CGRect(x: -18, y: -18, width: 36, height: 36))
        ctx.setFillColor(Materials.gray(0.06))
        ctx.fillEllipse(in: CGRect(x: -12.5, y: -12.5, width: 25, height: 25))
        ctx.setFillColor(Materials.rgb(0.93, 0.92, 0.88))
        for i in 0..<6 {   // dents d'entraînement
            ctx.saveGState()
            ctx.rotate(by: CGFloat(i) * .pi / 3)
            ctx.fill(CGRect(x: -2.2, y: 6, width: 4.4, height: 7))
            ctx.restoreGState()
        }
        ctx.setFillColor(Materials.rgb(0.45, 0.25, 0.13))   // ergot qui retient l'amorce
        ctx.fill(CGRect(x: -2.5, y: 15, width: 5, height: 5))
    }

    // MARK: Pièces mobiles

    override func layoutParts() {
        body.shadowPath = Materials.roundedRect(scaled(Self.deckTop.union(Self.deckFront)), 14 * k)
        cassette.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        cassette.bounds = bounds
        cassette.position = CGPoint(x: bounds.midX, y: bounds.midY)
        cassette.shadowColor = Materials.gray(0)
        cassette.shadowRadius = 9 * k
        cassette.shadowPath = Materials.roundedRect(scaled(Self.shell), 9 * k)
        tapePlace(back, Self.shell) { self.drawShellBack($0) }
        tapePlace(front, Self.shell) { self.drawShellFront($0) }
        well.frame = scaled(Self.window)
        well.cornerRadius = 7 * k
        for (pack, c) in zip(packs, Self.reels) {
            let r = Self.packOuter
            tapePlace(pack, CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) { TapeKit.drawPack($0, center: c, radius: r) }
            pack.position = scaled(CGPoint(x: c.x - Self.window.minX, y: c.y - Self.window.minY))
        }
        for (hub, c) in zip(hubs, Self.reels) {
            tapePlace(hub, CGRect(x: c.x - 22, y: c.y - 22, width: 44, height: 44)) {
                $0.translateBy(x: c.x, y: c.y)
                self.drawHub($0)
            }
        }
        layoutDoor()
        layoutKeys()
        for (i, meter) in meterViews.enumerated() {
            meter.layout(Self.meters[i], style: meterStyle, channel: i == 0 ? "G" : "D", in: self)
        }
        for (i, d) in digits.enumerated() {
            d.frame = scaled(CGRect(x: Self.counterRect.minX + CGFloat(i) * 20, y: Self.counterRect.minY + 1.5, width: 20, height: 16))
            d.font = NSFont.monospacedDigitSystemFont(ofSize: 13 * k, weight: .semibold)
            d.fontSize = 13 * k
            d.contentsScale = scale
        }
        layoutSmallParts()
    }

    private func layoutDoor() {
        let d = Self.doorRect
        tapePlace(door, d) { ctx in
            let inner = d.insetBy(dx: 11, dy: 11)
            let frame = CGMutablePath()
            frame.addPath(Materials.roundedRect(d.insetBy(dx: 2, dy: 2), 11))
            frame.addPath(Materials.roundedRect(inner, 8))
            ctx.saveGState()
            ctx.addPath(frame)
            ctx.clip(using: .evenOdd)
            let light = self.state.finish == .aluminium || self.state.finish == .walnut
            Materials.linear(ctx, light ? [Materials.gray(0.88), Materials.gray(0.55), Materials.gray(0.7)]
                                        : [Materials.gray(0.30), Materials.gray(0.12), Materials.gray(0.18)],
                             [0, 0.6, 1], from: CGPoint(x: d.minX, y: d.maxY), to: CGPoint(x: d.maxX, y: d.minY))
            ctx.restoreGState()
            ctx.addPath(Materials.roundedRect(inner, 8))
            ctx.setStrokeColor(Materials.gray(0, 0.7))
            ctx.setLineWidth(1.2)
            ctx.strokePath()
            ctx.addPath(Materials.roundedRect(d.insetBy(dx: 2.6, dy: 2.6), 10.5))
            ctx.setStrokeColor(Materials.gray(1, 0.35))
            ctx.setLineWidth(1)
            ctx.strokePath()
            // Vitre : deux reflets en biais.
            ctx.saveGState()
            ctx.addPath(Materials.roundedRect(inner, 8))
            ctx.clip()
            ctx.setFillColor(Materials.rgb(0.55, 0.65, 0.7, 0.05))
            ctx.fill(inner)
            for (x, width, a) in [(0.10, 46.0, 0.10), (0.30, 14.0, 0.07), (0.86, 24.0, 0.05)] as [(CGFloat, CGFloat, CGFloat)] {
                let x0 = inner.minX + inner.width * x
                let band = CGMutablePath()
                band.addLines(between: [CGPoint(x: x0, y: inner.minY), CGPoint(x: x0 + width, y: inner.minY),
                                        CGPoint(x: x0 + width + 80, y: inner.maxY), CGPoint(x: x0 + 80, y: inner.maxY)])
                ctx.addPath(band)
                ctx.setFillColor(Materials.gray(1, a))
                ctx.fillPath()
            }
            ctx.restoreGState()
            // Poignée.
            ctx.addPath(Materials.roundedRect(CGRect(x: d.midX - 28, y: d.minY + 3, width: 56, height: 5), 2.5))
            ctx.setFillColor(Materials.gray(0, 0.45))
            ctx.fillPath()
        }
        applyDoor(animated: false)
    }

    private func layoutKeys() {
        let style = keyStyle
        let symbols = ["⏏\u{FE0E}", "◀◀", "▶", "▶▶", "■", "❚❚"]
        let labels = ["ÉJECTER", "RETOUR", "LECTURE", "AVANCE", "ARRÊT", "PAUSE"]
        keyImages = (0..<keys.count).map { i in
            let r = Self.keyRect(i)
            let bounds = scaled(r.insetBy(dx: -6, dy: -8))
            func render(_ down: Bool) -> CGImage? {
                Materials.image(bounds.size, scale: scale) { ctx in
                    ctx.scaleBy(x: k, y: k)
                    ctx.translateBy(x: -r.minX + 6, y: -r.minY + 8)
                    TapeKeyStyle.draw(ctx, r, style: style, symbol: symbols[i], label: labels[i], down: down,
                                      accent: i == 2 && down ? Materials.rgb(0.25, 0.85, 0.35) : nil)
                }
            }
            keys[i].frame = bounds
            return (render(false), render(true))
        }
        keyDown = Array(repeating: nil, count: keys.count)
        applyKeys()
    }

    private func layoutSmallParts() {
        let rc = Self.resetCenter
        tapePlace(resetCap, CGRect(x: rc.x - 8, y: rc.y - 8, width: 16, height: 16)) { ctx in
            Materials.radial(ctx, [Materials.gray(0.97), Materials.gray(0.62), Materials.gray(0.4)], [0, 0.6, 1],
                             center: rc, radius: 7.4)
        }
        tapePlace(dolbyCap, CGRect(x: 0, y: 0, width: 26, height: 17)) { ctx in
            let r = CGRect(x: 1, y: 2, width: 24, height: 13)
            self.tapeSlab(ctx, Materials.roundedRect(r, 3), top: Materials.gray(0.95), bottom: Materials.gray(0.5), lift: 1.2)
            ctx.setFillColor(Materials.gray(0.25))
            for x in [9.0, 12.5, 16.0] as [CGFloat] { ctx.fill(CGRect(x: x, y: 5, width: 1.2, height: 7)) }
        }
        let c = Self.knobCenter
        let box = CGRect(x: c.x - 32, y: c.y - 32, width: 64, height: 64)
        // Ombre fixe (la lumière ne tourne pas avec le bouton).
        knob.shadowColor = Materials.gray(0)
        knob.shadowOpacity = 0.6
        knob.shadowRadius = 5 * k
        knob.shadowOffset = CGSize(width: 2 * k, height: -5 * k)
        knob.shadowPath = CGPath(ellipseIn: CGRect(x: 4 * k, y: 4 * k, width: 56 * k, height: 56 * k), transform: nil)
        tapePlace(knob, box) { ctx in
            ctx.saveGState()
            for i in 0..<48 {   // moletage
                let a = CGFloat(i) / 48 * 2 * .pi
                ctx.setStrokeColor(Materials.gray(i % 2 == 0 ? 0.62 : 0.3))
                ctx.setLineWidth(3.8)
                ctx.addArc(center: c, radius: 26, startAngle: a, endAngle: a + 2 * .pi / 48, clockwise: false)
                ctx.strokePath()
            }
            ctx.addEllipse(in: CGRect(x: c.x - 24, y: c.y - 24, width: 48, height: 48))
            ctx.clip()
            Materials.linear(ctx, [Materials.gray(0.92), Materials.gray(0.55), Materials.gray(0.75), Materials.gray(0.45)],
                             [0, 0.45, 0.65, 1], from: CGPoint(x: c.x - 20, y: c.y + 24), to: CGPoint(x: c.x + 20, y: c.y - 24))
            for r in stride(from: 3.0 as CGFloat, to: 24, by: 2.2) {   // tournage concentrique
                ctx.setStrokeColor(Materials.gray(1, 0.14))
                ctx.setLineWidth(0.6)
                ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            }
            ctx.restoreGState()
            ctx.addPath(Materials.roundedRect(CGRect(x: c.x - 1.8, y: c.y + 10, width: 3.6, height: 14), 1.8))
            ctx.setFillColor(Materials.gray(0.08))
            ctx.fillPath()
        }
        lamp.frame = scaled(CGRect(x: 496.5, y: 414.5, width: 10, height: 10))
        lamp.cornerRadius = 5 * k
        lamp.shadowColor = Materials.rgb(1, 0.5, 0.1)
        lamp.shadowOffset = .zero
        lamp.shadowRadius = 5 * k
        applyControls()
    }

    // MARK: État

    override func refresh() {
        if state.title != lastTitle { lastTitle = state.title; counterZero = 0 }
        if state.playing && !wasPlaying {
            stopped = false
            if ejected { ejected = false; applyDoor(animated: true) }
        }
        wasPlaying = state.playing
        level = readVolume() ?? level
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let p = min(max(state.progress, 0), 1)
        for (i, pack) in packs.enumerated() {
            let radius = TapeKit.packRadius(share: i == 0 ? 1 - p : p, inner: 23, outer: Self.packOuter)
            pack.setAffineTransform(CGAffineTransform(scaleX: radius / Self.packOuter, y: radius / Self.packOuter))
            // Vitesse linéaire constante : la petite galette tourne vite, la grande lentement.
            spinners[i].set(period: Double(radius) / 17, running: state.playing && !ejected)
        }
        CATransaction.commit()
        applyCounter()
        applyKeys()
        applyControls()
    }

    private func applyCounter() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (d, n) in zip(digits, TapeKit.counterDigits(position: state.position, zero: counterZero)) { d.string = String(n) }
        CATransaction.commit()
    }

    var counterValue: [Int] { TapeKit.counterDigits(position: state.position, zero: counterZero) }

    /// Quelles touches sont enfoncées.
    func isDown(_ control: Control) -> Bool {
        if held == control { return true }
        switch control {
        case .play: return !ejected && !stopped && (state.playing || (!state.title.isEmpty && state.progress > 0))
        case .pause: return !ejected && !stopped && !state.playing && !state.title.isEmpty && state.progress > 0
        default: return false
        }
    }

    private func applyKeys() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, key) in keys.enumerated() where i < keyImages.count {
            let down = isDown(Self.keyOrder[i])
            guard keyDown[i] != down else { continue }
            keyDown[i] = down
            key.contents = down ? keyImages[i].1 : keyImages[i].0
        }
        CATransaction.commit()
    }

    private func applyControls() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dolbyCap.position = scaled(CGPoint(x: 428 + CGFloat(min(max(dolby, 0), 2)) * 32, y: 195.5))
        knob.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat.pi * 0.75 - CGFloat(level) * .pi * 1.5))
        let on = state.playing && !ejected
        lamp.backgroundColor = on ? Materials.rgb(1, 0.62, 0.18) : Materials.rgb(0.32, 0.13, 0.05)
        lamp.shadowOpacity = on ? 1 : 0
        resetCap.setAffineTransform(held == .reset ? CGAffineTransform(scaleX: 0.84, y: 0.84) : .identity)
        CATransaction.commit()
    }

    private func applyDoor(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated || Motion.reduced)
        CATransaction.setAnimationDuration(0.45)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        var t = CATransform3DIdentity
        if ejected {
            t.m34 = -1 / (2000 * max(k, 0.1))
            t = CATransform3DRotate(t, -0.62, 1, 0, 0)
        }
        door.transform = t
        cassette.setAffineTransform(ejected ? CGAffineTransform(translationX: 0, y: 7 * k).scaledBy(x: 1.025, y: 1.025) : .identity)
        cassette.shadowOpacity = ejected ? 0.8 : 0
        cassette.shadowOffset = CGSize(width: 4 * k, height: -10 * k)
        CATransaction.commit()
    }

    override func tick() {
        let level = state.playing && !ejected ? AudioLevelMonitor.shared.sample().level : 0
        // La voie droite suit la gauche avec un léger écart : deux aiguilles jamais jumelles.
        meterViews[0].drive(TapeKit.needleFraction(level: level))
        meterViews[1].drive(TapeKit.needleFraction(level: level * 0.93))
    }

    override func setRunning(_ running: Bool) {}

    // MARK: Gestes

    /// Appui sur une commande (le clic, sans la souris).
    func press(_ control: Control) {
        switch control {
        case .play:
            held = nil
            stopped = false
            if ejected { ejected = false; applyDoor(animated: true) }
            if !state.playing { onAction?(.playPause) }
        case .pause:
            guard !ejected, !state.title.isEmpty else { held = control; break }
            stopped = false
            onAction?(.playPause)
        case .stop:
            held = control
            stopped = true
            if state.playing { onAction?(.playPause) }
        case .eject:
            held = control
            ejected.toggle()
            stopped = true
            if ejected, state.playing { onAction?(.playPause) }
            applyDoor(animated: true)
        case .rewind:
            held = control
            onAction?(.previous)
        case .forward:
            held = control
            onAction?(.next)
        case .reset:
            held = control
            counterZero = state.position
            applyCounter()
        case .dolby:
            dolby = (dolby + 1) % 3
            UserDefaults.standard.set(dolby, forKey: "cassette.dolby")
        case .door:
            guard ejected else { return }
            ejected = false
            applyDoor(animated: true)
        case .level:
            break
        }
        refresh()
    }

    func release() {
        held = nil
        applyKeys()
        applyControls()
    }

    private func control(at p: CGPoint) -> Control? { controls.first { $0.1.contains(p) }?.0 }

    private func setLevel(_ v: Float) {
        level = min(max(v, 0), 1)
        writeVolume(level)
        applyControls()
    }

    override func beginDrag(at point: CGPoint) -> Bool {
        guard let hit = control(at: point), hit != .door || ejected else { return false }
        if hit == .level {
            dragStart = (point.y, readVolume() ?? level)
            held = .level
            return true
        }
        UISound.play(.click)
        if hit == .dolby, point.y < Self.dolbyRect.maxY {
            // On clique directement sur la position voulue.
            dolby = (min(max(Int((point.x - 412) / 32), 0), 2) + 2) % 3
        }
        press(hit)
        return true
    }

    override func drag(to point: CGPoint) {
        if held == .level { setLevel(dragStart.value + Float((point.y - dragStart.y) / 120)) }
    }

    override func endDrag(at point: CGPoint) { release() }

    override func scroll(by delta: CGFloat, at point: CGPoint) -> Bool {
        guard control(at: point) == .level else { return false }
        setLevel((readVolume() ?? level) + Float(delta) * 0.02)
        return true
    }
}
