import AppKit
import SwiftUI

// MARK: - Baladeur CD

/// Baladeur CD : boîtier rond et plat, couvercle à hublot, loquet OPEN, levier à impulsion,
/// volume (décoratif), verrou HOLD qui bloque vraiment les commandes, petit afficheur et casque filaire.
final class PortableCDView: DeckView {
    override class var design: CGSize { CGSize(width: 420, height: 496) }

    private let discLayer = CALayer()
    private let glint = CALayer()
    private let cap = CALayer()
    private let lid = CALayer()
    private let lidUp = CALayer()
    private let lcd = CALayer()
    private let lever = CALayer()
    private let holdKnob = CALayer()
    private let latch = CALayer()
    private var volume: [CALayer] = []

    private(set) var lidOpen = false
    private(set) var held = false
    private var wasPlaying = false
    private var ticks = 0
    private var holdFlashUntil: TimeInterval = 0
    private var lcdSignature = ""

    private static let center = CGPoint(x: 206, y: 250)
    private static let lidRadius: CGFloat = 144
    private static let discRadius: CGFloat = 130
    private static let windowRadius: CGFloat = 94
    private static let hingeY: CGFloat = 392
    private static let glass = CGRect(x: 110, y: 50, width: 126, height: 50)
    private static let leverBox = CGRect(x: 248, y: 58, width: 96, height: 30)
    private static let holdSlot = CGRect(x: 62, y: 72, width: 36, height: 16)
    private static let latchBox = CGRect(x: 175, y: 14, width: 62, height: 20)
    private static let volumeRects = [CGRect(x: 19, y: 244, width: 16, height: 34), CGRect(x: 19, y: 204, width: 16, height: 34)]

    override var buttons: [(Action, CGRect)] {
        let l = Self.leverBox, w = l.width / 3
        return [(.previous, CGRect(x: l.minX, y: l.minY, width: w, height: l.height)),
                (.playPause, CGRect(x: l.minX + w, y: l.minY, width: w, height: l.height)),
                (.next, CGRect(x: l.minX + w * 2, y: l.minY, width: w, height: l.height))]
    }

    private struct Style {
        var shellTop: CGColor, shellBottom: CGColor
        var lidFinish: DeviceFinish
        var metal: (CGFloat, CGFloat, CGFloat)
        var ink: CGColor, accent: CGColor
        var lcdTop: CGColor, lcdBottom: CGColor, lcdInk: CGColor
    }

    private var style: Style {
        let g = Materials.gray, c = Materials.rgb
        let lcdGreen = (c(0.60, 0.68, 0.55, 1), c(0.72, 0.79, 0.65, 1), c(0.07, 0.12, 0.08, 1))
        switch state.finish {
        case .satin:
            return Style(shellTop: g(0.24, 1), shellBottom: g(0.07, 1), lidFinish: .satin, metal: (0.78, 0.80, 0.84),
                         ink: g(0.80, 1), accent: c(0.22, 0.55, 0.95, 1),
                         lcdTop: c(0.38, 0.50, 0.55, 1), lcdBottom: c(0.55, 0.67, 0.70, 1), lcdInk: c(0.03, 0.09, 0.12, 1))
        case .walnut:
            return Style(shellTop: c(0.55, 0.42, 0.26, 1), shellBottom: c(0.24, 0.17, 0.10, 1), lidFinish: .walnut,
                         metal: (0.98, 0.79, 0.47), ink: c(0.98, 0.89, 0.68, 1), accent: c(0.93, 0.62, 0.20, 1),
                         lcdTop: c(0.80, 0.62, 0.30, 1), lcdBottom: c(0.93, 0.76, 0.42, 1), lcdInk: c(0.18, 0.09, 0.02, 1))
        case .aluminium:
            return Style(shellTop: g(0.86, 1), shellBottom: g(0.52, 1), lidFinish: .aluminium, metal: (0.93, 0.95, 0.98),
                         ink: g(0.14, 1), accent: c(0.80, 0.12, 0.10, 1),
                         lcdTop: lcdGreen.0, lcdBottom: lcdGreen.1, lcdInk: lcdGreen.2)
        case .ivory:
            return Style(shellTop: c(0.97, 0.95, 0.90, 1), shellBottom: c(0.74, 0.71, 0.63, 1), lidFinish: .ivory,
                         metal: (0.90, 0.91, 0.93), ink: c(0.30, 0.27, 0.23, 1), accent: c(0.93, 0.40, 0.10, 1),
                         lcdTop: c(0.66, 0.70, 0.62, 1), lcdBottom: c(0.80, 0.83, 0.74, 1), lcdInk: c(0.12, 0.14, 0.10, 1))
        }
    }

    // MARK: Silhouette

    /// Dos en demi-cercle, façade plus carrée : la forme d'un boîtier qui tient dans la main.
    private static func shell(_ inset: CGFloat = 0, dy: CGFloat = 0) -> CGPath {
        let left = 30 + inset, right = 382 - inset, bottom = 26 + inset + dy, top = 402 - inset + dy
        let midX: CGFloat = 206, midY: CGFloat = 226 + dy, corner: CGFloat = 104 - inset
        let p = CGMutablePath()
        p.move(to: CGPoint(x: left, y: midY))
        p.addCurve(to: CGPoint(x: midX, y: top), control1: CGPoint(x: left, y: midY + (top - midY) * 0.552),
                   control2: CGPoint(x: midX - (midX - left) * 0.552, y: top))
        p.addCurve(to: CGPoint(x: right, y: midY), control1: CGPoint(x: midX + (right - midX) * 0.552, y: top),
                   control2: CGPoint(x: right, y: midY + (top - midY) * 0.552))
        p.addLine(to: CGPoint(x: right, y: bottom + corner))
        p.addCurve(to: CGPoint(x: right - corner, y: bottom), control1: CGPoint(x: right, y: bottom + corner * 0.4),
                   control2: CGPoint(x: right - corner * 0.4, y: bottom))
        p.addLine(to: CGPoint(x: left + corner, y: bottom))
        p.addCurve(to: CGPoint(x: left, y: bottom + corner), control1: CGPoint(x: left + corner * 0.4, y: bottom),
                   control2: CGPoint(x: left, y: bottom + corner * 0.4))
        p.closeSubpath()
        return p
    }

    // MARK: Construction

    override func buildLayers() {
        body.shadowOpacity = 0.5
        body.shadowRadius = 16
        [discLayer, glint, cap, lid, lidUp].forEach { layer?.addSublayer($0) }
        lidUp.setValue(0.001, forKeyPath: "transform.scale.y")
        lidUp.isHidden = true
        [lcd, holdKnob, lever, latch].forEach { layer?.addSublayer($0) }
        for _ in 0..<2 {
            let v = CALayer()
            layer?.addSublayer(v)
            volume.append(v)
        }
    }

    override func drawBody(_ ctx: CGContext) {
        let s = style
        drawCable(ctx)
        // Le chant : la même forme, décalée vers le bas, puis le joint entre les deux coques.
        let side = Self.shell(0, dy: -10)
        DiscKit.shadowed(ctx, side, fill: s.shellBottom, dy: 3, blur: 8, alpha: 0.45)
        DiscKit.gradientFill(ctx, side, [Materials.gray(0, 0.15), Materials.gray(0, 0.55)], [0, 1],
                             from: CGPoint(x: 0, y: 200), to: CGPoint(x: 0, y: 16))
        let top = Self.shell()
        DiscKit.gradientFill(ctx, top, [s.shellTop, s.shellBottom], [0, 1],
                             from: CGPoint(x: 80, y: 402), to: CGPoint(x: 320, y: 26))
        ctx.saveGState()
        ctx.addPath(top)
        ctx.clip()
        var r = SeededRandom(seed: 5)
        if state.finish == .aluminium {
            var y: CGFloat = 26
            while y < 402 {
                ctx.setFillColor(Materials.gray(r.next() < 0.5 ? 0.2 : 1, 0.1 * CGFloat(r.next())))
                ctx.fill(CGRect(x: 30, y: y, width: 352, height: 0.6))
                y += 0.8
            }
        } else {
            for _ in 0..<5200 {
                ctx.setFillColor(Materials.gray(r.next() < 0.5 ? 0 : 1, 0.07 * CGFloat(r.next())))
                ctx.fill(CGRect(x: 30 + CGFloat(r.next()) * 352, y: 26 + CGFloat(r.next()) * 376, width: 0.8, height: 0.8))
            }
        }
        ctx.restoreGState()
        ctx.addPath(Self.shell(1))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.8 : 0.32))
        ctx.setLineWidth(1.6)
        ctx.strokePath()
        ctx.addPath(Self.shell(7))
        ctx.setStrokeColor(Materials.gray(0, 0.28))
        ctx.setLineWidth(1)
        ctx.strokePath()

        // Charnière du couvercle, au dos.
        for x in [154.0, 232.0] as [CGFloat] {
            let knuckle = CGRect(x: x, y: 392, width: 26, height: 13)
            DiscKit.shadowed(ctx, Materials.roundedRect(knuckle, 5), fill: Materials.gray(0.1), dy: 1, blur: 2, alpha: 0.4)
            DiscKit.gradientFill(ctx, Materials.roundedRect(knuckle, 5), [Materials.gray(0.42), Materials.gray(0.07)], [0, 1],
                                 from: CGPoint(x: 0, y: knuckle.maxY), to: CGPoint(x: 0, y: knuckle.minY))
        }

        // Compartiment du disque.
        let c = Self.center
        DiscKit.metalRing(ctx, c, outer: Self.lidRadius + 3, inner: Self.discRadius + 6, tint: (0.34, 0.35, 0.37))
        DiscKit.well(ctx, center: c, radius: Self.discRadius + 6)
        DiscKit.spindle(ctx, center: c, radius: Self.discRadius * 0.12)

        // Afficheur et logements des commandes.
        let bezel = Self.glass.insetBy(dx: -5, dy: -5)
        DiscKit.gradientFill(ctx, Materials.roundedRect(bezel, 10), [Materials.gray(0.02), Materials.gray(0.22)], [0, 1],
                             from: CGPoint(x: 0, y: bezel.maxY), to: CGPoint(x: 0, y: bezel.minY))
        for slot in [Self.leverBox.insetBy(dx: -2, dy: 3), Self.holdSlot] {
            ctx.addPath(Materials.roundedRect(slot, slot.height / 2))
            ctx.setFillColor(Materials.gray(0.03, 0.85))
            ctx.fillPath()
            ctx.addPath(Materials.roundedRect(slot.offsetBy(dx: 0, dy: -0.8), slot.height / 2))
            ctx.setStrokeColor(Materials.gray(1, 0.18))
            ctx.setLineWidth(0.8)
            ctx.strokePath()
        }
        Materials.text("HOLD ▸", in: ctx, center: CGPoint(x: Self.holdSlot.midX, y: 64), size: 7, weight: .bold, color: s.ink, kern: 1)
        for (i, g) in [DiscKit.Glyph.previous, .playPause, .next].enumerated() {
            DiscKit.glyph(ctx, g, at: CGPoint(x: Self.leverBox.minX + 16 + CGFloat(i) * 32, y: 49), size: 6, color: s.ink)
        }
        Materials.text("◂ OPEN ▸", in: ctx, center: CGPoint(x: 206, y: 39), size: 7, weight: .bold, color: s.ink, kern: 1)
        // Volume : repères gravés sur le dessus, à côté des deux touches du flanc.
        Materials.text("+", in: ctx, center: CGPoint(x: 44, y: 262), size: 12, weight: .bold, color: s.ink)
        Materials.text("–", in: ctx, center: CGPoint(x: 44, y: 221), size: 12, weight: .bold, color: s.ink)
        ctx.saveGState()
        ctx.translateBy(x: 53, y: 241)
        ctx.rotate(by: .pi / 2)
        Materials.text("VOL", in: ctx, center: .zero, size: 6.5, weight: .bold, color: s.ink, kern: 1.5)
        ctx.restoreGState()
    }

    /// Prise casque sur le flanc droit, fiche coudée et départ du câble.
    private func drawCable(_ ctx: CGContext) {
        let cord = CGMutablePath()
        cord.move(to: CGPoint(x: 398, y: 184))
        cord.addCurve(to: CGPoint(x: 394, y: 96), control1: CGPoint(x: 400, y: 150), control2: CGPoint(x: 412, y: 130))
        cord.addCurve(to: CGPoint(x: 398, y: 8), control1: CGPoint(x: 374, y: 58), control2: CGPoint(x: 376, y: 30))
        ctx.saveGState()
        ctx.setLineCap(.round)
        for (w, color) in [(CGFloat(6), Materials.gray(0.05)), (4, Materials.gray(0.17)), (1.2, Materials.gray(1, 0.22))] {
            ctx.addPath(cord)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(w)
            ctx.strokePath()
        }
        ctx.restoreGState()
        // Collerette métal, fiche coudée, manchon.
        for (rect, light, dark) in [(CGRect(x: 378, y: 196, width: 10, height: 20), 0.9, 0.4),
                                    (CGRect(x: 386, y: 192, width: 22, height: 26), 0.3, 0.05),
                                    (CGRect(x: 393, y: 178, width: 10, height: 16), 0.22, 0.04)] as [(CGRect, CGFloat, CGFloat)] {
            DiscKit.shadowed(ctx, Materials.roundedRect(rect, 4), fill: Materials.gray(dark), dy: 2, blur: 3, alpha: 0.4)
            DiscKit.gradientFill(ctx, Materials.roundedRect(rect, 4), [Materials.gray(light), Materials.gray(dark)], [0, 1],
                                 from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.maxX, y: rect.minY))
        }
        for i in 0..<4 {
            ctx.setFillColor(Materials.gray(0, 0.6))
            ctx.fill(CGRect(x: 393, y: 180 + CGFloat(i) * 3, width: 10, height: 1))
        }
    }

    private func place(_ l: CALayer, _ r: CGRect, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        l.anchorPoint = anchor
        l.bounds = CGRect(origin: .zero, size: scaled(r).size)
        l.position = scaled(CGPoint(x: r.minX + r.width * anchor.x, y: r.minY + r.height * anchor.y))
    }

    private func image(of r: CGRect, _ draw: (CGContext) -> Void) -> CGImage? {
        Materials.image(scaled(r).size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -r.minX, y: -r.minY)
            draw(ctx)
        }
    }

    override func layoutParts() {
        let c = Self.center, r = Self.discRadius, R = Self.lidRadius
        place(discLayer, DiscKit.circle(c, r))
        discLayer.contents = image(of: DiscKit.circle(c, r)) {
            DiscKit.labelFace($0, center: c, radius: r, artwork: state.artwork, title: state.title, artist: state.artist)
        }
        place(glint, DiscKit.circle(c, r))
        glint.contents = image(of: DiscKit.circle(c, r)) { DiscKit.glint($0, center: c, radius: r) }
        place(cap, DiscKit.circle(c, 24))
        cap.contents = image(of: DiscKit.circle(c, 24)) { DiscKit.spindle($0, center: c, radius: r * 0.135) }

        let closed = CGRect(x: c.x - R - 4, y: c.y - R - 6, width: (R + 4) * 2, height: Self.hingeY + 2 - (c.y - R - 6))
        place(lid, closed, anchor: CGPoint(x: 0.5, y: 1))
        lid.contents = image(of: closed) { drawClosedLid($0) }
        let up = CGRect(x: c.x - R, y: Self.hingeY, width: R * 2, height: 100)
        place(lidUp, up, anchor: CGPoint(x: 0.5, y: 0))
        lidUp.contents = image(of: up) { drawRaisedLid($0, in: up) }

        place(lcd, Self.glass)
        lcdSignature = ""
        let leverHome = Self.leverBox.insetBy(dx: 24, dy: -2)
        place(lever, leverHome)
        lever.contents = image(of: leverHome) { drawLever($0, leverHome.insetBy(dx: 4, dy: 5)) }
        placeHoldKnob(animated: false)
        place(latch, Self.latchBox)
        latch.contents = image(of: Self.latchBox) { drawLatch($0, Self.latchBox.insetBy(dx: 5, dy: 5)) }
        for (i, rect) in Self.volumeRects.enumerated() {
            place(volume[i], rect)
            volume[i].contents = image(of: rect) { drawMetalKnob($0, rect.insetBy(dx: 3, dy: 2), radius: 5, ribs: false) }
        }
        applyLid(animated: false)
        updateLCD()
    }

    private func drawMetalKnob(_ ctx: CGContext, _ rect: CGRect, radius: CGFloat, ribs: Bool) {
        let m = style.metal
        let path = Materials.roundedRect(rect, radius)
        DiscKit.shadowed(ctx, path, fill: Materials.gray(0.4), dy: 2, blur: 3, alpha: 0.55)
        DiscKit.gradientFill(ctx, path, [Materials.rgb(min(1, m.0 * 1.04), min(1, m.1 * 1.04), min(1, m.2 * 1.04)),
                                         Materials.rgb(m.0 * 0.50, m.1 * 0.50, m.2 * 0.50)], [0, 1],
                             from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.minY))
        ctx.addPath(Materials.roundedRect(rect.insetBy(dx: 0.6, dy: 0.6), radius))
        ctx.setStrokeColor(Materials.gray(1, 0.55))
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        guard ribs else { return }
        for i in -2...2 {
            let x = rect.midX + CGFloat(i) * 4.5
            ctx.setFillColor(Materials.gray(0, 0.5))
            ctx.fill(CGRect(x: x - 1, y: rect.minY + 4, width: 1.2, height: rect.height - 8))
            ctx.setFillColor(Materials.gray(1, 0.55))
            ctx.fill(CGRect(x: x + 0.2, y: rect.minY + 4, width: 1, height: rect.height - 8))
        }
    }

    private func drawLever(_ ctx: CGContext, _ rect: CGRect) { drawMetalKnob(ctx, rect, radius: 7, ribs: true) }

    private func drawLatch(_ ctx: CGContext, _ rect: CGRect) {
        drawMetalKnob(ctx, rect, radius: 5, ribs: false)
        ctx.setFillColor(style.accent)
        ctx.fill(CGRect(x: rect.midX - 9, y: rect.midY - 1, width: 18, height: 2.5))
    }

    private func placeHoldKnob(animated: Bool) {
        let slot = Self.holdSlot
        let knob = CGRect(x: held ? slot.maxX - 21 : slot.minX - 1, y: slot.minY - 2, width: 22, height: 20)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(holdKnob, slot.insetBy(dx: -3, dy: -4))
        let box = slot.insetBy(dx: -3, dy: -4)
        holdKnob.contents = image(of: box) { ctx in
            if held {
                // Verrouillé : le repère orange apparaît derrière le curseur.
                ctx.addPath(Materials.roundedRect(CGRect(x: slot.minX + 3, y: slot.minY + 3, width: 14, height: slot.height - 6), 4))
                ctx.setFillColor(Materials.rgb(1.0, 0.45, 0.05))
                ctx.fillPath()
            }
            drawMetalKnob(ctx, knob.insetBy(dx: 2, dy: 3), radius: 4, ribs: false)
            for i in -1...1 {
                ctx.setFillColor(Materials.gray(0, 0.45))
                ctx.fill(CGRect(x: knob.midX + CGFloat(i) * 4 - 0.6, y: knob.midY - 4, width: 1.2, height: 8))
            }
        }
        CATransaction.commit()
        if animated && !Motion.reduced {
            let t = CATransition()
            t.type = .fade
            t.duration = 0.15
            holdKnob.add(t, forKey: "slide")
        }
    }

    private func drawClosedLid(_ ctx: CGContext) {
        let c = Self.center, R = Self.lidRadius, w = Self.windowRadius
        let s = style
        let ring = DiscKit.annulus(c, R, w)
        ctx.saveGState()
        let sc = abs(ctx.ctm.a)
        ctx.setShadow(offset: CGSize(width: 0, height: -3 * sc), blur: 6 * sc, color: Materials.gray(0, 0.5))
        ctx.addPath(CGPath(ellipseIn: DiscKit.circle(c, R), transform: nil))
        ctx.addPath(CGPath(ellipseIn: DiscKit.circle(c, w), transform: nil))
        ctx.setFillColor(s.shellBottom)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
        // Couvercle légèrement bombé, dans la matière de la finition.
        ctx.saveGState()
        ctx.addPath(ring)
        ctx.clip(using: .evenOdd)
        Materials.fill(ctx, DiscKit.circle(c, R), finish: s.lidFinish, seed: 21)
        if state.finish == .satin {
            ctx.setFillColor(Materials.gray(1, 0.05))
            ctx.fill(DiscKit.circle(c, R))
        }
        // Cercles de tournage concentriques et modelé du bombé.
        var v = w + 12
        while v < R - 4 {
            DiscKit.ring(ctx, c, v, color: Materials.gray(1, state.finish == .walnut ? 0.02 : 0.05), width: 0.5)
            v += 3
        }
        Materials.linear(ctx, [Materials.gray(1, 0.18), Materials.gray(1, 0), Materials.gray(0, 0.26)], [0, 0.48, 1],
                         from: CGPoint(x: c.x - R, y: c.y + R), to: CGPoint(x: c.x + R, y: c.y - R))
        ctx.restoreGState()
        DiscKit.ring(ctx, c, R - 0.8, color: Materials.gray(1, state.finish.isLight ? 0.8 : 0.35), width: 1.4)
        DiscKit.ring(ctx, c, R, color: Materials.gray(0, 0.4), width: 0.8)
        // Hublot : joint chromé et vitre.
        ctx.saveGState()
        ctx.addEllipse(in: DiscKit.circle(c, w))
        ctx.clip()
        ctx.setFillColor(Materials.gray(0.06, 0.10))
        ctx.fill(DiscKit.circle(c, w))
        Materials.linear(ctx, [Materials.gray(1, 0.0), Materials.gray(1, 0.2), Materials.gray(1, 0.02),
                               Materials.gray(1, 0.1), Materials.gray(1, 0)],
                         [0.14, 0.24, 0.34, 0.37, 0.44], from: CGPoint(x: c.x - w, y: c.y + w), to: CGPoint(x: c.x + w, y: c.y - w))
        DiscKit.ring(ctx, c, w - 7, color: Materials.gray(0, 0.22), width: 5)
        ctx.restoreGState()
        DiscKit.metalRing(ctx, c, outer: w + 8, inner: w - 1, tint: s.metal)
        // Inscriptions sur le couvercle.
        Materials.text("PLATINE", in: ctx, center: CGPoint(x: c.x, y: c.y + (R + w + 8) / 2 - 1), size: 17, weight: .heavy,
                       color: s.ink, kern: 6)
        // Inscription cintrée : elle suit le bord du couvercle.
        DiscKit.curvedText(ctx, String(localized: "BALADEUR CD  ·  ANTI-CHOC 40 s"), center: c, radius: (R + w + 8) / 2, size: 8, color: s.ink)
    }

    private func drawRaisedLid(_ ctx: CGContext, in r: CGRect) {
        let s = style
        let oval = CGRect(x: r.minX + 2, y: r.minY + 8, width: r.width - 4, height: r.height - 12)
        for x in [r.midX - 52, r.midX + 38] {
            ctx.setFillColor(Materials.gray(0.12))
            ctx.fill(CGRect(x: x, y: r.minY, width: 14, height: 14))
        }
        DiscKit.gradientFill(ctx, CGPath(ellipseIn: oval.offsetBy(dx: 0, dy: -4), transform: nil),
                             [s.shellTop, s.shellBottom], [0, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
        // Dessous du couvercle : plastique sombre, hublot, butées.
        DiscKit.gradientFill(ctx, CGPath(ellipseIn: oval, transform: nil), [s.shellTop, s.shellBottom], [0, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
        let inner = oval.insetBy(dx: 7, dy: 4)
        let ww = inner.width * Self.windowRadius / Self.lidRadius, wh = inner.height * Self.windowRadius / Self.lidRadius
        let window = CGRect(x: r.midX - ww / 2, y: oval.midY - wh / 2, width: ww, height: wh)
        let ring = CGMutablePath()
        ring.addEllipse(in: inner)
        ring.addEllipse(in: window)
        DiscKit.gradientFill(ctx, ring, [Materials.gray(0.24), Materials.gray(0.07)], [0, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY), evenOdd: true)
        DiscKit.gradientFill(ctx, CGPath(ellipseIn: window, transform: nil),
                             [Materials.gray(0.8, 0.4), Materials.gray(0.3, 0.25), Materials.gray(0.6, 0.3)], [0, 0.55, 1],
                             from: CGPoint(x: window.minX, y: window.maxY), to: CGPoint(x: window.maxX, y: window.minY))
        ctx.setStrokeColor(Materials.rgb(s.metal.0 * 0.8, s.metal.1 * 0.8, s.metal.2 * 0.8))
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: window)
        ctx.setStrokeColor(Materials.gray(1, 0.3))
        ctx.setLineWidth(0.8)
        ctx.strokeEllipse(in: oval)
    }

    // MARK: Afficheur

    private func updateLCD() {
        let s = style
        let hasDisc = !state.title.isEmpty
        let now = CACurrentMediaTime()
        let number = DiscTrackCounter.shared.observe(title: state.title, artist: state.artist, now: now)
        let flashing = now < holdFlashUntil
        let line = state.artist.isEmpty ? state.title : state.title + " — " + state.artist
        let text = flashing ? String(localized: "HOLD : VERROUILLÉ") : lidOpen ? String(localized: "COUVERCLE OUVERT")
            : hasDisc ? DiscKit.marquee(line.uppercased(), width: 21, step: Motion.reduced ? 0 : ticks / 6) : String(localized: "PAS DE DISQUE")
        let signature = "\(number)|\(DiscKit.timeString(state.position))|\(text)|\(state.playing)|\(held)|\(Int(state.progress * 108))|\(state.duration > 0)|\(state.finish.rawValue)|\(k)"
        guard signature != lcdSignature else { return }
        lcdSignature = signature
        let g = Self.glass
        lcd.contents = image(of: g) { ctx in
            DiscKit.gradientFill(ctx, Materials.roundedRect(g, 6), [s.lcdTop, s.lcdBottom], [0, 1],
                                 from: CGPoint(x: 0, y: g.maxY), to: CGPoint(x: 0, y: g.minY))
            let ink = s.lcdInk, off = ink.copy(alpha: 0.11) ?? ink
            DiscKit.segments(ctx, number > 0 && hasDisc ? String(format: "%02d", number) : "  ",
                             at: CGPoint(x: g.minX + 7, y: g.minY + 18), height: 19, ink: ink)
            DiscKit.segments(ctx, hasDisc ? DiscKit.timeString(state.position) : "     ",
                             at: CGPoint(x: g.minX + 52, y: g.minY + 18), height: 19, ink: ink)
            // Témoins : lecture ou pause, verrou, pile.
            DiscKit.glyph(ctx, state.playing ? .play : .pause, at: CGPoint(x: g.minX + 10, y: g.maxY - 8), size: 6,
                          color: hasDisc ? ink : off)
            DiscKit.leftText(ctx, "HOLD", x: g.minX + 50, midY: g.maxY - 8, size: 7, color: held ? ink : off, bold: true)
            if held {
                ctx.setStrokeColor(ink)
                ctx.setLineWidth(0.8)
                ctx.stroke(CGRect(x: g.minX + 47, y: g.maxY - 13, width: 23, height: 10))
            }
            ctx.setStrokeColor(ink)
            ctx.setLineWidth(0.9)
            ctx.stroke(CGRect(x: g.maxX - 22, y: g.maxY - 11.5, width: 14, height: 7))
            ctx.setFillColor(ink)
            ctx.fill(CGRect(x: g.maxX - 8, y: g.maxY - 9.5, width: 2, height: 3))
            for i in 0..<3 { ctx.fill(CGRect(x: g.maxX - 20.5 + CGFloat(i) * 4, y: g.maxY - 10, width: 3, height: 4)) }
            DiscKit.leftText(ctx, text, x: g.minX + 6, midY: g.minY + 11, size: 8.6, color: ink, bold: true)
            for i in 0..<27 {
                let on = hasDisc && state.duration > 0 && Double(i) / 27 < state.progress
                ctx.setFillColor(on ? ink : off)
                ctx.fill(CGRect(x: g.minX + 9 + CGFloat(i) * 4, y: g.minY + 2.5, width: 3, height: 2.5))
            }
            ctx.saveGState()
            ctx.addPath(Materials.roundedRect(g, 6))
            ctx.clip()
            ctx.setFillColor(Materials.gray(0, 0.25))
            ctx.fill(CGRect(x: g.minX, y: g.maxY - 2, width: g.width, height: 2))
            ctx.addLines(between: [CGPoint(x: g.minX, y: g.maxY), CGPoint(x: g.minX + 58, y: g.maxY),
                                   CGPoint(x: g.minX + 36, y: g.minY), CGPoint(x: g.minX, y: g.minY)])
            ctx.closePath()
            ctx.setFillColor(Materials.gray(1, 0.08))
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    // MARK: État

    override func refresh() {
        if state.playing && !wasPlaying && lidOpen { setLid(open: false, animated: true) }
        wasPlaying = state.playing
        let hasDisc = !state.title.isEmpty
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        discLayer.isHidden = !hasDisc
        glint.isHidden = !hasDisc
        cap.isHidden = !hasDisc
        updateLCD()
        CATransaction.commit()
        setRunning(state.playing)
    }

    override func tick() {
        if state.playing { ticks += 1 }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateLCD()
        CATransaction.commit()
    }

    override func setRunning(_ running: Bool) { spin(discLayer, period: 1.5, running: running && !lidOpen) }

    // MARK: Commandes

    func setLid(open: Bool, animated: Bool) {
        guard open != lidOpen else { return }
        lidOpen = open
        applyLid(animated: animated)
        redrawLCD()
        setRunning(state.playing)
    }

    private func redrawLCD() {
        lcdSignature = ""
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateLCD()
        CATransaction.commit()
    }

    private func applyLid(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let step = animated && !Motion.reduced ? 0.2 : 0
        let (hide, show) = lidOpen ? (lid, lidUp) : (lidUp, lid)
        show.isHidden = false
        hide.discLidScale(0.001, delay: 0, duration: step, animated: animated)
        show.discLidScale(1, delay: step, duration: step, animated: animated)
        if step == 0 { hide.isHidden = true }
        CATransaction.commit()
    }

    private func nudge(_ l: CALayer, x: CGFloat = 0, y: CGFloat = 0) {
        let a = CAKeyframeAnimation(keyPath: "position")
        let p = l.position
        a.values = [p, CGPoint(x: p.x + x * k, y: p.y + y * k), CGPoint(x: p.x + x * k, y: p.y + y * k), p].map { NSValue(point: $0) }
        a.keyTimes = [0, 0.25, 0.65, 1]
        a.duration = 0.24
        l.add(a, forKey: "press")
        UISound.play(.click)
    }

    /// Le curseur HOLD : tant qu'il est engagé, le levier et le clavier ne commandent plus rien.
    func toggleHold() {
        held.toggle()
        holdFlashUntil = 0
        placeHoldKnob(animated: true)
        UISound.play(.click)
        redrawLCD()
    }

    /// Le loquet est mécanique : il ouvre même lorsque HOLD est engagé.
    func pressOpen() {
        nudge(latch, x: 6)
        if !lidOpen && state.playing { onAction?(.playPause) }
        UISound.play(lidOpen ? .close : .open)
        setLid(open: !lidOpen, animated: true)
    }

    /// Manœuvre du levier : sans effet (et signalée au LCD) si HOLD est engagé.
    func pressLever(_ action: Action) {
        nudge(lever, x: action == .previous ? -16 : action == .next ? 16 : 0, y: action == .playPause ? -3 : 0)
        guard !held else {
            holdFlashUntil = CACurrentMediaTime() + 1.2
            redrawLCD()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in self?.redrawLCD() }
            return
        }
        if action == .previous { DiscTrackCounter.shared.pressedPrevious(now: CACurrentMediaTime()) }
        if action == .next { DiscTrackCounter.shared.pressedNext() }
        if lidOpen { setLid(open: false, animated: true) }
        onAction?(action)
    }

    override func mouseDown(with event: NSEvent) {
        let p = gridPoint(event)
        if let hit = buttons.first(where: { $0.1.contains(p) }) { pressLever(hit.0) }
        else if Self.holdSlot.insetBy(dx: -4, dy: -6).contains(p) { toggleHold() }
        else if Self.latchBox.contains(p) { pressOpen() }
        else if lidOpen && p.y > Self.hingeY && abs(p.x - Self.center.x) < Self.lidRadius { pressOpen() }
        else if let i = Self.volumeRects.firstIndex(where: { $0.insetBy(dx: -4, dy: 0).contains(p) }) {
            nudge(volume[i], x: 3) // décoratif : le son se règle sur le Mac
        } else { super.mouseDown(with: event) }
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [(String(localized: "Lecture ou pause"), Action.playPause), ("Suivant", .next), (String(localized: "Précédent"), .previous)].map { name, action in
            NSAccessibilityCustomAction(name: name) { [weak self] in self?.pressLever(action); return true }
        } + [
            NSAccessibilityCustomAction(name: String(localized: "Ouvrir ou fermer le couvercle")) { [weak self] in self?.pressOpen(); return true },
            NSAccessibilityCustomAction(name: String(localized: "Verrou HOLD")) { [weak self] in self?.toggleHold(); return true },
        ]
    }
}
