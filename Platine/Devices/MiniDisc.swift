import AppKit
import SwiftUI

/// Lecteur à minidisque : boîtier métal, cartouche à volet sous le hublot, molette sur le flanc,
/// afficheur d'une ligne et télécommande filaire.
final class MiniDiscView: DeckView {
    override class var design: CGSize { CGSize(width: 460, height: 350) }

    enum Key: Equatable { case previous, playPause, next, stop, open, jog, remotePrevious, remotePlay, remoteNext }

    private static let face = CGRect(x: 16, y: 34, width: 306, height: 274)
    private static let window = CGRect(x: 58, y: 116, width: 222, height: 178)
    private static let cartridge = CGRect(x: 75, y: 121, width: 188, height: 168)
    private static let discCentre = CGPoint(x: 169, y: 206)
    private static let discRadius: CGFloat = 76
    private static let slot = CGRect(x: 225, y: 186, width: 34, height: 56)
    private static let lcd = CGRect(x: 30, y: 76, width: 278, height: 30)
    private static let pitch: CGFloat = 2.6
    private static let lcdColumns = 103
    static let jogRect = CGRect(x: 320, y: 130, width: 22, height: 92)
    private static let remote = CGRect(x: 366, y: 28, width: 76, height: 222)
    private static let remoteLCD = CGRect(x: 376, y: 176, width: 56, height: 30)
    private static let remotePlayCentre = CGPoint(x: 404, y: 134)

    private(set) var ejected = false
    private var clock = PocketClock()
    private let well = CALayer()
    private let cartridgeLayer = CALayer()
    private let disc = CALayer()
    private let discSheen = CALayer()
    private let shell = CALayer()
    private let shutter = CALayer()
    private let shutterClip = CALayer()
    private let glass = CALayer()
    private let dotsLayer = CALayer()
    private let remoteDots = CALayer()
    private let ribs = CALayer()
    private let ribsClip = CALayer()
    private let ribsShade = CAGradientLayer()
    private let press = CALayer()
    private var lastDots: PocketDots?
    private var lastRemote: PocketDots?
    private var lastTitle: String?
    private var wasPlaying = false
    private var step = 0
    private var ribOffset: CGFloat = 0
    private var pending: Double?
    private var send: DispatchWorkItem?
    private var jog: (y: CGFloat, travelled: CGFloat, moved: Bool)?

    private static func keyRect(_ i: Int) -> CGRect { CGRect(x: 32 + CGFloat(i) * 46, y: 44, width: 40, height: 21) }
    private static let openRect = CGRect(x: 238, y: 46, width: 68, height: 17)

    override var buttons: [(Action, CGRect)] {
        let c = Self.remotePlayCentre
        return [(.previous, Self.keyRect(0)), (.playPause, Self.keyRect(1)), (.next, Self.keyRect(2)),
                (.playPause, CGRect(x: c.x - 19, y: c.y - 19, width: 38, height: 38)),
                (.previous, CGRect(x: 376, y: 76, width: 26, height: 28)), (.next, CGRect(x: 406, y: 76, width: 26, height: 28))]
    }

    private struct Skin {
        let metal: [CGFloat]                       // non utilisé pour le noyer
        let base: PocketKit.RGB, edge: PocketKit.RGB
        let key: (PocketKit.RGB, PocketKit.RGB)
        let ink: PocketKit.RGB, engraving: PocketKit.RGB
        let cart: PocketKit.RGB
        let lcd: (PocketKit.RGB, PocketKit.RGB), dots: PocketKit.RGB
    }

    private var skin: Skin {
        switch state.finish {
        case .satin:
            return Skin(metal: [], base: (0.14, 0.15, 0.17), edge: (0.05, 0.053, 0.06),
                        key: ((0.34, 0.36, 0.39), (0.13, 0.14, 0.16)), ink: (0.90, 0.91, 0.93), engraving: (0.66, 0.68, 0.72),
                        cart: (0.36, 0.40, 0.47), lcd: ((0.55, 0.66, 0.62), (0.42, 0.53, 0.50)), dots: (0.04, 0.09, 0.08))
        case .walnut:
            return Skin(metal: [], base: (0.32, 0.19, 0.11), edge: (0.14, 0.08, 0.045),
                        key: ((0.95, 0.80, 0.50), (0.58, 0.41, 0.18)), ink: (0.22, 0.13, 0.04), engraving: (0.95, 0.81, 0.54),
                        cart: (0.86, 0.56, 0.16), lcd: ((0.98, 0.72, 0.32), (0.86, 0.56, 0.18)), dots: (0.16, 0.07, 0.01))
        case .aluminium:
            return Skin(metal: [], base: (0.76, 0.77, 0.79), edge: (0.42, 0.44, 0.47),
                        key: ((0.95, 0.96, 0.97), (0.66, 0.68, 0.71)), ink: (0.12, 0.13, 0.16), engraving: (0.17, 0.18, 0.21),
                        cart: (0.16, 0.45, 0.82), lcd: ((0.70, 0.77, 0.64), (0.57, 0.65, 0.52)), dots: (0.06, 0.11, 0.07))
        case .ivory:
            return Skin(metal: [], base: (0.93, 0.90, 0.82), edge: (0.62, 0.57, 0.47),
                        key: ((0.95, 0.38, 0.22), (0.72, 0.18, 0.08)), ink: (1.0, 0.96, 0.90), engraving: (0.42, 0.33, 0.23),
                        cart: (0.90, 0.24, 0.16), lcd: ((0.80, 0.84, 0.76), (0.68, 0.73, 0.65)), dots: (0.10, 0.11, 0.09))
        }
    }

    override func buildLayers() {
        well.masksToBounds = true
        cartridgeLayer.addSublayer(disc)
        cartridgeLayer.addSublayer(discSheen)
        cartridgeLayer.addSublayer(shell)
        shutterClip.masksToBounds = true
        shutterClip.addSublayer(shutter)
        cartridgeLayer.addSublayer(shutterClip)
        well.addSublayer(cartridgeLayer)
        layer?.addSublayer(well)
        layer?.addSublayer(glass)
        layer?.addSublayer(dotsLayer)
        layer?.addSublayer(remoteDots)
        ribsClip.masksToBounds = true
        ribsClip.addSublayer(ribs)
        ribsClip.addSublayer(ribsShade)
        layer?.addSublayer(ribsClip)
        press.isHidden = true
        layer?.addSublayer(press)
    }

    // MARK: Décor

    private func metal(_ ctx: CGContext, _ path: CGPath, _ r: CGRect, seed: UInt64) {
        let s = skin
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        switch state.finish {
        case .walnut: Materials.fill(ctx, r, finish: .walnut, seed: seed)
        case .aluminium: Materials.fill(ctx, r, finish: .aluminium, seed: seed)
        case .satin:
            Materials.fill(ctx, r, finish: .satin, seed: seed)
            Materials.linear(ctx, [Materials.rgb(0.35, 0.40, 0.50, 0.20), Materials.gray(0, 0), Materials.rgb(0.35, 0.40, 0.50, 0.12),
                                   Materials.gray(0, 0.2)], [0, 0.35, 0.62, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
        case .ivory:
            Materials.linear(ctx, [PocketKit.color((0.97, 0.95, 0.89)), PocketKit.color(s.base), PocketKit.color((0.84, 0.80, 0.70))],
                             [0, 0.6, 1], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
            Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.6), Materials.gray(1, 0), Materials.gray(1, 0),
                                   Materials.gray(1, 0.3), Materials.gray(1, 0)], [0.10, 0.17, 0.24, 0.62, 0.64, 0.66],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
        }
        ctx.restoreGState()
    }

    override func drawBody(_ ctx: CGContext) {
        let s = skin, light = state.finish.isLight
        let r = Self.face
        let face = Materials.roundedRect(r, 22)

        drawCable(ctx)

        // Flanc droit : la chape de la molette.
        let cheek = Materials.roundedRect(Self.jogRect.insetBy(dx: -3, dy: -7).offsetBy(dx: -2, dy: 0), 6)
        PocketKit.solid(ctx, cheek, PocketKit.color(s.edge), shadow: (CGSize(width: 2, height: -5), 8, 0.45))
        // Prise de la télécommande, sur le dessus.
        let jack = CGRect(x: 262, y: 310, width: 26, height: 10)
        PocketKit.fill(ctx, Materials.roundedRect(jack, 2), [Materials.gray(0.35), Materials.gray(0.9), Materials.gray(0.4)],
                       [0, 0.35, 1], from: CGPoint(x: jack.minX, y: jack.midY), to: CGPoint(x: jack.maxX, y: jack.midY))

        // Épaisseur.
        var back = CGAffineTransform(translationX: 6, y: -10)
        PocketKit.solid(ctx, face.copy(using: &back)!, PocketKit.color(s.edge), shadow: (CGSize(width: 3, height: -7), 14, 0.5))
        for i in stride(from: 9, through: 1, by: -1) {
            let t = CGFloat(i) / 9
            var move = CGAffineTransform(translationX: 6 * t, y: -10 * t)
            let mix = { (a: CGFloat, b: CGFloat) in a * (1 - t) + b * t }
            PocketKit.solid(ctx, face.copy(using: &move)!, Materials.rgb(mix(s.base.0, s.edge.0), mix(s.base.1, s.edge.1),
                                                                        mix(s.base.2, s.edge.2)))
        }
        // Joint entre couvercle et fond.
        var seam = CGAffineTransform(translationX: 3, y: -5)
        ctx.saveGState()
        ctx.addPath(face)
        ctx.addRect(CGRect(origin: .zero, size: Self.design))
        ctx.clip(using: .evenOdd)
        PocketKit.stroke(ctx, face.copy(using: &seam)!, Materials.gray(0, light ? 0.25 : 0.55), 1)
        ctx.restoreGState()

        metal(ctx, face, r, seed: 23)
        PocketKit.bevel(ctx, face, width: 4.5, light: light ? 0.95 : 0.4, dark: light ? 0.28 : 0.52)
        PocketKit.stroke(ctx, face, Materials.gray(0, 0.4), 0.8)

        // Encadrement du hublot : un anneau usiné.
        let w = Self.window
        let frame = Materials.roundedRect(w.insetBy(dx: -6, dy: -6), 20)
        PocketKit.fill(ctx, frame, [Materials.gray(0, 0.5), Materials.gray(1, light ? 0.55 : 0.28)], [0, 1],
                       from: CGPoint(x: w.minX, y: w.maxY), to: CGPoint(x: w.maxX, y: w.minY))
        PocketKit.solid(ctx, Materials.roundedRect(w.insetBy(dx: -3, dy: -3), 17), Materials.gray(0.04))
        drawBay(ctx)

        // Inscriptions.
        let ink = PocketKit.color(s.engraving), lip = Materials.gray(light ? 1 : 0, 0.7)
        ctx.saveGState()
        ctx.translateBy(x: 36, y: 205)
        ctx.rotate(by: .pi / 2)
        PocketKit.engraved("PLATINE", in: ctx, CGRect(x: -80, y: -8, width: 160, height: 16),
                           font: PocketKit.font("Futura-Medium", 13), ink: ink, lip: lip, kern: 6)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.translateBy(x: 302, y: 236)
        ctx.rotate(by: -.pi / 2)
        PocketKit.engraved(String(localized: "ENREGISTREUR MAGNÉTO-OPTIQUE"), in: ctx, CGRect(x: -70, y: -5, width: 140, height: 10),
                           font: PocketKit.font("DINAlternate-Bold", 6.5), ink: ink, lip: lip, kern: 0.8)
        ctx.restoreGState()
        // Flèche de la molette.
        PocketKit.engraved("◂◂  ▸▸", in: ctx, CGRect(x: 276, y: 126, width: 40, height: 10),
                           font: PocketKit.font("DINAlternate-Bold", 8), ink: ink, lip: lip)

        drawLCDGlass(ctx)
        drawKeys(ctx)
        drawRemote(ctx)
    }

    /// Le fond du logement : rails, moteur à ergots et lentille du bloc optique.
    private func drawBay(_ ctx: CGContext) {
        let c = Self.discCentre, w = Self.window
        for x in [Self.cartridge.minX - 6, Self.cartridge.maxX + 2] {
            PocketKit.fill(ctx, Materials.roundedRect(CGRect(x: x, y: w.minY + 10, width: 4, height: w.height - 20), 2),
                           [Materials.gray(0.34), Materials.gray(0.12)], [0, 1], from: CGPoint(x: x, y: c.y), to: CGPoint(x: x + 4, y: c.y))
        }
        PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, Self.discRadius + 2), transform: nil), Materials.gray(0.16), 2)
        let motor = CGPath(ellipseIn: PocketKit.ellipse(c, 19), transform: nil)
        PocketKit.fill(ctx, motor, [Materials.gray(0.55), Materials.gray(0.16)], [0, 1],
                       from: CGPoint(x: c.x - 12, y: c.y + 16), to: CGPoint(x: c.x + 12, y: c.y - 16))
        for i in 0..<3 {
            let a = CGFloat(i) * 2 * .pi / 3 + 0.5
            PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(CGPoint(x: c.x + cos(a) * 11, y: c.y + sin(a) * 11), 3),
                                        transform: nil), Materials.gray(0.72))
        }
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, 4), transform: nil), Materials.gray(0.8))
        let pickup = CGRect(x: c.x + 30, y: c.y - 9, width: 40, height: 18)
        PocketKit.solid(ctx, Materials.roundedRect(pickup, 3), Materials.gray(0.13))
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(CGPoint(x: pickup.midX, y: pickup.midY), 6), transform: nil),
                        Materials.rgb(0.25, 0.12, 0.45))
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(CGPoint(x: pickup.midX - 2, y: pickup.midY + 2), 1.8), transform: nil),
                        Materials.gray(1, 0.7))
    }

    private func drawLCDGlass(_ ctx: CGContext) {
        let s = skin, r = Self.lcd
        PocketKit.solid(ctx, Materials.roundedRect(r.insetBy(dx: -2.5, dy: -2.5), 7), Materials.gray(0, 0.6))
        let p = Materials.roundedRect(r, 5)
        PocketKit.fill(ctx, p, [PocketKit.color(s.lcd.0), PocketKit.color(s.lcd.1)], [0, 1],
                       from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
        PocketDots(width: Self.lcdColumns, height: 9)
            .drawGhost(ctx, origin: Self.dotsOrigin, pitch: Self.pitch, color: PocketKit.color(s.dots, 0.065))
        PocketKit.fill(ctx, p, [Materials.gray(0, 0.35), Materials.gray(0, 0)], [0, 1],
                       from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.maxY - 8))
        PocketKit.stroke(ctx, p, Materials.gray(0, 0.55), 1)
    }

    private static var dotsOrigin: CGPoint {
        CGPoint(x: lcd.midX - CGFloat(lcdColumns) * pitch / 2, y: lcd.midY - 9 * pitch / 2)
    }

    private func drawKeys(_ ctx: CGContext) {
        let s = skin
        let icons: [PocketKit.Icon] = [.previous, .playPause, .next, .stop]
        for (i, icon) in icons.enumerated() {
            let r = Self.keyRect(i)
            let p = Materials.roundedRect(r, 10.5)
            PocketKit.solid(ctx, Materials.roundedRect(r.insetBy(dx: -2, dy: -2), 12.5), Materials.gray(0, 0.55))
            PocketKit.solid(ctx, p, PocketKit.color(s.key.1), shadow: (CGSize(width: 0.5, height: -2.5), 3, 0.6))
            PocketKit.fill(ctx, p, [PocketKit.color(s.key.0), PocketKit.color(s.key.1)], [0, 1],
                           from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
            PocketKit.bevel(ctx, p, width: 1.4, light: 0.6, dark: 0.35)
            PocketKit.solid(ctx, PocketKit.icon(icon, center: CGPoint(x: r.midX, y: r.midY), size: 8.5), PocketKit.color(s.ink))
        }
        // Loquet d'ouverture.
        let o = Self.openRect
        PocketKit.solid(ctx, Materials.roundedRect(o.insetBy(dx: -2, dy: -2), 6), Materials.gray(0, 0.55))
        PocketKit.fill(ctx, Materials.roundedRect(o, 4), [Materials.gray(0.93), Materials.gray(0.55), Materials.gray(0.74)],
                       [0, 0.6, 1], from: CGPoint(x: o.midX, y: o.maxY), to: CGPoint(x: o.midX, y: o.minY))
        PocketKit.text("OPEN ▸", in: ctx, o, font: PocketKit.font("DINAlternate-Bold", 9), color: Materials.gray(0.14),
                       align: .center, kern: 1.2)
    }

    /// Le fil, de la prise du dessus à la télécommande.
    private func drawCable(_ ctx: CGContext) {
        let cable = CGMutablePath()
        cable.move(to: CGPoint(x: 275, y: 316))
        cable.addCurve(to: CGPoint(x: 340, y: 322), control1: CGPoint(x: 276, y: 346), control2: CGPoint(x: 318, y: 346))
        cable.addCurve(to: CGPoint(x: 404, y: 252), control1: CGPoint(x: 366, y: 292), control2: CGPoint(x: 404, y: 318))
        ctx.setLineCap(.round)
        ctx.saveGState()
        let scaleNow = ctx.ctm.a
        ctx.setShadow(offset: CGSize(width: 1 * scaleNow, height: -5 * scaleNow), blur: 5 * scaleNow, color: Materials.gray(0, 0.45))
        PocketKit.stroke(ctx, cable, Materials.gray(0.07), 4.6)
        ctx.restoreGState()
        PocketKit.stroke(ctx, cable, Materials.gray(1, 0.22), 1.2)
        // Fiches et manchons.
        for r in [CGRect(x: 267, y: 318, width: 16, height: 14), CGRect(x: 397, y: 247, width: 14, height: 18)] {
            PocketKit.fill(ctx, Materials.roundedRect(r, 4), [Materials.gray(0.06), Materials.gray(0.34), Materials.gray(0.08)],
                           [0, 0.35, 1], from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
        }
        ctx.setLineCap(.butt)
    }

    private func drawRemote(_ ctx: CGContext) {
        let s = skin, r = Self.remote, light = state.finish.isLight
        let p = Materials.roundedRect(r, 30)
        var back = CGAffineTransform(translationX: 4, y: -7)
        PocketKit.solid(ctx, p.copy(using: &back)!, PocketKit.color(s.edge), shadow: (CGSize(width: 3, height: -6), 10, 0.5))
        for i in stride(from: 6, through: 1, by: -1) {
            var move = CGAffineTransform(translationX: 4 * CGFloat(i) / 7, y: -CGFloat(i))
            PocketKit.solid(ctx, p.copy(using: &move)!, Materials.rgb(s.edge.0 * 1.15, s.edge.1 * 1.15, s.edge.2 * 1.15))
        }
        metal(ctx, p, r, seed: 61)
        PocketKit.fill(ctx, p, [Materials.gray(0, 0.18), Materials.gray(1, light ? 0.35 : 0.14), Materials.gray(1, 0),
                       Materials.gray(0, 0.3)], [0, 0.22, 0.55, 1], from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
        PocketKit.bevel(ctx, p, width: 3, light: light ? 0.9 : 0.4, dark: light ? 0.25 : 0.45)
        PocketKit.stroke(ctx, p, Materials.gray(0, 0.4), 0.8)

        let l = Self.remoteLCD
        PocketKit.solid(ctx, Materials.roundedRect(l.insetBy(dx: -2, dy: -2), 6), Materials.gray(0, 0.65))
        PocketKit.fill(ctx, Materials.roundedRect(l, 4), [PocketKit.color(s.lcd.0), PocketKit.color(s.lcd.1)], [0, 1],
                       from: CGPoint(x: l.midX, y: l.maxY), to: CGPoint(x: l.midX, y: l.minY))

        // Touche ronde de lecture, puis bascule précédent / suivant.
        let c = Self.remotePlayCentre
        let round = CGPath(ellipseIn: PocketKit.ellipse(c, 19), transform: nil)
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, 21.5), transform: nil), Materials.gray(0, 0.5))
        PocketKit.solid(ctx, round, PocketKit.color(s.key.1), shadow: (CGSize(width: 1, height: -3), 4, 0.6))
        PocketKit.fill(ctx, round, [PocketKit.color(s.key.0), PocketKit.color(s.key.1)], [0, 1],
                       from: CGPoint(x: c.x - 10, y: c.y + 18), to: CGPoint(x: c.x + 10, y: c.y - 18))
        PocketKit.bevel(ctx, round, width: 1.6, light: 0.6, dark: 0.35)
        PocketKit.solid(ctx, PocketKit.icon(.playPause, center: c, size: 11), PocketKit.color(s.ink))

        let rocker = CGRect(x: 376, y: 78, width: 56, height: 24)
        let rp = Materials.roundedRect(rocker, 12)
        PocketKit.solid(ctx, Materials.roundedRect(rocker.insetBy(dx: -2, dy: -2), 14), Materials.gray(0, 0.5))
        PocketKit.fill(ctx, rp, [PocketKit.color(s.key.0), PocketKit.color(s.key.1)], [0, 1],
                       from: CGPoint(x: rocker.midX, y: rocker.maxY), to: CGPoint(x: rocker.midX, y: rocker.minY))
        PocketKit.bevel(ctx, rp, width: 1.4, light: 0.6, dark: 0.35)
        PocketKit.solid(ctx, CGPath(rect: CGRect(x: rocker.midX - 0.6, y: rocker.minY + 4, width: 1.2, height: 16), transform: nil),
                        Materials.gray(0, 0.4))
        PocketKit.solid(ctx, PocketKit.icon(.previous, center: CGPoint(x: rocker.minX + 15, y: rocker.midY), size: 8),
                        PocketKit.color(s.ink))
        PocketKit.solid(ctx, PocketKit.icon(.next, center: CGPoint(x: rocker.maxX - 15, y: rocker.midY), size: 8),
                        PocketKit.color(s.ink))
        PocketKit.engraved("PLATINE", in: ctx, CGRect(x: r.minX, y: 48, width: r.width, height: 11),
                           font: PocketKit.font("Futura-Medium", 8), ink: PocketKit.color(s.engraving),
                           lip: Materials.gray(light ? 1 : 0, 0.7), kern: 2.5)
    }

    // MARK: Pièces mobiles

    override func layoutParts() {
        lastDots = nil
        lastRemote = nil
        let s = skin
        let w = Self.window
        well.frame = scaled(w)
        well.cornerRadius = 15 * k
        // Éjectée, la cartouche dépasse du boîtier : plus de découpe.
        well.masksToBounds = !ejected
        let cart = Self.cartridge.offsetBy(dx: -w.minX, dy: -w.minY)
        cartridgeLayer.bounds = CGRect(origin: .zero, size: scaled(cart).size)
        placeCartridge()

        let c = Self.cartridge
        func inCart(_ r: CGRect) -> CGRect { scaled(r.offsetBy(dx: -c.minX, dy: -c.minY)) }
        let discBox = PocketKit.ellipse(Self.discCentre, Self.discRadius)
        disc.bounds = CGRect(origin: .zero, size: scaled(discBox).size)
        disc.position = CGPoint(x: inCart(discBox).midX, y: inCart(discBox).midY)
        disc.contents = Materials.image(disc.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            drawDisc(ctx)
        }
        discSheen.frame = inCart(discBox)
        discSheen.contents = Materials.image(discSheen.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            drawSheen(ctx)
        }
        shell.frame = cartridgeLayer.bounds
        shell.contents = Materials.image(shell.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -c.minX, y: -c.minY)
            drawCartridge(ctx, s)
        }

        // Volet métallique : coulisse vers le bas et découvre la fenêtre du disque.
        let slot = Self.slot
        shutterClip.frame = inCart(CGRect(x: slot.minX - 3, y: c.minY + 8, width: slot.width + 6, height: c.height - 16))
        let size = CGSize(width: slot.width + 6, height: slot.height + 8)
        shutter.bounds = CGRect(origin: .zero, size: CGSize(width: size.width * k, height: size.height * k))
        shutter.anchorPoint = .zero
        shutter.contents = Materials.image(shutter.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            let r = CGRect(origin: .zero, size: size)
            let p = Materials.roundedRect(r.insetBy(dx: 0.5, dy: 0.5), 2)
            PocketKit.fill(ctx, p, [Materials.gray(0.92), Materials.gray(0.62), Materials.gray(0.80), Materials.gray(0.50)],
                           [0, 0.35, 0.65, 1], from: CGPoint(x: 0, y: r.height), to: CGPoint(x: r.width, y: 0))
            var random = SeededRandom(seed: 8)
            for _ in 0..<160 {
                ctx.setFillColor(Materials.gray(random.next() < 0.5 ? 0.3 : 1, 0.12))
                ctx.fill(CGRect(x: 0, y: CGFloat(random.next()) * r.height, width: r.width, height: 0.4))
            }
            PocketKit.bevel(ctx, p, width: 1.2, light: 0.8, dark: 0.4)
            PocketKit.text("▼", in: ctx, CGRect(x: 0, y: 8, width: r.width, height: 10),
                           font: PocketKit.font("DINAlternate-Bold", 7), color: Materials.gray(0.25), align: .center)
        }
        placeShutter()

        glass.frame = scaled(w)
        glass.isHidden = ejected
        glass.contents = Materials.image(glass.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            let r = CGRect(origin: .zero, size: w.size)
            let clip = Materials.roundedRect(r, 15)
            ctx.addPath(clip)
            ctx.clip()
            Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.13), Materials.gray(1, 0.03), Materials.gray(1, 0),
                                   Materials.gray(1, 0.07), Materials.gray(1, 0)], [0.46, 0.55, 0.66, 0.70, 0.73, 0.77],
                             from: .zero, to: CGPoint(x: r.width, y: r.height))
            // Ombre portée du cadre sur le fond du hublot.
            Materials.linear(ctx, [Materials.gray(0, 0.55), Materials.gray(0, 0)], [0, 1],
                             from: CGPoint(x: 0, y: r.height), to: CGPoint(x: 0, y: r.height - 12))
            PocketKit.bevel(ctx, clip, width: 1.5, light: 0.1, dark: 0.3)
        }

        dotsLayer.frame = scaled(CGRect(origin: Self.dotsOrigin,
                                        size: CGSize(width: CGFloat(Self.lcdColumns) * Self.pitch, height: 9 * Self.pitch)))
        remoteDots.frame = scaled(Self.remoteLCD)

        // Molette : un rouleau strié vu de chant.
        ribsClip.frame = scaled(Self.jogRect)
        ribsClip.cornerRadius = 7 * k
        ribsClip.borderWidth = 0.8 * k
        ribsClip.borderColor = Materials.gray(0, 0.7)
        ribs.anchorPoint = .zero
        ribs.bounds = CGRect(x: 0, y: 0, width: Self.jogRect.width * k, height: (Self.jogRect.height + 16) * k)
        ribs.contents = Materials.image(ribs.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.setFillColor(PocketKit.color(s.key.1))
            ctx.fill(CGRect(x: 0, y: 0, width: Self.jogRect.width, height: Self.jogRect.height + 16))
            for y in stride(from: CGFloat(0), to: Self.jogRect.height + 16, by: 8) {
                ctx.setFillColor(PocketKit.color(s.key.0))
                ctx.fill(CGRect(x: 0, y: y, width: Self.jogRect.width, height: 4))
                ctx.setFillColor(Materials.gray(1, 0.45))
                ctx.fill(CGRect(x: 0, y: y + 3.2, width: Self.jogRect.width, height: 0.9))
                ctx.setFillColor(Materials.gray(0, state.finish == .aluminium ? 0.3 : 0.55))
                ctx.fill(CGRect(x: 0, y: y + 5, width: Self.jogRect.width, height: 2))
            }
        }
        placeRibs()
        ribsShade.frame = ribsClip.bounds
        ribsShade.colors = [Materials.gray(0, 0.75), Materials.gray(0, 0.0), Materials.gray(1, 0.25), Materials.gray(0, 0.05),
                            Materials.gray(0, 0.8)]
        ribsShade.locations = [0, 0.28, 0.68, 0.82, 1]
        ribsShade.startPoint = CGPoint(x: 0.5, y: 0)
        ribsShade.endPoint = CGPoint(x: 0.5, y: 1)

        press.backgroundColor = Materials.gray(0, 0.28)
    }

    private func drawDisc(_ ctx: CGContext) {
        let R = Self.discRadius, c = CGPoint(x: R, y: R)
        let whole = CGPath(ellipseIn: PocketKit.ellipse(c, R), transform: nil)
        PocketKit.fill(ctx, whole, [Materials.gray(0.34), Materials.gray(0.20)], [0, 1], from: CGPoint(x: 0, y: 2 * R), to: CGPoint(x: 2 * R, y: 0))
        for i in stride(from: CGFloat(26), to: R - 2, by: 1.7) {
            PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, i), transform: nil),
                             Materials.gray(Int(i) % 3 == 0 ? 1 : 0, 0.07), 0.6)
        }
        // Repères inscrits sur le disque : ils rendent la rotation visible.
        for (a, from, span, alpha) in [(0.3, 50.0, 0.9, 0.20), (2.6, 62.0, 0.5, 0.14), (4.4, 38.0, 1.1, 0.12)] {
            let arc = CGMutablePath()
            arc.addArc(center: c, radius: CGFloat(from), startAngle: CGFloat(a), endAngle: CGFloat(a + span), clockwise: false)
            PocketKit.stroke(ctx, arc, Materials.gray(1, CGFloat(alpha)), 5)
        }
        // Moyeu métallique à trois ergots.
        let hub = CGPath(ellipseIn: PocketKit.ellipse(c, 24), transform: nil)
        PocketKit.fill(ctx, hub, [Materials.gray(0.92), Materials.gray(0.52), Materials.gray(0.75)], [0, 0.55, 1],
                       from: CGPoint(x: c.x - 16, y: c.y + 20), to: CGPoint(x: c.x + 16, y: c.y - 20))
        PocketKit.stroke(ctx, hub, Materials.gray(0, 0.5), 0.8)
        for i in 0..<3 {
            let a = CGFloat(i) * 2 * .pi / 3 + 0.5
            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: a)
            PocketKit.solid(ctx, Materials.roundedRect(CGRect(x: -4, y: 10, width: 8, height: 10), 2), Materials.gray(0.12))
            ctx.restoreGState()
        }
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, 6), transform: nil), Materials.gray(0.1))
    }

    /// L'irisation reste fixe : c'est la lumière de la pièce, pas le disque.
    private func drawSheen(_ ctx: CGContext) {
        let R = Self.discRadius, c = CGPoint(x: R, y: R)
        let hues: [CGColor] = [Materials.rgb(1, 0.3, 0.4), Materials.rgb(1, 0.85, 0.3), Materials.rgb(0.3, 1, 0.6),
                               Materials.rgb(0.3, 0.6, 1), Materials.rgb(0.8, 0.4, 1)]
        ctx.saveGState()
        ctx.addPath(PocketKit.ring(c, outer: R, inner: 25))
        ctx.clip(using: .evenOdd)
        for base in [CGFloat(2.15), 2.15 + .pi] {
            let n = 40
            for i in 0..<n {
                let t = CGFloat(i) / CGFloat(n)
                let a = base + (t - 0.5) * 1.0
                let color = hues[min(Int(t * CGFloat(hues.count)), hues.count - 1)]
                let fade = sin(t * .pi)
                let wedge = CGMutablePath()
                wedge.move(to: c)
                wedge.addArc(center: c, radius: R, startAngle: a, endAngle: a + 0.04, clockwise: false)
                wedge.closeSubpath()
                PocketKit.solid(ctx, wedge, color.copy(alpha: 0.22 * fade)!)
            }
        }
        ctx.restoreGState()
    }

    /// Coque translucide de la cartouche, son étiquette écrite à la main.
    private func drawCartridge(_ ctx: CGContext, _ s: Skin) {
        let c = Self.cartridge
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: c.minX + 8, y: c.minY))
        outline.addArc(tangent1End: CGPoint(x: c.maxX, y: c.minY), tangent2End: CGPoint(x: c.maxX, y: c.maxY), radius: 8)
        outline.addArc(tangent1End: CGPoint(x: c.maxX, y: c.maxY), tangent2End: CGPoint(x: c.minX, y: c.maxY), radius: 8)
        // Coin coupé : le détrompeur.
        outline.addLine(to: CGPoint(x: c.minX + 16, y: c.maxY))
        outline.addLine(to: CGPoint(x: c.minX, y: c.maxY - 16))
        outline.addArc(tangent1End: CGPoint(x: c.minX, y: c.minY), tangent2End: CGPoint(x: c.maxX, y: c.minY), radius: 8)
        outline.closeSubpath()

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.addPath(CGPath(rect: Self.slot, transform: nil))
        ctx.clip(using: .evenOdd)
        PocketKit.fill(ctx, outline, [PocketKit.color(s.cart, 0.34), PocketKit.color(s.cart, 0.18), PocketKit.color(s.cart, 0.40)],
                       [0, 0.55, 1], from: CGPoint(x: c.minX, y: c.maxY), to: CGPoint(x: c.maxX, y: c.minY))
        // Épaisseur du plastique sur le pourtour et logement du disque.
        PocketKit.stroke(ctx, outline, PocketKit.color(s.cart, 0.65), 12)
        PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(Self.discCentre, Self.discRadius + 3), transform: nil),
                         Materials.gray(1, 0.28), 1.2)
        PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(Self.discCentre, Self.discRadius + 5), transform: nil),
                         Materials.gray(0, 0.3), 1.2)
        ctx.restoreGState()
        PocketKit.stroke(ctx, outline, Materials.gray(1, 0.5), 1.2)
        PocketKit.stroke(ctx, Materials.roundedRect(c.insetBy(dx: 6, dy: 6), 4), Materials.gray(1, 0.16), 0.8)
        for p in [CGPoint(x: c.minX + 10, y: c.minY + 10), CGPoint(x: c.maxX - 10, y: c.minY + 10),
                  CGPoint(x: c.maxX - 10, y: c.maxY - 10)] {
            Materials.screw(ctx, at: p, radius: 2.6, angle: p.x * 0.07)
        }
        // Fenêtre découverte par le volet : la surface du disque accroche la lumière.
        PocketKit.fill(ctx, CGPath(rect: Self.slot, transform: nil),
                       [Materials.rgb(0.75, 0.82, 1, 0.55), Materials.rgb(0.75, 1, 0.82, 0.32), Materials.rgb(1, 0.9, 0.6, 0.40),
                        Materials.rgb(1, 0.65, 0.8, 0.26)], [0, 0.34, 0.66, 1],
                       from: CGPoint(x: Self.slot.minX, y: Self.slot.maxY), to: CGPoint(x: Self.slot.maxX, y: Self.slot.minY))
        // Rails du volet et fenêtre.
        PocketKit.stroke(ctx, CGPath(rect: Self.slot, transform: nil), Materials.gray(0, 0.6), 1.4)
        for x in [Self.slot.minX - 2.5, Self.slot.maxX + 2.5] {
            PocketKit.stroke(ctx, CGPath(rect: CGRect(x: x, y: c.minY + 10, width: 0.1, height: c.height - 24), transform: nil),
                             Materials.gray(1, 0.3), 0.8)
        }
        // Étiquette.
        let label = CGRect(x: c.minX + 10, y: c.minY + 7, width: Self.slot.minX - c.minX - 16, height: 40)
        let lp = Materials.roundedRect(label, 3)
        PocketKit.solid(ctx, lp, PocketKit.color((0.95, 0.93, 0.86)), shadow: (CGSize(width: 0.5, height: -1), 2, 0.45))
        let art = CGRect(x: label.minX + 4, y: label.minY + 4, width: 32, height: 32)
        ctx.saveGState()
        ctx.clip(to: art)
        if let cg = state.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.draw(cg, in: art)
        } else {
            ctx.setFillColor(PocketKit.color(s.cart))
            ctx.fill(art)
            PocketKit.solid(ctx, CGPath(ellipseIn: art.insetBy(dx: 7, dy: 7), transform: nil), Materials.gray(1, 0.75))
            PocketKit.solid(ctx, CGPath(ellipseIn: art.insetBy(dx: 13, dy: 13), transform: nil), PocketKit.color(s.cart))
        }
        ctx.restoreGState()
        let ink = PocketKit.color((0.09, 0.11, 0.34))
        let text = CGRect(x: art.maxX + 5, y: label.minY, width: label.maxX - art.maxX - 8, height: label.height)
        ctx.setFillColor(PocketKit.color((0.35, 0.45, 0.72), 0.45))
        ctx.fill(CGRect(x: text.minX, y: label.minY + 19, width: text.width, height: 0.6))
        PocketKit.text(state.title.isEmpty ? String(localized: "Disque vierge") : state.title, in: ctx,
                       CGRect(x: text.minX, y: label.minY + 19, width: text.width, height: 19),
                       font: PocketKit.font("Noteworthy-Bold", 11.5), color: ink)
        PocketKit.text(state.artist, in: ctx, CGRect(x: text.minX, y: label.minY + 2, width: text.width, height: 17),
                       font: PocketKit.font("Noteworthy-Light", 9.5), color: ink)
        // Format et capacité, gravés dans le plastique.
        PocketKit.text("PLATINE  MO 80", in: ctx, CGRect(x: c.minX + 22, y: c.maxY - 17, width: 100, height: 12),
                       font: PocketKit.font("DINAlternate-Bold", 8), color: Materials.gray(1, 0.75), kern: 1.2)
    }

    private func placeCartridge() {
        let w = Self.window, c = Self.cartridge
        cartridgeLayer.position = scaled(CGPoint(x: c.midX - w.minX, y: c.midY - w.minY + (ejected ? 52 : 0)))
        cartridgeLayer.shadowOpacity = ejected ? 0.6 : 0
        cartridgeLayer.shadowRadius = 8 * k
        cartridgeLayer.shadowOffset = CGSize(width: 2 * k, height: -8 * k)
    }

    /// Fermé : sur la fenêtre ; ouvert : descendu en dessous.
    private func placeShutter(open: Bool? = nil) {
        let slot = Self.slot, c = Self.cartridge
        let isOpen = open ?? (!ejected && !state.title.isEmpty)
        let closedY = slot.minY - 4 - (c.minY + 8)
        shutter.position = CGPoint(x: 0, y: (closedY - (isOpen ? 60 : 0)) * k)
    }

    private func placeRibs() {
        ribs.position = CGPoint(x: 0, y: (ribOffset.truncatingRemainder(dividingBy: 8) - 8) * k)
    }

    // MARK: Affichage

    private func compose() -> PocketDots {
        var d = PocketDots(width: Self.lcdColumns, height: 9)
        if ejected {
            d.marquee(String(localized: "DISQUE EJECTE"), y: 1, clip: 0..<Self.lcdColumns, step: 0)
            return d
        }
        let live = pending ?? clock.now
        let known = state.duration > 0
        d.art(state.playing ? ["#....", "##...", "###..", "####.", "###..", "##...", "#...."]
                            : ["##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##"], at: 0, 0)
        let time = known || live > 0 ? PocketKit.time(live) : "-:--"
        d.text(time, x: 8, y: 0)
        let start = 8 + PocketDots.width(time) + 7
        d.fill(start - 4, 0, 1, 7)
        let line = state.title.isEmpty ? "VIDE" : state.title + (state.artist.isEmpty ? "" : " - " + state.artist)
        d.marquee(line, y: 0, clip: start..<Self.lcdColumns, step: Motion.reduced ? 0 : step, centered: false)
        if known {
            let p = min(max(live / state.duration, 0), 1)
            d.fill(0, 8, max(1, Int(Double(Self.lcdColumns) * p)), 1)
        }
        return d
    }

    private func composeRemote() -> PocketDots {
        var d = PocketDots(width: 29, height: 13)
        let live = pending ?? clock.now
        let time = ejected ? "OPEN" : (state.title.isEmpty ? "--:--" : PocketKit.time(live))
        let w = PocketDots.width(time)
        d.text(time, x: max(0, (29 - w) / 2), y: 0)
        if state.playing && !ejected {
            // Trois barres qui dansent : la lecture est en cours.
            for i in 0..<7 {
                let h = Motion.reduced ? 2 : 1 + abs((step / 3 + i * 3) % 7 - 3)
                d.fill(1 + i * 4, 13 - h, 3, h)
            }
        } else {
            d.fill(1, 12, 27, 1)
        }
        return d
    }

    private func redraw() {
        let s = skin
        let main = compose()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if main != lastDots, dotsLayer.bounds.width > 1 {
            lastDots = main
            dotsLayer.contents = Materials.image(dotsLayer.bounds.size, scale: scale) { ctx in
                ctx.scaleBy(x: k, y: k)
                main.draw(ctx, origin: .zero, pitch: Self.pitch, color: PocketKit.color(s.dots))
            }
        }
        let small = composeRemote()
        if small != lastRemote, remoteDots.bounds.width > 1 {
            lastRemote = small
            remoteDots.contents = Materials.image(remoteDots.bounds.size, scale: scale) { ctx in
                ctx.scaleBy(x: k, y: k)
                small.draw(ctx, origin: CGPoint(x: (Self.remoteLCD.width - 29 * 1.75) / 2, y: (Self.remoteLCD.height - 13 * 1.75) / 2),
                           pitch: 1.75, color: PocketKit.color(s.dots))
            }
        }
        CATransaction.commit()
    }

    override func refresh() {
        clock.sync(position: state.position, duration: state.duration, playing: state.playing)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Nouveau morceau : le volet se referme puis se rouvre.
        let changed = lastTitle != nil && lastTitle != state.title && !state.title.isEmpty
        lastTitle = state.title
        // La lecture reprend ailleurs (clavier, lecteur) : le disque est forcément remis.
        if ejected && state.playing && !wasPlaying {
            ejected = false
            well.masksToBounds = true
            glass.isHidden = false
            placeCartridge()
            spin(disc, period: 1.6, running: true)
        }
        wasPlaying = state.playing
        placeShutter()
        CATransaction.commit()
        if changed {
            step = 0
            if !Motion.reduced && !ejected {
                let slot = Self.slot, c = Self.cartridge
                let a = CAKeyframeAnimation(keyPath: "position.y")
                let open = shutter.position.y, closed = (slot.minY - 4 - (c.minY + 8)) * k
                a.values = [open, closed, closed, open]
                a.keyTimes = [0, 0.3, 0.6, 1]
                a.duration = 0.9
                shutter.add(a, forKey: "load")
            }
        }
        redraw()
    }

    override func tick() {
        step += 1
        if step % 2 == 0 || !state.playing { redraw() }
    }

    override func setRunning(_ running: Bool) {
        spin(disc, period: 1.6, running: running && !ejected)
    }

    // MARK: Commandes

    func key(at p: CGPoint) -> Key? {
        if Self.jogRect.insetBy(dx: -8, dy: -4).contains(p) { return .jog }
        if Self.openRect.insetBy(dx: -3, dy: -4).contains(p) { return .open }
        if Self.keyRect(3).insetBy(dx: -2, dy: -3).contains(p) { return .stop }
        let keys: [Key] = [.previous, .playPause, .next, .remotePlay, .remotePrevious, .remoteNext]
        for (key, button) in zip(keys, buttons) where button.1.contains(p) { return key }
        return nil
    }

    override func mouseDown(with event: NSEvent) { push(at: gridPoint(event)) }
    override func mouseDragged(with event: NSEvent) { slide(to: gridPoint(event)) }
    override func mouseUp(with event: NSEvent) { release() }

    func push(at p: CGPoint) {
        guard let key = key(at: p) else { return }
        if key == .jog {
            jog = (p.y, 0, false)
            return
        }
        UISound.play(.click)
        showPress(key)
        switch key {
        case .previous, .remotePrevious: onAction?(.previous)
        case .next, .remoteNext: onAction?(.next)
        case .playPause, .remotePlay:
            if ejected { toggleLid() }
            onAction?(.playPause)
        case .stop:
            pending = nil
            if state.playing { onAction?(.playPause) }
            seek(0)
        case .open: toggleLid()
        case .jog: break
        }
    }

    /// La molette : la faire rouler vers le haut avance, vers le bas recule.
    func slide(to p: CGPoint) {
        guard var j = jog else { return }
        let dy = p.y - j.y
        j.y = p.y
        j.travelled += dy
        if !j.moved, abs(j.travelled) > 3 {
            j.moved = true
            roll(j.travelled)
        } else if j.moved {
            roll(dy)
        }
        jog = j
    }

    func release() {
        press.isHidden = true
        guard let j = jog else { return }
        jog = nil
        if j.moved {
            commit()
        } else {
            UISound.play(.click)
            if ejected { toggleLid() }
            onAction?(.playPause)
        }
    }

    private func roll(_ distance: CGFloat) {
        ribOffset += distance
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeRibs()
        CATransaction.commit()
        guard state.duration > 0 else { return }
        pending = PocketKit.position(pending ?? clock.now, adding: Double(distance) * 0.6, duration: state.duration)
        redraw()
    }

    private func commit() {
        send?.cancel()
        guard let target = pending, state.duration > 0 else { pending = nil; return }
        pending = nil
        clock.sync(position: target, duration: state.duration, playing: state.playing)
        seek(target / state.duration)
        redraw()
    }

    override func scroll(by delta: CGFloat, at point: CGPoint) -> Bool {
        roll(delta * 5)
        send?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commit() }
        send = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        return true
    }

    private func toggleLid() {
        // Ouvrir arrête la lecture, comme sur un vrai lecteur.
        if !ejected && state.playing { onAction?(.playPause) }
        ejected.toggle()
        CATransaction.begin()
        CATransaction.setAnimationDuration(Motion.reduced ? 0 : 0.35)
        well.masksToBounds = !ejected
        glass.isHidden = ejected
        placeCartridge()
        placeShutter()
        CATransaction.commit()
        setRunning(state.playing)
        redraw()
    }

    private func showPress(_ key: Key) {
        let rect: CGRect, radius: CGFloat
        switch key {
        case .previous: rect = Self.keyRect(0); radius = 10.5
        case .playPause: rect = Self.keyRect(1); radius = 10.5
        case .next: rect = Self.keyRect(2); radius = 10.5
        case .stop: rect = Self.keyRect(3); radius = 10.5
        case .open: rect = Self.openRect; radius = 4
        case .remotePlay: rect = PocketKit.ellipse(Self.remotePlayCentre, 19); radius = 19
        case .remotePrevious: rect = CGRect(x: 376, y: 78, width: 28, height: 24); radius = 11
        case .remoteNext: rect = CGRect(x: 404, y: 78, width: 28, height: 24); radius = 11
        case .jog: return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        press.frame = scaled(rect)
        press.cornerRadius = radius * k
        press.isHidden = false
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in self?.press.isHidden = true }
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        (super.accessibilityCustomActions() ?? []) + [
            NSAccessibilityCustomAction(name: String(localized: "Ouvrir ou fermer le lecteur")) { [weak self] in self?.toggleLid(); return true },
        ]
    }
}
