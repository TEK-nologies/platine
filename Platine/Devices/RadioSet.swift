import AppKit
import SwiftUI

/// Poste de radio de salon : poignée de cuir, antenne télescopique, haut-parleur, œil magique,
/// cadran de verre rétroéclairé, deux molettes crantées et trois touches de piano.
final class RadioSetView: DeckView {
    override class var design: CGSize { CGSize(width: 500, height: 380) }

    // MARK: - Géométrie (coordonnées de la grille)

    enum Layout {
        static let cabinet = CGRect(x: 14, y: 24, width: 472, height: 296)
        static let grille = CGRect(x: 36, y: 200, width: 342, height: 102)
        static let eyePanel = CGRect(x: 390, y: 200, width: 74, height: 102)
        static let eye = CGPoint(x: 427, y: 257)
        static let dial = CGRect(x: 34, y: 109, width: 432, height: 79)
        static let scaleStart: CGFloat = 62
        static let scaleEnd: CGFloat = 438
        static let volume = CGPoint(x: 80, y: 67)
        static let tuning = CGPoint(x: 420, y: 67)
        static let knobRadius: CGFloat = 27
        static let keys: [CGRect] = (0..<3).map { CGRect(x: 151 + CGFloat($0) * 67, y: 45, width: 64, height: 43) }
        static let titleBox = CGRect(x: 70, y: 139, width: 360, height: 20)
    }

    /// Position de l'aiguille sur le cadran pour une fraction du morceau.
    static func needleX(_ fraction: Double) -> CGFloat {
        Layout.scaleStart + CGFloat(min(max(fraction, 0), 1)) * (Layout.scaleEnd - Layout.scaleStart)
    }

    static func fraction(atX x: CGFloat) -> Double {
        Double(min(max((x - Layout.scaleStart) / (Layout.scaleEnd - Layout.scaleStart), 0), 1))
    }

    /// Variation d'angle (radians, positive dans le sens des aiguilles d'une montre) entre deux points
    /// autour d'une molette, sans saut au passage de ±180°.
    static func clockwiseDelta(from a: CGPoint, to b: CGPoint, around c: CGPoint) -> CGFloat {
        var d = atan2(a.y - c.y, a.x - c.x) - atan2(b.y - c.y, b.x - c.x)
        while d > .pi { d -= 2 * .pi }
        while d < -.pi { d += 2 * .pi }
        return d
    }

    override var buttons: [(Action, CGRect)] {
        [(.previous, Layout.keys[0]), (.playPause, Layout.keys[1]), (.next, Layout.keys[2])]
    }

    // MARK: - Calques

    private let scaleLayer = CALayer()
    private let titleClip = CALayer()
    private let titleText = CALayer()
    private let needle = CALayer()
    private let glass = CALayer()
    private let eyeFace = CALayer()
    private let eyeShadow = CAShapeLayer()
    private let eyeCap = CALayer()
    private let knobs = [CALayer(), CALayer()]      // volume, recherche
    private let knobGloss = [CALayer(), CALayer()]
    private let keyLayers = [CALayer(), CALayer(), CALayer()]

    private var scaleKey = ""
    private var titleKey = ""
    private var keysKey = ""
    private var volumeLevel: Float = 0.5
    private var eyeLevel: CGFloat = 0
    private var ticks = 0

    private enum Grab { case dial, tuning(CGPoint), volume(CGPoint) }
    private var grab: Grab?
    /// Fraction visée pendant un geste (l'aiguille la montre avant que le lecteur ne suive).
    private var aim: Double?
    private var seekWork: DispatchWorkItem?

    /// Instant de la dernière mise à jour du lecteur : entre deux, la position est estimée.
    private var stamp = Date()

    private var liveProgress: Double {
        guard state.duration > 0 else { return 0 }
        let elapsed = state.playing ? Date().timeIntervalSince(stamp) : 0
        return min(max(state.progress + elapsed / state.duration, 0), 1)
    }

    override func buildLayers() {
        titleClip.masksToBounds = true
        titleClip.addSublayer(titleText)
        eyeShadow.fillColor = Materials.rgb(0.015, 0.09, 0.04, 0.9)
        [scaleLayer, needle, titleClip, glass, eyeFace, eyeShadow, eyeCap].forEach { body.addSublayer($0) }
        knobs.forEach { body.addSublayer($0) }
        knobGloss.forEach { body.addSublayer($0) }
        keyLayers.forEach { body.addSublayer($0) }
    }

    // MARK: - Matières par finition

    private struct Look {
        var glassTop: CGColor, glassBottom: CGColor, ink: CGColor, accent: CGColor, needle: CGColor
    }

    private var look: Look {
        switch state.finish {
        case .walnut:       // verre ambré
            return Look(glassTop: Materials.rgb(0.99, 0.80, 0.42), glassBottom: Materials.rgb(0.80, 0.49, 0.16),
                        ink: Materials.rgb(0.22, 0.10, 0.03), accent: Materials.rgb(0.55, 0.10, 0.04),
                        needle: Materials.rgb(0.78, 0.05, 0.03))
        case .satin:        // verre noir, sérigraphie dorée
            return Look(glassTop: Materials.rgb(0.13, 0.10, 0.07), glassBottom: Materials.rgb(0.05, 0.04, 0.03),
                        ink: Materials.rgb(0.98, 0.80, 0.45), accent: Materials.rgb(1, 0.93, 0.74),
                        needle: Materials.rgb(1.0, 0.22, 0.14))
        case .aluminium:    // verre vert d'eau, froid
            return Look(glassTop: Materials.rgb(0.78, 0.95, 0.91), glassBottom: Materials.rgb(0.40, 0.68, 0.66),
                        ink: Materials.rgb(0.03, 0.16, 0.18), accent: Materials.rgb(0.02, 0.30, 0.34),
                        needle: Materials.rgb(0.90, 0.25, 0.02))
        case .ivory:        // verre crème
            return Look(glassTop: Materials.rgb(1.0, 0.97, 0.86), glassBottom: Materials.rgb(0.90, 0.82, 0.62),
                        ink: Materials.rgb(0.16, 0.20, 0.22), accent: Materials.rgb(0.62, 0.16, 0.10),
                        needle: Materials.rgb(0.80, 0.08, 0.05))
        }
    }

    // MARK: - Décor fixe

    private func cabinetPath(_ r: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + bottom, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: bottom)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: top)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: top)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: bottom)
        p.closeSubpath()
        return p
    }

    override func drawBody(_ ctx: CGContext) {
        drawAntenna(ctx)
        drawHandle(ctx)
        drawFeet(ctx)
        drawCabinet(ctx)
        drawGrille(ctx)
        drawEyePanel(ctx)
        drawDialFrame(ctx)
        drawKeyBed(ctx)
        for c in [Layout.volume, Layout.tuning] { drawKnobSeat(ctx, c) }
        label(ctx, "VOLUME", at: CGPoint(x: Layout.volume.x, y: 33))
        label(ctx, "RECHERCHE", at: CGPoint(x: Layout.tuning.x, y: 33))
    }

    private var engraving: CGColor {
        state.finish.isLight ? Materials.gray(0.08) : Materials.rgb(0.93, 0.84, 0.62, 0.9)
    }

    private func label(_ ctx: CGContext, _ s: String, at p: CGPoint) {
        Materials.text(s, in: ctx, center: p, size: 7.5, weight: .semibold, color: engraving, font: "Futura-Medium", kern: 1.6)
    }

    private func drawAntenna(_ ctx: CGContext) {
        let base = CGPoint(x: 446, y: 316), tip = CGPoint(x: 492, y: 374)
        ctx.saveGState()
        ctx.setLineCap(.round)
        // Trois brins emboîtés, de plus en plus fins.
        for (i, width) in [5.0, 3.6, 2.4].enumerated() {
            let a = CGFloat(i) / 3, b = CGFloat(i + 1) / 3
            let p = CGPoint(x: base.x + (tip.x - base.x) * a, y: base.y + (tip.y - base.y) * a)
            let q = CGPoint(x: base.x + (tip.x - base.x) * b, y: base.y + (tip.y - base.y) * b)
            ctx.setStrokeColor(Materials.gray(0.34))
            ctx.setLineWidth(CGFloat(width))
            ctx.strokeLineSegments(between: [p, q])
            ctx.setStrokeColor(Materials.gray(0.92))
            ctx.setLineWidth(CGFloat(width) * 0.34)
            ctx.strokeLineSegments(between: [CGPoint(x: p.x - 0.8, y: p.y + 0.6), CGPoint(x: q.x - 0.8, y: q.y + 0.6)])
            ctx.setStrokeColor(Materials.gray(0.7))
            ctx.setLineWidth(CGFloat(width) + 1.4)
            ctx.strokeLineSegments(between: [q, CGPoint(x: q.x - 1.6, y: q.y - 2)])
        }
        ctx.setFillColor(Materials.gray(0.78))
        ctx.fillEllipse(in: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7))
        ctx.restoreGState()
        metalDisc(ctx, at: CGPoint(x: base.x, y: base.y + 1), radius: 7)
    }

    private func drawHandle(_ ctx: CGContext) {
        let leather: CGColor, stitch: CGColor
        switch state.finish {
        case .walnut: (leather, stitch) = (Materials.rgb(0.33, 0.17, 0.08), Materials.rgb(0.88, 0.70, 0.46))
        case .satin: (leather, stitch) = (Materials.gray(0.09), Materials.gray(0.62))
        case .aluminium: (leather, stitch) = (Materials.gray(0.16), Materials.gray(0.75))
        case .ivory: (leather, stitch) = (Materials.rgb(0.55, 0.30, 0.16), Materials.rgb(0.97, 0.90, 0.76))
        }
        let strap = CGMutablePath()
        strap.move(to: CGPoint(x: 160, y: 322))
        strap.addCurve(to: CGPoint(x: 340, y: 322), control1: CGPoint(x: 178, y: 366), control2: CGPoint(x: 322, y: 366))
        ctx.saveGState()
        ctx.setLineCap(.butt)
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 5, color: Materials.gray(0, 0.4))
        ctx.addPath(strap)
        ctx.setStrokeColor(leather)
        ctx.setLineWidth(15)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.translateBy(x: 0, y: 3.5)
        ctx.addPath(strap)
        ctx.setStrokeColor(Materials.gray(1, 0.16))
        ctx.setLineWidth(4)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.setLineWidth(0.8)
        ctx.setStrokeColor(stitch)
        for dy: CGFloat in [-4.6, 4.6] {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: dy)
            ctx.addPath(strap)
            ctx.strokePath()
            ctx.restoreGState()
        }
        ctx.setLineDash(phase: 0, lengths: [])
        // Chapes métalliques rivetées.
        for x: CGFloat in [160, 340] {
            let clasp = CGRect(x: x - 13, y: 315, width: 26, height: 14)
            metalBar(ctx, clasp, radius: 4)
            Materials.screw(ctx, at: CGPoint(x: x, y: 323.5), radius: 2.6, angle: x > 200 ? 0.7 : 2.1)
        }
    }

    private func drawFeet(_ ctx: CGContext) {
        for x: CGFloat in [52, 408] {
            let foot = CGMutablePath()
            foot.move(to: CGPoint(x: x, y: 28))
            foot.addLine(to: CGPoint(x: x + 40, y: 28))
            foot.addLine(to: CGPoint(x: x + 34, y: 11))
            foot.addLine(to: CGPoint(x: x + 6, y: 11))
            foot.closeSubpath()
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 4, color: Materials.gray(0, 0.5))
            ctx.addPath(foot)
            ctx.setFillColor(Materials.gray(0.08))
            ctx.fillPath()
            ctx.restoreGState()
            ctx.setFillColor(Materials.gray(1, 0.16))
            ctx.fill(CGRect(x: x + 7, y: 14, width: 26, height: 1.2))
        }
    }

    private func drawCabinet(_ ctx: CGContext) {
        let r = Layout.cabinet
        let shape = cabinetPath(r, top: 46, bottom: 16)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 9, color: Materials.gray(0, 0.45))
        ctx.addPath(shape)
        ctx.setFillColor(Materials.gray(0.1))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        Materials.fill(ctx, r, finish: state.finish, seed: 31)
        // Épaisseur : dessus éclairé, flancs et dessous qui fuient dans l'ombre.
        Materials.linear(ctx, [Materials.gray(1, state.finish == .satin ? 0.22 : 0.30), Materials.gray(1, 0)], [0, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.maxY - 22))
        Materials.linear(ctx, [Materials.gray(0, 0.45), Materials.gray(0, 0)], [0, 1],
                         from: CGPoint(x: r.midX, y: r.minY), to: CGPoint(x: r.midX, y: r.minY + 20))
        for (from, to) in [(r.minX, r.minX + 18), (r.maxX, r.maxX - 22)] {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: min(from, to), y: r.minY, width: abs(to - from), height: r.height))
            Materials.linear(ctx, [Materials.gray(0, from > 100 ? 0.42 : 0.22), Materials.gray(0, 0)], [0, 1],
                             from: CGPoint(x: from, y: r.midY), to: CGPoint(x: to, y: r.midY))
            ctx.restoreGState()
        }
        if state.finish == .satin {     // bakélite : un reflet net en travers du dessus
            ctx.addPath(cabinetPath(r.insetBy(dx: 9, dy: 9), top: 38, bottom: 9))
            ctx.setStrokeColor(Materials.gray(1, 0.13))
            ctx.setLineWidth(2)
            ctx.strokePath()
        }
        ctx.restoreGState()
        ctx.addPath(cabinetPath(r.insetBy(dx: 0.8, dy: 0.8), top: 45, bottom: 15))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.6 : 0.2))
        ctx.setLineWidth(1.4)
        ctx.strokePath()
    }

    private var grilleShape: CGPath { cabinetPath(Layout.grille, top: 26, bottom: 8) }

    private func drawGrille(_ ctx: CGContext) {
        let r = Layout.grille
        recess(ctx, cabinetPath(r.insetBy(dx: -5, dy: -5), top: 31, bottom: 12))
        ctx.saveGState()
        ctx.addPath(grilleShape)
        ctx.clip()
        if state.finish == .aluminium {
            // Tôle perforée : trous en quinconce, lèvre éclairée en bas de chaque trou.
            Materials.linear(ctx, [Materials.gray(0.78), Materials.gray(0.55)], [0, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
            var row = 0
            var y = r.minY + 4
            while y < r.maxY {
                var x = r.minX + 4 + (row % 2 == 0 ? 0 : 3.5)
                while x < r.maxX {
                    ctx.setFillColor(Materials.gray(0.95, 0.8))
                    ctx.fillEllipse(in: CGRect(x: x - 2.1, y: y - 2.9, width: 4.2, height: 4.2))
                    ctx.setFillColor(Materials.gray(0.07))
                    ctx.fillEllipse(in: CGRect(x: x - 2.1, y: y - 2.1, width: 4.2, height: 4.2))
                    x += 7
                }
                y += 6.1
                row += 1
            }
        } else {
            drawCloth(ctx, r)
        }
        // Le haut-parleur se devine derrière.
        let c = CGPoint(x: r.midX, y: r.midY)
        Materials.radial(ctx, [Materials.gray(0, 0.30), Materials.gray(0, 0.20), Materials.gray(0, 0)], [0, 0.55, 1],
                         center: c, radius: 82)
        Materials.linear(ctx, [Materials.gray(0, 0.55), Materials.gray(0, 0)], [0, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.maxY - 20))
        ctx.restoreGState()
        // Baguettes chromées (laiton sur noyer) en travers de la toile.
        if state.finish != .aluminium {
            for y in [r.minY + 30, r.minY + 52, r.minY + 74] {
                metalBar(ctx, CGRect(x: r.minX, y: y - 2, width: r.width, height: 4), radius: 2)
            }
        }
        // Plaque de marque.
        let badge = CGRect(x: r.midX - 48, y: r.minY + 7, width: 96, height: 19)
        metalBar(ctx, badge, radius: 9.5)
        Materials.text("PLATINE", in: ctx, center: CGPoint(x: badge.midX, y: badge.midY), size: 10,
                       color: Materials.gray(0.1, 0.92), font: "Futura-Medium", kern: 3.2)
    }

    private func drawCloth(_ ctx: CGContext, _ r: CGRect) {
        let base: CGColor, warp: CGColor, weft: CGColor
        switch state.finish {
        case .walnut: (base, warp, weft) = (Materials.rgb(0.45, 0.34, 0.18), Materials.rgb(0.90, 0.74, 0.42, 0.55),
                                            Materials.rgb(0.16, 0.10, 0.04, 0.55))
        case .satin: (base, warp, weft) = (Materials.gray(0.17), Materials.gray(0.62, 0.45), Materials.gray(0, 0.6))
        default: (base, warp, weft) = (Materials.rgb(0.55, 0.13, 0.10), Materials.rgb(0.93, 0.45, 0.33, 0.5),
                                       Materials.rgb(0.20, 0.02, 0.02, 0.55))
        }
        ctx.setFillColor(base)
        ctx.fill(r)
        var rng = SeededRandom(seed: 41)
        var x = r.minX
        while x < r.maxX {
            ctx.setFillColor(warp.copy(alpha: warp.alpha * CGFloat(0.5 + 0.5 * rng.next())) ?? warp)
            ctx.fill(CGRect(x: x, y: r.minY, width: 1.3, height: r.height))
            x += 3
        }
        var y = r.minY
        while y < r.maxY {
            ctx.setFillColor(weft.copy(alpha: weft.alpha * CGFloat(0.5 + 0.5 * rng.next())) ?? weft)
            ctx.fill(CGRect(x: r.minX, y: y, width: r.width, height: 1.3))
            y += 3.2
        }
    }

    private func drawEyePanel(_ ctx: CGContext) {
        let r = Layout.eyePanel
        let plate = cabinetPath(r, top: 22, bottom: 8)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 3, color: Materials.gray(0, 0.45))
        ctx.addPath(plate)
        ctx.setFillColor(Materials.gray(0.1))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(plate)
        ctx.clip()
        Materials.linear(ctx, state.finish == .walnut || state.finish == .ivory
                         ? [Materials.rgb(0.90, 0.76, 0.46), Materials.rgb(0.58, 0.43, 0.20)]
                         : [Materials.gray(state.finish == .satin ? 0.30 : 0.90), Materials.gray(state.finish == .satin ? 0.12 : 0.62)],
                         [0, 1], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
        ctx.restoreGState()
        metalDisc(ctx, at: Layout.eye, radius: 29)
        ctx.setFillColor(Materials.gray(0.03))
        ctx.fillEllipse(in: circle(Layout.eye, 24))
        Materials.text("ŒIL MAGIQUE", in: ctx, center: CGPoint(x: r.midX, y: r.minY + 12), size: 6.5,
                       color: Materials.gray(state.finish == .satin ? 0.85 : 0.12), font: "Futura-Medium", kern: 0.6)
    }

    private func drawDialFrame(_ ctx: CGContext) {
        let r = Layout.dial
        recess(ctx, Materials.roundedRect(r.insetBy(dx: -6, dy: -6), 14))
        metalBar(ctx, r.insetBy(dx: -3.5, dy: -3.5), radius: 11)
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(r, 8))
        ctx.clip()
        Materials.linear(ctx, [look.glassTop, look.glassBottom], [0, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
        // Deux ampoules derrière le verre.
        let bulb = state.finish == .satin ? Materials.rgb(1, 0.66, 0.28, 0.22) : Materials.gray(1, 0.42)
        for x in [r.minX + 108, r.maxX - 108] {
            Materials.radial(ctx, [bulb, bulb.copy(alpha: 0) ?? bulb], [0, 1], center: CGPoint(x: x, y: r.midY), radius: 118)
        }
        ctx.restoreGState()
    }

    private func drawKeyBed(_ ctx: CGContext) {
        let bed = Layout.keys[0].union(Layout.keys[2]).insetBy(dx: -4, dy: -4)
        recess(ctx, Materials.roundedRect(bed, 7))
        ctx.addPath(Materials.roundedRect(bed.insetBy(dx: 1.5, dy: 1.5), 6))
        ctx.setFillColor(Materials.gray(0.04))
        ctx.fillPath()
        for (i, s) in ["PRÉCÉDENT", "LECTURE", "SUIVANT"].enumerated() {
            label(ctx, s, at: CGPoint(x: Layout.keys[i].midX, y: 33))
        }
    }

    private func drawKnobSeat(_ ctx: CGContext, _ c: CGPoint) {
        ctx.setFillColor(Materials.gray(0, 0.28))
        ctx.fillEllipse(in: circle(c, Layout.knobRadius + 4))
        ctx.setStrokeColor(engraving)
        ctx.setLineWidth(0.8)
        // Secteur gradué autour de la molette.
        for i in 0...10 {
            let a = (225 - CGFloat(i) * 27) * .pi / 180
            let r0 = Layout.knobRadius + 5, r1 = r0 + (i % 5 == 0 ? 4.5 : 2.5)
            ctx.strokeLineSegments(between: [CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0),
                                             CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1)])
        }
    }

    // MARK: Petites pièces

    private func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }

    /// Creux dans la caisse : ombre en haut, lèvre claire en bas.
    private func recess(_ ctx: CGContext, _ path: CGPath) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -1.4)
        ctx.addPath(path)
        ctx.setFillColor(Materials.gray(1, state.finish.isLight ? 0.75 : 0.22))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setFillColor(Materials.gray(0, state.finish.isLight ? 0.38 : 0.55))
        ctx.fillPath()
    }

    /// Métal poli : laiton sur le noyer et l'ivoire, chrome sinon.
    private func metalColors() -> [CGColor] {
        if state.finish == .walnut || state.finish == .ivory {
            return [Materials.rgb(1.0, 0.91, 0.66), Materials.rgb(0.70, 0.52, 0.24),
                    Materials.rgb(0.90, 0.74, 0.42), Materials.rgb(0.45, 0.31, 0.12)]
        }
        return [Materials.gray(0.97), Materials.gray(0.56), Materials.gray(0.82), Materials.gray(0.34)]
    }

    private func metalBar(_ ctx: CGContext, _ r: CGRect, radius: CGFloat) {
        let path = Materials.roundedRect(r, radius)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1.4), blur: 2.5, color: Materials.gray(0, 0.5))
        ctx.addPath(path)
        ctx.setFillColor(metalColors()[1])
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        Materials.linear(ctx, metalColors(), [0, 0.45, 0.66, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
        ctx.restoreGState()
    }

    private func metalDisc(_ ctx: CGContext, at c: CGPoint, radius: CGFloat) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 3, color: Materials.gray(0, 0.5))
        ctx.setFillColor(metalColors()[1])
        ctx.fillEllipse(in: circle(c, radius))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addEllipse(in: circle(c, radius))
        ctx.clip()
        Materials.linear(ctx, metalColors(), [0, 0.45, 0.66, 1],
                         from: CGPoint(x: c.x - radius * 0.7, y: c.y + radius * 0.7),
                         to: CGPoint(x: c.x + radius * 0.7, y: c.y - radius * 0.7))
        ctx.restoreGState()
    }

    // MARK: - Pièces mobiles

    /// Image d'un calque couvrant `rect`, dessinée en coordonnées de la grille.
    private func paint(_ layer: CALayer, _ rect: CGRect, _ draw: (CGContext) -> Void) {
        let size = CGSize(width: rect.width * k, height: rect.height * k)
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.position = scaled(CGPoint(x: rect.midX, y: rect.midY))
        layer.contentsScale = scale
        layer.contents = Materials.image(size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -rect.minX, y: -rect.minY)
            draw(ctx)
        }
    }

    override func layoutParts() {
        scaleKey = ""
        titleKey = ""
        keysKey = ""
        paint(glass, Layout.dial) { drawGlass($0) }
        paint(eyeFace, circle(Layout.eye, 23)) { drawEyeFace($0) }
        paint(eyeCap, circle(Layout.eye, 23)) { drawEyeCap($0) }
        eyeShadow.frame = scaled(circle(Layout.eye, 23))
        for (i, c) in [Layout.volume, Layout.tuning].enumerated() {
            let rect = circle(c, Layout.knobRadius + 1)
            knobs[i].setAffineTransform(.identity)
            paint(knobs[i], rect) { drawKnob($0, at: c) }
            paint(knobGloss[i], circle(c, Layout.knobRadius + 6)) { drawKnobGloss($0, at: c) }
            knobs[i].shadowOpacity = 0.55
            knobs[i].shadowRadius = 4 * k
            knobs[i].shadowColor = Materials.gray(0)
            knobs[i].shadowOffset = CGSize(width: 0, height: -4 * k)
        }
    }

    private func drawGlass(_ ctx: CGContext) {
        let r = Layout.dial
        ctx.addPath(Materials.roundedRect(r, 8))
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.20), Materials.gray(1, 0.06), Materials.gray(1, 0)],
                         [0.30, 0.31, 0.44, 0.45], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX - 60, y: r.minY - 80))
        // Le verre est enfoncé dans son cadre.
        Materials.linear(ctx, [Materials.gray(0, 0.42), Materials.gray(0, 0)], [0, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.maxY - 11))
        ctx.addPath(Materials.roundedRect(r.insetBy(dx: 0.6, dy: 0.6), 7.5))
        ctx.setStrokeColor(Materials.gray(0, 0.45))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
    }

    /// Sérigraphie du cadran : bande FM décorative en haut, temps du morceau en bas.
    private func drawScale(_ ctx: CGContext) {
        let ink = look.ink
        let x0 = Layout.scaleStart, x1 = Layout.scaleEnd
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(0.7)
        ctx.strokeLineSegments(between: [CGPoint(x: x0, y: 166), CGPoint(x: x1, y: 166),
                                         CGPoint(x: x0, y: 133), CGPoint(x: x1, y: 133)])
        for i in 0...40 {
            let x = x0 + (x1 - x0) * CGFloat(i) / 40
            ctx.setLineWidth(i % 4 == 0 ? 1.1 : 0.6)
            ctx.strokeLineSegments(between: [CGPoint(x: x, y: 166), CGPoint(x: x, y: i % 4 == 0 ? 172 : 169),
                                             CGPoint(x: x, y: 133), CGPoint(x: x, y: i % 10 == 0 ? 126 : 129.5)])
        }
        for (i, f) in ["88", "90", "92", "94", "96", "98", "100", "102", "104", "106", "108"].enumerated() {
            Materials.text(f, in: ctx, center: CGPoint(x: x0 + (x1 - x0) * CGFloat(i) / 10, y: 178.5), size: 7.5,
                           color: ink, font: "Futura-Medium")
        }
        Materials.text("FM", in: ctx, center: CGPoint(x: 46, y: 178.5), size: 7.5, color: look.accent, font: "Futura-Bold")
        Materials.text("MHz", in: ctx, center: CGPoint(x: 453, y: 178.5), size: 7, color: look.accent, font: "Futura-Medium")
        for i in 0...4 {
            let f = Double(i) / 4
            let s = state.duration > 0 ? Self.time(state.duration * f) : ["0", "¼", "½", "¾", "1"][i]
            Materials.text(s, in: ctx, center: CGPoint(x: Self.needleX(f), y: 116.5), size: 9.5,
                           color: ink, font: "Futura-Medium")
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func drawEyeFace(_ ctx: CGContext) {
        let c = Layout.eye
        ctx.addEllipse(in: circle(c, 23))
        ctx.clip()
        Materials.radial(ctx, [Materials.rgb(0.78, 1.0, 0.62), Materials.rgb(0.24, 0.93, 0.36), Materials.rgb(0.03, 0.42, 0.17)],
                         [0, 0.55, 1], center: c, radius: 24)
        ctx.setStrokeColor(Materials.rgb(0, 0.2, 0.05, 0.22))
        ctx.setLineWidth(0.6)
        for i in 0..<60 {
            let a = CGFloat(i) * .pi / 30
            ctx.strokeLineSegments(between: [CGPoint(x: c.x + cos(a) * 9, y: c.y + sin(a) * 9),
                                             CGPoint(x: c.x + cos(a) * 23, y: c.y + sin(a) * 23)])
        }
    }

    private func drawEyeCap(_ ctx: CGContext) {
        let c = Layout.eye
        ctx.setFillColor(Materials.gray(0.05))
        ctx.fillEllipse(in: circle(c, 8))
        ctx.setStrokeColor(Materials.gray(0.4))
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: circle(c, 7.5))
        // Ampoule de verre.
        ctx.addEllipse(in: circle(c, 23))
        ctx.clip()
        Materials.radial(ctx, [Materials.gray(1, 0.55), Materials.gray(1, 0)], [0, 1],
                         center: CGPoint(x: c.x - 9, y: c.y + 11), radius: 16)
        ctx.setStrokeColor(Materials.gray(0, 0.55))
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: circle(c, 22))
    }

    /// Molette crantée : jupe striée et chapeau de métal tourné, repère blanc.
    private func drawKnob(_ ctx: CGContext, at c: CGPoint) {
        let radius = Layout.knobRadius
        let body: CGColor, ridge: CGColor
        switch state.finish {
        case .walnut: (body, ridge) = (Materials.rgb(0.16, 0.09, 0.05), Materials.rgb(0.52, 0.34, 0.2))
        case .satin: (body, ridge) = (Materials.rgb(0.86, 0.82, 0.70), Materials.rgb(0.99, 0.96, 0.86))
        case .aluminium: (body, ridge) = (Materials.gray(0.55), Materials.gray(0.93))
        case .ivory: (body, ridge) = (Materials.rgb(0.45, 0.09, 0.07), Materials.rgb(0.80, 0.32, 0.25))
        }
        ctx.setFillColor(body)
        ctx.fillEllipse(in: circle(c, radius - 1.5))
        let teeth = 40
        for i in 0..<teeth {
            let a = CGFloat(i) * 2 * .pi / CGFloat(teeth)
            ctx.setStrokeColor(body)
            ctx.setLineWidth(3.6)
            ctx.strokeLineSegments(between: [CGPoint(x: c.x + cos(a) * (radius - 7), y: c.y + sin(a) * (radius - 7)),
                                             CGPoint(x: c.x + cos(a) * radius, y: c.y + sin(a) * radius)])
            ctx.setStrokeColor(ridge)
            ctx.setLineWidth(1.1)
            ctx.strokeLineSegments(between: [CGPoint(x: c.x + cos(a) * (radius - 6), y: c.y + sin(a) * (radius - 6)),
                                             CGPoint(x: c.x + cos(a) * (radius - 0.6), y: c.y + sin(a) * (radius - 0.6))])
        }
        metalDisc(ctx, at: c, radius: radius * 0.62)
        ctx.setLineWidth(0.5)
        var rr: CGFloat = 4
        while rr < radius * 0.6 {
            ctx.setStrokeColor(Materials.gray(Int(rr) % 2 == 0 ? 0 : 1, 0.16))
            ctx.strokeEllipse(in: circle(c, rr))
            rr += 1.6
        }
        // Repère.
        ctx.setLineCap(.round)
        ctx.setStrokeColor(Materials.gray(0.08))
        ctx.setLineWidth(3)
        ctx.strokeLineSegments(between: [CGPoint(x: c.x, y: c.y + 7), CGPoint(x: c.x, y: c.y + radius * 0.56)])
    }

    /// Lumière fixe venue d'en haut à gauche, qui ne tourne pas avec la molette.
    private func drawKnobGloss(_ ctx: CGContext, at c: CGPoint) {
        let radius = Layout.knobRadius
        ctx.addEllipse(in: circle(c, radius))
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(1, 0.28), Materials.gray(1, 0), Materials.gray(0, 0), Materials.gray(0, 0.34)],
                         [0, 0.42, 0.55, 1], from: CGPoint(x: c.x - radius * 0.7, y: c.y + radius * 0.7),
                         to: CGPoint(x: c.x + radius * 0.7, y: c.y - radius * 0.7))
    }

    private func drawPianoKey(_ ctx: CGContext, _ r: CGRect, index: Int) {
        let cap = r.insetBy(dx: 1.5, dy: 1.5)
        let path = cabinetPath(cap, top: 4, bottom: 10)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let colors: [CGColor] = state.finish == .aluminium
            ? [Materials.gray(0.22), Materials.gray(0.13), Materials.gray(0.34), Materials.gray(0.08)]
            : [Materials.rgb(0.99, 0.97, 0.90), Materials.rgb(0.90, 0.86, 0.74),
               Materials.rgb(0.98, 0.95, 0.85), Materials.rgb(0.62, 0.56, 0.43)]
        Materials.linear(ctx, colors, [0, 0.66, 0.74, 1],
                         from: CGPoint(x: cap.midX, y: cap.maxY), to: CGPoint(x: cap.midX, y: cap.minY))
        ctx.restoreGState()
        let ink = state.finish == .aluminium ? Materials.gray(0.95) : Materials.gray(0.13)
        let symbols = ["backward.end.fill", "playpause.fill", "forward.end.fill"]
        symbol(ctx, symbols[index], center: CGPoint(x: cap.midX, y: cap.midY + 3), height: 11, color: ink)
    }

    private func symbol(_ ctx: CGContext, _ name: String, center: CGPoint, height: CGFloat, color: CGColor) {
        let config = NSImage.SymbolConfiguration(pointSize: height, weight: .bold)
            .applying(.init(paletteColors: [NSColor(cgColor: color) ?? .black]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let w = height * image.size.width / max(image.size.height, 1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: CGRect(x: center.x - w / 2, y: center.y - height / 2, width: w, height: height))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - État

    override func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard k > 0 else { return }

        let key = "\(state.finish.rawValue)-\(Int(state.duration))-\(bounds.width)"
        if key != scaleKey {
            scaleKey = key
            paint(scaleLayer, Layout.dial) { drawScale($0) }
        }
        stamp = Date()
        updateTitle()
        updateKeys()
        if grab == nil, seekWork == nil { aim = nil }
        updateNeedle()
        volumeLevel = SystemControls.volume ?? volumeLevel
        turnVolumeKnob()
        updateEye(level: state.playing ? eyeLevel : 0)
    }

    private func updateKeys() {
        let key = "\(state.finish.rawValue)-\(state.playing)-\(bounds.width)"
        guard key != keysKey else { return }
        keysKey = key
        for (i, r) in Layout.keys.enumerated() {
            // La touche de lecture reste enfoncée tant que ça joue.
            let down = i == 1 && state.playing
            paint(keyLayers[i], r) { ctx in
                drawPianoKey(ctx, r, index: i)
                if down {
                    ctx.addPath(cabinetPath(r.insetBy(dx: 1.5, dy: 1.5), top: 4, bottom: 10))
                    ctx.setFillColor(Materials.gray(0, 0.16))
                    ctx.fillPath()
                }
            }
            keyLayers[i].position.y -= down ? 3 * k : 0
        }
    }

    private func updateTitle() {
        let key = "\(state.title)|\(state.artist)|\(state.finish.rawValue)|\(state.playing)|\(bounds.width)"
        guard key != titleKey else { return }
        titleKey = key
        var text = state.title.isEmpty ? "En attente d’un morceau" : state.title
        if !state.artist.isEmpty, !state.title.isEmpty { text += "  ·  " + state.artist }
        let box = Layout.titleBox
        let font = NSFont(name: "Futura-Medium", size: 13) ?? .systemFont(ofSize: 13, weight: .semibold)
        let natural = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 4
        titleClip.frame = scaled(box)
        titleText.removeAllAnimations()
        let scrolls = natural > box.width && state.playing && !Motion.reduced
        let width = scrolls ? natural : box.width
        let size = CGSize(width: width * k, height: box.height * k)
        titleText.bounds = CGRect(origin: .zero, size: size)
        titleText.position = CGPoint(x: size.width / 2, y: size.height / 2)
        titleText.contentsScale = scale
        titleText.contents = Materials.image(size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            // Cartouche derrière le titre : l'aiguille passe dessous sans se voir entre les lettres.
            let plate = min(width, natural + 12)
            ctx.addPath(Materials.roundedRect(CGRect(x: (width - plate) / 2, y: 1, width: plate, height: box.height - 2), 6))
            let mid = zip(look.glassTop.components ?? [], look.glassBottom.components ?? []).map { ($0 + $1) / 2 }
            if mid.count >= 3 {
                ctx.setFillColor(Materials.rgb(mid[0], mid[1], mid[2], 0.97))
                ctx.fillPath()
            }
            Materials.text(text, in: ctx, center: CGPoint(x: width / 2, y: box.height / 2), size: 13,
                           color: look.ink, font: "Futura-Medium", maxWidth: width)
        }
        if scrolls {
            let travel = (natural - box.width) * k
            let a = CAKeyframeAnimation(keyPath: "position.x")
            a.values = [size.width / 2, size.width / 2, size.width / 2 - travel, size.width / 2 - travel, size.width / 2]
            a.keyTimes = [0, 0.12, 0.55, 0.7, 1]
            a.duration = max(8, Double(natural - box.width) / 18)
            a.repeatCount = .infinity
            titleText.add(a, forKey: "scroll")
        }
    }

    private func updateNeedle() {
        let fraction = aim ?? liveProgress
        let x = Self.needleX(fraction)
        let height: CGFloat = 49      // de la bande FM à l'échelle de temps, sans barrer les chiffres
        needle.bounds = CGRect(x: 0, y: 0, width: 2.2 * k, height: height * k)
        needle.position = scaled(CGPoint(x: x, y: 147.5))
        needle.backgroundColor = look.needle
        needle.shadowColor = Materials.gray(0)
        needle.shadowOpacity = 0.45
        needle.shadowRadius = 1.5 * k
        needle.shadowOffset = CGSize(width: 2.5 * k, height: -1.5 * k)
        knobs[1].setAffineTransform(CGAffineTransform(rotationAngle: -CGFloat(fraction) * 6 * .pi))
    }

    private func turnVolumeKnob() {
        knobs[0].setAffineTransform(CGAffineTransform(rotationAngle: (135 - CGFloat(volumeLevel) * 270) * .pi / 180))
    }

    /// Le secteur d'ombre de l'œil se referme quand le son monte.
    private func updateEye(level: CGFloat) {
        let half = (52 - 49 * min(max(level, 0), 1)) * .pi / 180
        let c = CGPoint(x: 23 * k, y: 23 * k)
        let path = CGMutablePath()
        for mid: CGFloat in [-.pi / 2, .pi / 2] {
            path.move(to: c)
            path.addArc(center: c, radius: 23 * k, startAngle: mid - half, endAngle: mid + half, clockwise: false)
            path.closeSubpath()
        }
        eyeShadow.path = path
        eyeFace.opacity = state.playing ? 1 : 0.68
    }

    override func tick() {
        ticks += 1
        let target = state.playing ? CGFloat(AudioLevelMonitor.shared.sample().level) : 0
        eyeLevel += (target - eyeLevel) * (target > eyeLevel ? 0.6 : 0.25)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateEye(level: state.playing ? eyeLevel : 0)
        if state.playing, grab == nil { updateNeedle() }
        // Le volume peut changer au clavier : la molette suit.
        if ticks % 10 == 0, grab == nil, let v = SystemControls.volume {
            volumeLevel = v
            turnVolumeKnob()
        }
        CATransaction.commit()
    }

    // MARK: - Gestes

    private func onKnob(_ p: CGPoint, _ c: CGPoint) -> Bool { hypot(p.x - c.x, p.y - c.y) <= Layout.knobRadius + 6 }

    override func mouseDown(with event: NSEvent) {
        let p = gridPoint(event)
        super.mouseDown(with: event)
        guard let i = Layout.keys.firstIndex(where: { $0.contains(p) }) else { return }
        let dip = CABasicAnimation(keyPath: "position.y")
        dip.byValue = -4 * k
        dip.duration = 0.08
        dip.autoreverses = true
        keyLayers[i].add(dip, forKey: "dip")
    }

    override func beginDrag(at point: CGPoint) -> Bool {
        if onKnob(point, Layout.volume) {
            volumeLevel = SystemControls.volume ?? volumeLevel
            grab = .volume(point)
        } else if state.duration > 0, onKnob(point, Layout.tuning) {
            seekWork?.cancel(); seekWork = nil
            aim = state.progress
            grab = .tuning(point)
        } else if state.duration > 0, Layout.dial.contains(point) {
            seekWork?.cancel(); seekWork = nil
            grab = .dial
            drag(to: point)
        } else {
            return false
        }
        return true
    }

    override func drag(to point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        switch grab {
        case .dial:
            aim = Self.fraction(atX: point.x)
            updateNeedle()
        case .tuning(let last):
            // Un tour de molette = un tiers du morceau.
            let turn = Self.clockwiseDelta(from: last, to: point, around: Layout.tuning) / (2 * .pi)
            aim = min(max((aim ?? state.progress) + Double(turn) / 3, 0), 1)
            grab = .tuning(point)
            updateNeedle()
        case .volume(let last):
            let delta = Self.clockwiseDelta(from: last, to: point, around: Layout.volume) / (270 * .pi / 180)
            setVolume(volumeLevel + Float(delta))
            grab = .volume(point)
        case nil:
            break
        }
    }

    override func endDrag(at point: CGPoint) {
        let wasSeeking: Bool
        switch grab {
        case .dial, .tuning: wasSeeking = true
        default: wasSeeking = false
        }
        grab = nil
        if wasSeeking, let aim { seek(aim) }
    }

    override func scroll(by delta: CGFloat, at point: CGPoint) -> Bool {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if onKnob(point, Layout.volume) {
            setVolume((SystemControls.volume ?? volumeLevel) + Float(delta) * 0.02)
            return true
        }
        guard state.duration > 0, onKnob(point, Layout.tuning) || Layout.dial.contains(point) else { return false }
        aim = min(max((aim ?? state.progress) + Double(delta) * 0.01, 0), 1)
        updateNeedle()
        // Un seul saut quand la molette s'arrête, pas un par cran.
        seekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.seekWork = nil
            if let aim = self.aim { self.seek(aim) }
        }
        seekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        return true
    }

    private func setVolume(_ v: Float) {
        volumeLevel = min(max(v, 0), 1)
        SystemControls.volume = volumeLevel
        turnVolumeKnob()
    }
}
