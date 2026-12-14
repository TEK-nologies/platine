import AppKit
import SwiftUI

// MARK: - Magnétophone à bandes

/// Magnétophone à bandes de studio : deux grandes bobines, bras de tension, galets-guides, têtes sous capot,
/// cabestan et galet presseur. La bande passe réellement d'une bobine à l'autre ; on peut bobiner à la main.
final class ReelRecorderView: DeckView {
    override class var design: CGSize { CGSize(width: 500, height: 560) }

    enum Control: CaseIterable { case rewind, stop, play, pause, forward, reset, speed }

    static let reelCenters = [CGPoint(x: 132, y: 412), CGPoint(x: 368, y: 412)]
    static let flangeRadius: CGFloat = 112
    static let hubRadius: CGFloat = 36
    static let packRadius: CGFloat = 103
    /// Secondes de musique parcourues en faisant faire un tour à une bobine à la main.
    static let secondsPerTurn = 12.0

    private static let armPivots = [CGPoint(x: 106, y: 250), CGPoint(x: 394, y: 250)]
    private static let armLength: CGFloat = 43
    private static let tensionRadius: CGFloat = 11
    private static let guides = [CGPoint(x: 150, y: 221), CGPoint(x: 350, y: 221)]
    private static let guideRadius: CGFloat = 9
    private static let capstan = CGPoint(x: 303, y: 217)
    private static let pinchHome = CGPoint(x: 303, y: 195)
    private static let pinchPivot = CGPoint(x: 340, y: 177)
    private static let meters = [CGRect(x: 32, y: 88, width: 148, height: 74), CGRect(x: 320, y: 88, width: 148, height: 74)]
    private static let counterRect = CGRect(x: 216, y: 138, width: 60, height: 20)
    private static let resetCenter = CGPoint(x: 295, y: 148)
    private static let speedCenter = CGPoint(x: 250, y: 107)
    private static let keyOrder: [Control] = [.rewind, .stop, .play, .pause, .forward]

    static func keyRect(_ i: Int) -> CGRect { CGRect(x: 36 + CGFloat(i) * 87, y: 24, width: 80, height: 50) }

    var controls: [(Control, CGRect)] {
        var list = Self.keyOrder.enumerated().map { ($0.element, Self.keyRect($0.offset)) }
        list.append((.reset, CGRect(x: Self.resetCenter.x - 11, y: Self.resetCenter.y - 11, width: 22, height: 22)))
        list.append((.speed, CGRect(x: Self.speedCenter.x - 40, y: Self.speedCenter.y - 19, width: 80, height: 38)))
        return list
    }

    /// Angle d'un bras de tension : tiré vers l'intérieur par la bande tendue, retombé à l'arrêt.
    static func armAngle(side: Int, tensioned: Bool, wobble: CGFloat = 0) -> CGFloat {
        let left = (tensioned ? 162 : 196) * CGFloat.pi / 180 + wobble
        return side == 0 ? left : .pi - left
    }

    static func tensionRoller(side: Int, angle: CGFloat) -> CGPoint {
        let p = armPivots[side]
        return CGPoint(x: p.x + cos(angle) * armLength, y: p.y + sin(angle) * armLength)
    }

    /// Trajet de la bande : bobine, bras de tension, guide, têtes et cabestan, guide, bras, bobine.
    static func tapePath(leftRadius: CGFloat, rightRadius: CGFloat, leftArm: CGFloat, rightArm: CGFloat) -> CGPath {
        let path = CGMutablePath()
        func on(_ c: CGPoint, _ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }
        func wrap(_ c: CGPoint, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat) {
            var turn = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
            if turn < 0 { turn += 2 * .pi }
            guard turn < .pi else { return }
            path.addArc(center: c, radius: r, startAngle: from, endAngle: from + turn, clockwise: false)
        }
        let L = reelCenters[0], R = reelCenters[1]
        let tl = tensionRoller(side: 0, angle: leftArm), tr = tensionRoller(side: 1, angle: rightArm)
        let tR = tensionRadius, gR = guideRadius, gl = guides[0], gr = guides[1]
        let down = CGVector(dx: 0, dy: -1)
        let a1 = TapeKit.tangentNormal(L, leftRadius, tl, tR, towards: CGVector(dx: -1, dy: 0))
        let a2 = TapeKit.tangentNormal(tl, tR, gl, gR, towards: down)
        let a3 = TapeKit.tangentNormal(gr, gR, tr, tR, towards: down)
        let a4 = TapeKit.tangentNormal(tr, tR, R, rightRadius, towards: CGVector(dx: 1, dy: 0))
        path.move(to: on(L, leftRadius, a1))
        path.addLine(to: on(tl, tR, a1))
        wrap(tl, tR, a1, a2)
        path.addLine(to: on(gl, gR, a2))
        wrap(gl, gR, a2, 1.5 * .pi)
        path.addLine(to: on(gr, gR, 1.5 * .pi))
        wrap(gr, gR, 1.5 * .pi, a3)
        path.addLine(to: on(tr, tR, a3))
        wrap(tr, tR, a3, a4)
        path.addLine(to: on(R, rightRadius, a4))
        return path
    }

    private(set) var stopped = false
    private(set) var slow = UserDefaults.standard.bool(forKey: "reel.slow")
    private(set) var scrub: Double?
    private var counterZero: Double = 0
    private var lastTitle = ""
    private var wasPlaying = false
    private var held: Control?
    private var dragReel = 0
    private var dragAngle: CGFloat = 0
    private var wobble: Double = 0
    private var scrollWork: DispatchWorkItem?

    private var packs: [CALayer] = []
    private let tape = CAShapeLayer()
    private let tapeShine = CAShapeLayer()
    private var reels: [CALayer] = []
    private var gloss: [CALayer] = []
    private var reelSpinners: [TapeSpinner] = []
    private var arms: [CALayer] = []
    private var rollers: [CALayer] = []
    private var rollerSpinners: [TapeSpinner] = []
    private var guideCaps: [CALayer] = []
    private let pinch = CALayer()
    private let pinchWheel = CALayer()
    private let capstanShaft = CALayer()
    private let cover = CALayer()
    private var keys: [CALayer] = []
    private var keyDown: [Bool?] = []
    private var keyImages: [(CGImage?, CGImage?)] = []
    private let meterViews = [TapeVUMeter(), TapeVUMeter()]
    private var digits: [CATextLayer] = []
    private let resetCap = CALayer()
    private let speedKnob = CALayer()

    override func buildLayers() {
        guard let layer else { return }
        for _ in 0..<2 {
            let pack = CALayer()
            layer.addSublayer(pack)
            packs.append(pack)
        }
        tape.fillColor = nil
        tape.strokeColor = Materials.rgb(0.27, 0.14, 0.07)
        tape.lineJoin = .round
        tapeShine.fillColor = nil
        tapeShine.strokeColor = Materials.rgb(0.78, 0.55, 0.36, 0.75)
        layer.addSublayer(tape)
        layer.addSublayer(tapeShine)
        for _ in 0..<2 {   // bras de tension et leurs galets
            let arm = CALayer(), roller = CALayer()
            layer.addSublayer(arm)
            layer.addSublayer(roller)
            arms.append(arm)
            rollers.append(roller)
        }
        for _ in 0..<2 {
            let cap = CALayer()
            layer.addSublayer(cap)
            guideCaps.append(cap)
        }
        rollerSpinners = (rollers + guideCaps).map { TapeSpinner($0) }
        layer.addSublayer(capstanShaft)
        layer.addSublayer(pinch)
        pinch.addSublayer(pinchWheel)
        rollerSpinners.append(TapeSpinner(pinchWheel))
        layer.addSublayer(cover)
        for _ in 0..<2 {
            let reel = CALayer(), shine = CALayer()
            layer.addSublayer(reel)
            layer.addSublayer(shine)
            reels.append(reel)
            gloss.append(shine)
            reelSpinners.append(TapeSpinner(reel))
        }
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
        layer.addSublayer(resetCap)
        layer.addSublayer(speedKnob)
    }

    // MARK: Finitions

    private var ink: CGColor { state.finish.isLight ? Materials.gray(0.15) : Materials.gray(0.88) }

    /// Métal des bobines : (clair, foncé).
    private var reelMetal: (CGColor, CGColor) {
        switch state.finish {
        case .satin: return (Materials.gray(0.86), Materials.gray(0.55))
        case .walnut: return (Materials.rgb(0.92, 0.84, 0.64), Materials.rgb(0.66, 0.55, 0.34))
        case .aluminium: return (Materials.gray(0.27), Materials.gray(0.09))
        case .ivory: return (Materials.rgb(0.82, 0.24, 0.17), Materials.rgb(0.52, 0.09, 0.07))
        }
    }

    private var meterStyle: TapeVUMeter.Style {
        let red = Materials.rgb(0.78, 0.12, 0.07)
        switch state.finish {
        case .satin:
            return .init(face: (Materials.rgb(0.97, 0.95, 0.87), Materials.rgb(0.86, 0.83, 0.72)),
                         ink: Materials.gray(0.12), red: red, needle: Materials.gray(0.06))
        case .walnut:
            return .init(face: (Materials.rgb(0.99, 0.91, 0.66), Materials.rgb(0.91, 0.76, 0.44)),
                         ink: Materials.gray(0.14), red: red, needle: Materials.gray(0.08))
        case .aluminium:
            return .init(face: (Materials.rgb(0.10, 0.20, 0.34), Materials.rgb(0.04, 0.09, 0.17)),
                         ink: Materials.rgb(0.80, 0.92, 1), red: Materials.rgb(1, 0.40, 0.28),
                         needle: Materials.rgb(1, 1, 0.92))
        case .ivory:
            return .init(face: (Materials.rgb(0.98, 0.97, 0.93), Materials.rgb(0.90, 0.88, 0.80)),
                         ink: Materials.rgb(0.18, 0.12, 0.08), red: red, needle: Materials.rgb(0.6, 0.06, 0.04))
        }
    }

    // MARK: Décor fixe

    private static let plate = CGRect(x: 8, y: 10, width: 484, height: 542)

    override func drawBody(_ ctx: CGContext) {
        let p = Self.plate
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(p, 12))
        ctx.clip()
        Materials.fill(ctx, p, finish: state.finish, seed: 13)
        // Joues : noyer sous la façade métal, métal sombre autour du bois.
        for (i, x) in [p.minX, p.maxX - 11].enumerated() {
            let cheek = CGRect(x: x, y: p.minY, width: 11, height: p.height)
            switch state.finish {
            case .walnut:
                ctx.setFillColor(Materials.gray(0.07))
                ctx.fill(cheek)
            case .satin, .aluminium:
                Materials.fill(ctx, cheek, finish: .walnut, seed: UInt64(31 + i))
            case .ivory:
                ctx.setFillColor(Materials.rgb(0.52, 0.34, 0.21))
                ctx.fill(cheek)
            }
            ctx.setFillColor(Materials.gray(0, 0.45))
            ctx.fill(CGRect(x: i == 0 ? cheek.maxX - 1 : cheek.minX, y: p.minY, width: 1, height: p.height))
            ctx.setFillColor(Materials.gray(1, 0.3))
            ctx.fill(CGRect(x: cheek.minX + 2, y: p.minY, width: 1, height: p.height))
        }
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(p.insetBy(dx: 0.8, dy: 0.8), 11.2))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.65 : 0.2))
        ctx.setLineWidth(1.6)
        ctx.strokePath()

        Materials.text("PLATINE", in: ctx, center: CGPoint(x: 75, y: 537), size: 15, color: ink, font: "Futura-Bold", kern: 3)
        Materials.text(String(localized: "MAGNÉTOPHONE À BANDES  ·  QUART DE POUCE"), in: ctx, center: CGPoint(x: 355, y: 537), size: 9.5,
                       color: ink, font: "DINCondensed-Bold", kern: 1.2)

        // Ombre des bobines sur la façade et broches.
        for c in Self.reelCenters {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 7 * k, height: -11 * k), blur: 14 * k, color: Materials.gray(0, 0.42))
            ctx.setStrokeColor(Materials.gray(0.5, 0.35))
            ctx.setLineWidth(12)
            ctx.strokeEllipse(in: CGRect(x: c.x - 105, y: c.y - 105, width: 210, height: 210))
            ctx.restoreGState()
        }

        // Lumières en arc dans lesquelles courent les galets des bras de tension.
        for side in 0..<2 {
            let slot = CGMutablePath()
            // Course complète, un peu au-delà des deux positions extrêmes.
            let a = Self.armAngle(side: side, tensioned: true), b = Self.armAngle(side: side, tensioned: false)
            slot.addArc(center: Self.armPivots[side], radius: Self.armLength,
                        startAngle: min(a, b) - 0.16, endAngle: max(a, b) + 0.16, clockwise: false)
            ctx.setLineCap(.round)
            for (width, color, dy) in [(5.0, Materials.gray(1, 0.3), -1.0), (5.0, Materials.gray(0.03, 0.92), 0.0)] {
                var t = CGAffineTransform(translationX: 0, y: CGFloat(dy))
                ctx.addPath(slot.copy(using: &t) ?? slot)
                ctx.setStrokeColor(color)
                ctx.setLineWidth(CGFloat(width))
                ctx.strokePath()
            }
        }

        // Platine des têtes, en métal brossé.
        let head = CGMutablePath()
        head.addLines(between: [CGPoint(x: 164, y: 270), CGPoint(x: 336, y: 270), CGPoint(x: 366, y: 172),
                                CGPoint(x: 134, y: 172)])
        head.closeSubpath()
        tapeSlab(ctx, head, top: Materials.gray(0.80), bottom: Materials.gray(0.54), lift: 2.5)
        ctx.saveGState()
        ctx.addPath(head)
        ctx.clip()
        var r = SeededRandom(seed: 3)
        for _ in 0..<500 {
            ctx.setFillColor(Materials.gray(r.next() < 0.5 ? 0.3 : 1, 0.12))
            ctx.fill(CGRect(x: 134 + CGFloat(r.next()) * 200, y: 172 + CGFloat(r.next()) * 98,
                            width: 20 + CGFloat(r.next()) * 60, height: 0.5))
        }
        ctx.restoreGState()
        for p in [CGPoint(x: 172, y: 262), CGPoint(x: 328, y: 262), CGPoint(x: 146, y: 180), CGPoint(x: 351, y: 204)] {
            Materials.screw(ctx, at: p, radius: 3, angle: p.x / 41)
        }
        // Les trois têtes : effacement, enregistrement, lecture. La bande frotte leur face.
        for (i, name) in ["EFF", "ENR", "LEC"].enumerated() {
            let x = 188 + CGFloat(i) * 33
            let block = CGMutablePath()
            block.addLines(between: [CGPoint(x: x - 12, y: 238), CGPoint(x: x + 12, y: 238), CGPoint(x: x + 12, y: 212),
                                     CGPoint(x: x + 6, y: 204), CGPoint(x: x - 6, y: 204), CGPoint(x: x - 12, y: 212)])
            block.closeSubpath()
            tapeSlab(ctx, block, top: Materials.gray(0.97), bottom: Materials.gray(0.42), lift: 2)
            ctx.setFillColor(Materials.rgb(0.72, 0.52, 0.28))
            ctx.fill(CGRect(x: x - 5, y: 205, width: 10, height: 20))
            ctx.setFillColor(Materials.gray(0.08))
            ctx.fill(CGRect(x: x - 0.7, y: 205, width: 1.4, height: 18))
            Materials.text(name, in: ctx, center: CGPoint(x: x, y: 194), size: 8.5, color: Materials.gray(0.12),
                           font: "DINCondensed-Bold")
        }
        Materials.text(String(localized: "3 TÊTES  ·  1 CABESTAN"), in: ctx, center: CGPoint(x: 221, y: 180), size: 8.5,
                       color: Materials.gray(0.15), font: "DINCondensed-Bold", kern: 0.8)

        // Boîtiers des vumètres.
        for m in Self.meters {
            tapeSlab(ctx, Materials.roundedRect(m.insetBy(dx: -5, dy: -5), 7),
                     top: Materials.gray(0.26), bottom: Materials.gray(0.07), lift: 2.5)
        }
        // Compteur.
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
        Materials.text("0", in: ctx, center: CGPoint(x: Self.resetCenter.x, y: 130), size: 8.5, color: ink,
                       font: "DINCondensed-Bold")
        Materials.text(String(localized: "COMPTEUR"), in: ctx, center: CGPoint(x: c.midX, y: 130), size: 8, color: ink,
                       font: "DINCondensed-Bold", kern: 0.8)
        tapeRecess(ctx, CGRect(x: Self.resetCenter.x - 8, y: Self.resetCenter.y - 8, width: 16, height: 16),
                   radius: 8, floor: Materials.gray(0.05))
        // Sélecteur de vitesse.
        let s = Self.speedCenter
        Materials.text("9,5", in: ctx, center: CGPoint(x: s.x - 27, y: s.y + 7), size: 10, color: ink, font: "DINCondensed-Bold")
        Materials.text("19", in: ctx, center: CGPoint(x: s.x + 27, y: s.y + 7), size: 10, color: ink, font: "DINCondensed-Bold")
        Materials.text(String(localized: "VITESSE cm/s"), in: ctx, center: CGPoint(x: s.x, y: s.y - 21), size: 8, color: ink,
                       font: "DINCondensed-Bold", kern: 0.6)

        // Bandeau du clavier.
        tapeRecess(ctx, CGRect(x: 28, y: 18, width: 444, height: 62), radius: 7, floor: Materials.gray(0.05))

        for (i, q) in [CGPoint(x: 29, y: 291), CGPoint(x: 471, y: 291)].enumerated() {
            Materials.screw(ctx, at: q, radius: 4.5, angle: CGFloat(i) * 1.3 + 0.5)
        }
    }

    // MARK: Pièces mobiles

    private func drawFlange(_ ctx: CGContext) {
        let R = Self.flangeRadius, metal = reelMetal
        let flange = CGMutablePath()
        flange.addEllipse(in: CGRect(x: -R, y: -R, width: R * 2, height: R * 2))
        // Trois grandes ouvertures, entre trois branches.
        var windows: [CGPath] = []
        for i in 0..<3 {
            let base = CGFloat(i) * 2 * .pi / 3 + .pi / 2
            let w = CGMutablePath()
            let outer: CGFloat = 98, inner: CGFloat = 46
            w.addArc(center: .zero, radius: outer, startAngle: base + 0.24, endAngle: base + 1.854, clockwise: false)
            w.addArc(center: .zero, radius: inner, startAngle: base + 1.66, endAngle: base + 0.434, clockwise: true)
            w.closeSubpath()
            windows.append(w)
            flange.addPath(w)
        }
        ctx.saveGState()
        ctx.addPath(flange)
        ctx.clip(using: .evenOdd)
        ctx.drawRadialGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                          colors: [metal.0, metal.1, metal.0, metal.1] as CFArray,
                                          locations: [0, 0.45, 0.82, 1])!,
                               startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: R, options: [])
        for r in stride(from: 50.0 as CGFloat, to: R, by: 2.6) {   // traces de tournage
            ctx.setStrokeColor(Materials.gray(1, 0.09))
            ctx.setLineWidth(0.5)
            ctx.strokeEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        }
        ctx.restoreGState()
        for w in windows {   // tranche des ouvertures
            ctx.addPath(w)
            ctx.setStrokeColor(Materials.gray(1, 0.5))
            ctx.setLineWidth(2)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            ctx.addPath(w)
            ctx.setStrokeColor(Materials.gray(0, 0.45))
            ctx.setLineWidth(0.7)
            ctx.strokePath()
        }
        ctx.setStrokeColor(Materials.gray(0, 0.4))
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: CGRect(x: -R + 0.5, y: -R + 0.5, width: R * 2 - 1, height: R * 2 - 1))
        ctx.setStrokeColor(Materials.gray(1, 0.45))
        ctx.strokeEllipse(in: CGRect(x: -R + 2, y: -R + 2, width: R * 2 - 4, height: R * 2 - 4))
        // Étiquette collée sur une branche.
        ctx.saveGState()
        ctx.rotate(by: .pi / 2)
        let sticker = CGRect(x: 50, y: -10, width: 42, height: 20)
        ctx.addPath(Materials.roundedRect(sticker, 2))
        ctx.setFillColor(Materials.rgb(0.94, 0.91, 0.82))
        ctx.fillPath()
        Materials.text("PLATINE", in: ctx, center: CGPoint(x: sticker.midX, y: 3.5), size: 8,
                       color: Materials.gray(0.12), font: "Futura-Bold")
        Materials.text("540 m", in: ctx, center: CGPoint(x: sticker.midX, y: -5), size: 7,
                       color: Materials.rgb(0.6, 0.1, 0.05), font: "DINCondensed-Bold")
        ctx.restoreGState()
        drawHub(ctx)
    }

    /// Verrou de bobine à trois ergots.
    private func drawHub(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 0), blur: 5 * k, color: Materials.gray(0, 0.6))
        ctx.setFillColor(Materials.gray(0.16))
        ctx.fillEllipse(in: CGRect(x: -27, y: -27, width: 54, height: 54))
        ctx.restoreGState()
        ctx.setStrokeColor(Materials.gray(0.6))
        ctx.setLineWidth(1.2)
        ctx.strokeEllipse(in: CGRect(x: -26, y: -26, width: 52, height: 52))
        for i in 0..<3 {
            ctx.saveGState()
            ctx.rotate(by: CGFloat(i) * 2 * .pi / 3 - .pi / 6)
            ctx.addPath(Materials.roundedRect(CGRect(x: 5, y: -5, width: 19, height: 10), 3))
            ctx.setFillColor(Materials.gray(0.78))
            ctx.fillPath()
            ctx.setFillColor(Materials.gray(0.25))
            ctx.fillEllipse(in: CGRect(x: 16.5, y: -2.5, width: 5, height: 5))
            ctx.restoreGState()
        }
        ctx.setFillColor(Materials.gray(0.9))
        ctx.fillEllipse(in: CGRect(x: -9, y: -9, width: 18, height: 18))
        ctx.setFillColor(Materials.gray(0.55))
        ctx.fillEllipse(in: CGRect(x: -5.5, y: -5.5, width: 11, height: 11))
        ctx.setFillColor(Materials.gray(0.12))
        ctx.fill(CGRect(x: -5, y: -1.1, width: 10, height: 2.2))
    }

    private func drawRoller(_ ctx: CGContext, radius r: CGFloat) {
        ctx.setFillColor(Materials.gray(0.35))
        ctx.fillEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        ctx.setStrokeColor(Materials.gray(0.95))
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: CGRect(x: -r + 1.5, y: -r + 1.5, width: r * 2 - 3, height: r * 2 - 3))
        ctx.setFillColor(Materials.gray(0.82))
        ctx.fillEllipse(in: CGRect(x: -r * 0.55, y: -r * 0.55, width: r * 1.1, height: r * 1.1))
        ctx.setFillColor(Materials.gray(0.15))
        ctx.fillEllipse(in: CGRect(x: -1.8, y: -1.8, width: 3.6, height: 3.6))
        for a in [0.0, .pi] as [CGFloat] {   // perçages, qui montrent la rotation
            ctx.fillEllipse(in: CGRect(x: cos(a) * r * 0.36 - 1, y: sin(a) * r * 0.36 - 1, width: 2, height: 2))
        }
    }

    /// Calque carré centré sur un point, dessiné autour de l'origine.
    private func round(_ layer: CALayer, at c: CGPoint, radius r: CGFloat, draw: (CGContext) -> Void) {
        tapePlace(layer, CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) { ctx in
            ctx.translateBy(x: c.x, y: c.y)
            draw(ctx)
        }
    }

    private func dropShadow(_ layer: CALayer, radius: CGFloat, offset: CGFloat) {
        layer.shadowColor = Materials.gray(0)
        layer.shadowOpacity = 0.5
        layer.shadowRadius = radius * k
        layer.shadowOffset = CGSize(width: offset * 0.6 * k, height: -offset * k)
    }

    override func layoutParts() {
        body.shadowPath = Materials.roundedRect(scaled(Self.plate), 12 * k)
        for (i, c) in Self.reelCenters.enumerated() {
            round(packs[i], at: c, radius: Self.packRadius) {
                TapeKit.drawPack($0, center: .zero, radius: Self.packRadius)
            }
            round(reels[i], at: c, radius: Self.flangeRadius) { self.drawFlange($0) }
            // Reflet fixe sur la jante : la lumière ne tourne pas avec la bobine.
            round(gloss[i], at: c, radius: Self.flangeRadius) { ctx in
                let ring = CGMutablePath()
                for r in [Self.flangeRadius, 98] { ring.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)) }
                ctx.addPath(ring)
                ctx.clip(using: .evenOdd)
                Materials.linear(ctx, [Materials.gray(1, 0.5), Materials.gray(1, 0), Materials.gray(0, 0), Materials.gray(0, 0.35)],
                                 [0, 0.42, 0.6, 1], from: CGPoint(x: -80, y: 80), to: CGPoint(x: 80, y: -80))
            }
        }
        tape.lineWidth = 3.4 * k
        tapeShine.lineWidth = 0.9 * k
        layoutTransport()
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
        let rc = Self.resetCenter
        round(resetCap, at: rc, radius: 7) {
            Materials.radial($0, [Materials.gray(0.97), Materials.gray(0.62), Materials.gray(0.4)], [0, 0.6, 1],
                             center: .zero, radius: 6.6)
        }
        dropShadow(speedKnob, radius: 3, offset: 3)
        round(speedKnob, at: Self.speedCenter, radius: 15) { ctx in
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: -14, y: -14, width: 28, height: 28))
            ctx.clip()
            Materials.linear(ctx, [Materials.gray(0.35), Materials.gray(0.08)], [0, 1], from: CGPoint(x: -10, y: 14),
                             to: CGPoint(x: 10, y: -14))
            ctx.restoreGState()
            ctx.setStrokeColor(Materials.gray(1, 0.35))
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: CGRect(x: -13.5, y: -13.5, width: 27, height: 27))
            ctx.addPath(Materials.roundedRect(CGRect(x: -4, y: -13, width: 8, height: 26), 3))
            ctx.setFillColor(Materials.gray(0.2))
            ctx.fillPath()
            ctx.setFillColor(Materials.gray(0.95))
            ctx.fill(CGRect(x: -1, y: 3, width: 2, height: 9))
        }
    }

    private func layoutTransport() {
        let length = Self.armLength, R = Self.tensionRadius
        for (i, arm) in arms.enumerated() {
            // Le bras est dessiné horizontal, puis tourné autour de son pivot.
            let pivot = Self.armPivots[i]
            arm.anchorPoint = CGPoint(x: 10 / (length + 20), y: 0.5)
            dropShadow(arm, radius: 3, offset: 4)
            tapePlace(arm, CGRect(x: pivot.x - 10, y: pivot.y - 10, width: length + 20, height: 20)) { ctx in
                let bar = CGRect(x: pivot.x, y: pivot.y - 4.5, width: length, height: 9)
                self.tapeSlab(ctx, Materials.roundedRect(bar, 4.5), top: Materials.gray(0.9), bottom: Materials.gray(0.45), lift: 0)
                ctx.setFillColor(Materials.gray(0.14))
                ctx.fillEllipse(in: CGRect(x: pivot.x - 9, y: pivot.y - 9, width: 18, height: 18))
                Materials.screw(ctx, at: pivot, radius: 4.5, angle: 0.6)
            }
            round(rollers[i], at: Self.tensionRoller(side: i, angle: Self.armAngle(side: i, tensioned: true)), radius: R) {
                self.drawRoller($0, radius: R)
            }
            dropShadow(rollers[i], radius: 3, offset: 4)
        }
        for (i, cap) in guideCaps.enumerated() {
            round(cap, at: Self.guides[i], radius: Self.guideRadius) { self.drawRoller($0, radius: Self.guideRadius) }
            dropShadow(cap, radius: 2, offset: 3)
        }
        round(capstanShaft, at: Self.capstan, radius: 5) { ctx in
            Materials.radial(ctx, [Materials.gray(1), Materials.gray(0.7), Materials.gray(0.3)], [0, 0.5, 1],
                             center: .zero, radius: 4.6)
        }
        dropShadow(capstanShaft, radius: 2, offset: 3)

        // Galet presseur et son levier, qui pivotent ensemble.
        let q = Self.pinchPivot, home = Self.pinchHome
        let box = CGRect(x: home.x - 19, y: home.y - 19, width: q.x - home.x + 30, height: 38)
        pinch.anchorPoint = CGPoint(x: (q.x - box.minX) / box.width, y: (q.y - box.minY) / box.height)
        dropShadow(pinch, radius: 3, offset: 4)
        tapePlace(pinch, box) { ctx in
            ctx.setLineCap(.round)
            ctx.setStrokeColor(Materials.gray(0.42))
            ctx.setLineWidth(10)
            ctx.strokeLineSegments(between: [q, home])
            ctx.setStrokeColor(Materials.gray(0.78))
            ctx.setLineWidth(6)
            ctx.strokeLineSegments(between: [q, home])
            Materials.screw(ctx, at: q, radius: 6, angle: 2.2)
        }
        pinchWheel.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        round(pinchWheel, at: home, radius: 17) { ctx in
            ctx.setFillColor(Materials.gray(0.07))
            ctx.fillEllipse(in: CGRect(x: -17, y: -17, width: 34, height: 34))
            ctx.setStrokeColor(Materials.gray(0.32))
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: CGRect(x: -13, y: -13, width: 26, height: 26))
            self.drawRoller(ctx, radius: 7)
        }
        pinchWheel.position = CGPoint(x: (home.x - box.minX) * k, y: (home.y - box.minY) * k)

        // Capot des têtes : il coiffe le haut des têtes et laisse voir la bande passer.
        tapePlace(cover, CGRect(x: 166, y: 222, width: 120, height: 50)) { ctx in
            let hood = CGMutablePath()
            hood.addLines(between: [CGPoint(x: 171, y: 229), CGPoint(x: 280, y: 229), CGPoint(x: 280, y: 252),
                                    CGPoint(x: 268, y: 265), CGPoint(x: 183, y: 265), CGPoint(x: 171, y: 252)])
            hood.closeSubpath()
            self.tapeSlab(ctx, hood, top: Materials.gray(0.28), bottom: Materials.gray(0.09), lift: 4)
            ctx.setFillColor(Materials.gray(0.85))
            ctx.fill(CGRect(x: 175, y: 234, width: 101, height: 1.5))
            for i in 0..<5 {
                ctx.setFillColor(Materials.gray(0, 0.65))
                ctx.fill(CGRect(x: 196, y: 241 + CGFloat(i) * 4, width: 59, height: 1.8))
                ctx.setFillColor(Materials.gray(1, 0.18))
                ctx.fill(CGRect(x: 196, y: 240 + CGFloat(i) * 4, width: 59, height: 0.8))
            }
        }
        applyTape()
        applyPinch(animated: false)
    }

    private func layoutKeys() {
        let symbols = ["◀◀", "■", "▶", "❚❚", "▶▶"]
        let labels = [String(localized: "RETOUR"), String(localized: "ARRÊT"), String(localized: "LECTURE"), String(localized: "PAUSE"), String(localized: "AVANCE")]
        let lamps: [CGColor?] = [nil, nil, Materials.rgb(0.25, 0.95, 0.4), Materials.rgb(1, 0.68, 0.15), nil]
        let finish = state.finish
        keyImages = (0..<keys.count).map { i in
            let r = Self.keyRect(i)
            let bounds = scaled(r.insetBy(dx: -5, dy: -7))
            func render(_ down: Bool) -> CGImage? {
                Materials.image(bounds.size, scale: scale) { ctx in
                    ctx.scaleBy(x: k, y: k)
                    ctx.translateBy(x: -r.minX + 5, y: -r.minY + 7)
                    Self.drawButton(ctx, r, finish: finish, symbol: symbols[i], label: labels[i], lamp: lamps[i], down: down)
                }
            }
            keys[i].frame = bounds
            return (render(false), render(true))
        }
        keyDown = Array(repeating: nil, count: keys.count)
        applyKeys()
    }

    /// Gros poussoir de studio : collerette, capuchon bombé et voyant.
    private static func drawButton(_ ctx: CGContext, _ r: CGRect, finish: DeviceFinish, symbol: String, label: String,
                                   lamp: CGColor?, down: Bool) {
        let dark = finish == .satin || finish == .ivory
        let top = dark ? Materials.gray(finish == .satin ? 0.30 : 0.24) : Materials.gray(0.94)
        let bottom = dark ? Materials.gray(0.11) : Materials.gray(0.66)
        let ink = dark ? Materials.gray(0.92) : Materials.gray(0.1)
        let cap = r.insetBy(dx: 2, dy: 2).offsetBy(dx: 0, dy: down ? -1 : 1.5)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1, height: down ? -1 : -5), blur: down ? 2 : 6, color: Materials.gray(0, 0.75))
        ctx.addPath(Materials.roundedRect(cap, 6))
        ctx.setFillColor(bottom)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(cap, 6))
        ctx.clip()
        Materials.linear(ctx, down ? [bottom, top] : [top, bottom], [0, 1],
                         from: CGPoint(x: cap.midX, y: cap.maxY), to: CGPoint(x: cap.midX, y: cap.minY))
        if down { ctx.setFillColor(Materials.gray(0, 0.18)); ctx.fill(cap) }
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(cap.insetBy(dx: 0.7, dy: 0.7), 5.4))
        ctx.setStrokeColor(Materials.gray(1, down ? 0.15 : 0.45))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        Materials.text(symbol, in: ctx, center: CGPoint(x: cap.midX, y: cap.midY + 2), size: 15, weight: .bold, color: ink)
        Materials.text(label, in: ctx, center: CGPoint(x: cap.midX, y: cap.minY + 10), size: 9, color: ink,
                       font: "DINCondensed-Bold", kern: 0.8)
        if let lamp {
            let slot = CGRect(x: cap.midX - 13, y: cap.maxY - 8, width: 26, height: 4)
            ctx.saveGState()
            if down { ctx.setShadow(offset: .zero, blur: 7, color: lamp) }
            ctx.addPath(Materials.roundedRect(slot, 2))
            ctx.setFillColor(down ? lamp : (lamp.copy(alpha: 0.22) ?? lamp))
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    // MARK: État

    private var shownProgress: Double { min(max(scrub ?? state.progress, 0), 1) }
    private var shownPosition: Double { scrub.map { $0 * state.duration } ?? state.position }
    var counterValue: [Int] { TapeKit.counterDigits(position: shownPosition, zero: counterZero) }

    /// Bande tendue : en lecture ou en pause ; détendue à l'arrêt.
    private var tensioned: Bool { !stopped && (state.playing || (!state.title.isEmpty && state.progress > 0)) }

    private var radii: (CGFloat, CGFloat) {
        let p = shownProgress
        return (TapeKit.packRadius(share: 1 - p, inner: Self.hubRadius, outer: Self.packRadius),
                TapeKit.packRadius(share: p, inner: Self.hubRadius, outer: Self.packRadius))
    }

    override func refresh() {
        if state.title != lastTitle { lastTitle = state.title; counterZero = 0; scrub = nil }
        if state.playing && !wasPlaying { stopped = false }
        wasPlaying = state.playing
        applyTape()
        applySpin()
        applyPinch(animated: true)
        applyCounter()
        applyKeys()
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2)
        speedKnob.setAffineTransform(CGAffineTransform(rotationAngle: slow ? 0.75 : -0.75))
        resetCap.setAffineTransform(held == .reset ? CGAffineTransform(scaleX: 0.84, y: 0.84) : .identity)
        CATransaction.commit()
    }

    private func applyTape() {
        let (l, r) = radii
        let wave = CGFloat(sin(wobble * 5.1)) * 0.035 + CGFloat(sin(wobble * 2.3)) * 0.03
        let moving = state.playing && !stopped && !Motion.reduced
        let left = Self.armAngle(side: 0, tensioned: tensioned, wobble: moving ? wave : 0)
        let right = Self.armAngle(side: 1, tensioned: tensioned, wobble: moving ? -wave * 0.7 : 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, radius) in [l, r].enumerated() {
            packs[i].setAffineTransform(CGAffineTransform(scaleX: radius / Self.packRadius, y: radius / Self.packRadius))
            let angle = i == 0 ? left : right
            arms[i].setAffineTransform(CGAffineTransform(rotationAngle: angle))
            rollers[i].position = scaled(Self.tensionRoller(side: i, angle: angle))
        }
        var t = CGAffineTransform(scaleX: k, y: k)
        let path = Self.tapePath(leftRadius: l, rightRadius: r, leftArm: left, rightArm: right).copy(using: &t)
        tape.path = path
        tapeShine.path = path
        CATransaction.commit()
    }

    private func applySpin() {
        let (l, r) = radii
        let turning = state.playing && !stopped && scrub == nil
        let factor = slow ? 2.0 : 1.0
        // Vitesse linéaire constante : la petite galette tourne vite, la grande lentement.
        for (i, radius) in [l, r].enumerated() {
            reelSpinners[i].set(period: Double(radius) / 24 * factor, running: turning)
        }
        for (i, spinner) in rollerSpinners.enumerated() {
            spinner.set(period: (i == rollerSpinners.count - 1 ? 0.75 : 0.5) * factor, running: turning)
        }
    }

    private func applyPinch(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated || Motion.reduced)
        CATransaction.setAnimationDuration(0.18)
        pinch.setAffineTransform(CGAffineTransform(rotationAngle: pinchEngaged ? 0 : 0.34))
        CATransaction.commit()
    }

    var pinchEngaged: Bool { state.playing && !stopped }

    private func applyCounter() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (d, n) in zip(digits, counterValue) { d.string = String(n) }
        CATransaction.commit()
    }

    func isDown(_ control: Control) -> Bool {
        if held == control { return true }
        switch control {
        case .play: return !stopped && tensioned
        case .pause: return !stopped && tensioned && !state.playing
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

    override func tick() {
        let playing = state.playing && !stopped
        let level = playing ? AudioLevelMonitor.shared.sample().level : 0
        meterViews[0].drive(TapeKit.needleFraction(level: level))
        meterViews[1].drive(TapeKit.needleFraction(level: level * 0.93))
        if playing, !Motion.reduced, scrub == nil {
            wobble += 0.05
            applyTape()
        }
    }

    override func setRunning(_ running: Bool) {}

    // MARK: Gestes

    func press(_ control: Control) {
        switch control {
        case .play:
            held = nil
            stopped = false
            if !state.playing { onAction?(.playPause) }
        case .pause:
            guard !state.title.isEmpty else { held = control; break }
            stopped = false
            onAction?(.playPause)
        case .stop:
            held = control
            stopped = true
            if state.playing { onAction?(.playPause) }
        case .rewind:
            held = control
            onAction?(.previous)
        case .forward:
            held = control
            onAction?(.next)
        case .reset:
            held = control
            counterZero = shownPosition
        case .speed:
            slow.toggle()
            UserDefaults.standard.set(slow, forKey: "reel.slow")
        }
        refresh()
    }

    func release() {
        held = nil
        refresh()
    }

    private func reel(at p: CGPoint) -> Int? {
        Self.reelCenters.firstIndex { hypot(p.x - $0.x, p.y - $0.y) <= Self.flangeRadius }
    }

    override func beginDrag(at point: CGPoint) -> Bool {
        if let hit = controls.first(where: { $0.1.contains(point) })?.0 {
            UISound.play(.click)
            press(hit)
            return true
        }
        guard state.duration > 0, let i = reel(at: point) else { return false }
        dragReel = i
        dragAngle = atan2(point.y - Self.reelCenters[i].y, point.x - Self.reelCenters[i].x)
        scrub = shownProgress
        applySpin()
        return true
    }

    override func drag(to point: CGPoint) {
        guard let from = scrub else { return }
        let c = Self.reelCenters[dragReel]
        let angle = atan2(point.y - c.y, point.x - c.x)
        var delta = angle - dragAngle
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        dragAngle = angle
        // Sens direct : la bande passe à droite, on avance dans le morceau.
        scrub = min(max(from + Double(delta / (2 * .pi)) * Self.secondsPerTurn / state.duration, 0), 1)
        let (l, r) = radii
        reelSpinners[dragReel].nudge(by: delta)
        reelSpinners[1 - dragReel].nudge(by: delta * (dragReel == 0 ? l / r : r / l))
        applyTape()
        applyCounter()
    }

    override func endDrag(at point: CGPoint) {
        if let target = scrub {
            seek(target)
            // La nouvelle position arrive avec la prochaine mise à jour du lecteur.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.scrub = nil
                self?.refresh()
            }
        }
        release()
    }

    override func scroll(by delta: CGFloat, at point: CGPoint) -> Bool {
        guard state.duration > 0, reel(at: point) != nil else { return false }
        let target = min(max(shownProgress + Double(delta) * 0.6 / state.duration, 0), 1)
        scrub = target
        applySpin()
        for spinner in reelSpinners { spinner.nudge(by: delta * 0.12) }
        applyTape()
        applyCounter()
        scrollWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.seek(target)
            self.scrub = nil
            self.refresh()
        }
        scrollWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        return true
    }
}
