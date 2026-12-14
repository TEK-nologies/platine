import AppKit
import IOKit.ps
import SwiftUI

// MARK: - Outils communs aux trois appareils de poche (molette, MiniDisc, clé)

/// Petites aides de dessin et de calcul partagées par les appareils de poche.
enum PocketKit {
    typealias RGB = (CGFloat, CGFloat, CGFloat)

    static func color(_ c: RGB, _ a: CGFloat = 1) -> CGColor { Materials.rgb(c.0, c.1, c.2, a) }
    static func ns(_ c: RGB, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: a) }

    /// Écart signé entre deux angles (radians), ramené dans ]-π, π].
    static func angleDelta(from a: CGFloat, to b: CGFloat) -> CGFloat {
        var d = (b - a).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi }
        if d <= -.pi { d += 2 * .pi }
        return d
    }

    /// Nouvelle position (secondes) après `delta` secondes, bornée au morceau.
    static func position(_ current: Double, adding delta: Double, duration: Double) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(current + delta, 0), duration)
    }

    static func time(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func font(_ name: String, _ size: CGFloat, fallback: NSFont.Weight = .semibold) -> NSFont {
        NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size, weight: fallback)
    }

    /// Texte sur une ligne dans `rect` (centré en hauteur), tronqué par des points de suspension.
    static func text(_ string: String, in ctx: CGContext, _ rect: CGRect, font: NSFont, color: CGColor,
                     align: NSTextAlignment = .left, kern: CGFloat = 0) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        let s = NSAttributedString(string: string, attributes: [
            .font: font, .foregroundColor: NSColor(cgColor: color) ?? .white, .kern: kern, .paragraphStyle: style,
        ])
        let h = ceil(s.size().height)
        s.draw(with: CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h),
               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Inscription gravée : un liseré clair décalé d'un point sous l'encre.
    static func engraved(_ string: String, in ctx: CGContext, _ rect: CGRect, font: NSFont, ink: CGColor, lip: CGColor,
                         align: NSTextAlignment = .center, kern: CGFloat = 0) {
        text(string, in: ctx, rect.offsetBy(dx: 0, dy: -0.7), font: font, color: lip, align: align, kern: kern)
        text(string, in: ctx, rect, font: font, color: ink, align: align, kern: kern)
    }

    static func ellipse(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2) }

    static func ring(_ c: CGPoint, outer: CGFloat, inner: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.addEllipse(in: ellipse(c, outer))
        p.addEllipse(in: ellipse(c, inner))
        return p
    }

    /// Dégradé découpé dans une forme.
    static func fill(_ ctx: CGContext, _ path: CGPath, _ colors: [CGColor], _ stops: [CGFloat],
                     from: CGPoint, to: CGPoint, evenOdd: Bool = false) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip(using: evenOdd ? .evenOdd : .winding)
        Materials.linear(ctx, colors, stops, from: from, to: to)
        ctx.restoreGState()
    }

    static func solid(_ ctx: CGContext, _ path: CGPath, _ color: CGColor, shadow: (CGSize, CGFloat, CGFloat)? = nil) {
        ctx.saveGState()
        if let (offset, blur, alpha) = shadow {
            // Les ombres CoreGraphics ignorent la matrice : on les met à l'échelle nous-mêmes.
            let t = ctx.ctm
            let s = (t.a * t.a + t.b * t.b).squareRoot()
            ctx.setShadow(offset: CGSize(width: offset.width * s, height: offset.height * s), blur: blur * s,
                          color: Materials.gray(0, alpha))
        }
        ctx.addPath(path)
        ctx.setFillColor(color)
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func stroke(_ ctx: CGContext, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.strokePath()
    }

    /// Liseré de chanfrein : clair en haut à gauche, sombre en bas à droite.
    static func bevel(_ ctx: CGContext, _ path: CGPath, width: CGFloat, light: CGFloat, dark: CGFloat) {
        let box = path.boundingBox
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.addPath(path)
        ctx.setLineWidth(width * 2)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(1, light), Materials.gray(1, light * 0.15), Materials.gray(0, dark * 0.3),
                               Materials.gray(0, dark)], [0, 0.4, 0.62, 1],
                         from: CGPoint(x: box.minX, y: box.maxY), to: CGPoint(x: box.maxX, y: box.minY))
        ctx.restoreGState()
    }

    /// Pictogrammes de transport tracés (jamais des caractères de police).
    enum Icon { case play, pause, playPause, next, previous, stop }

    static func icon(_ icon: Icon, center c: CGPoint, size s: CGFloat) -> CGPath {
        let p = CGMutablePath()
        func triangle(_ x: CGFloat, _ w: CGFloat, _ dir: CGFloat) {
            p.move(to: CGPoint(x: c.x + x - dir * w / 2, y: c.y + s / 2))
            p.addLine(to: CGPoint(x: c.x + x + dir * w / 2, y: c.y))
            p.addLine(to: CGPoint(x: c.x + x - dir * w / 2, y: c.y - s / 2))
            p.closeSubpath()
        }
        func bar(_ x: CGFloat, _ w: CGFloat) { p.addRect(CGRect(x: c.x + x - w / 2, y: c.y - s / 2, width: w, height: s)) }
        switch icon {
        case .play: triangle(s * 0.06, s * 0.85, 1)
        case .pause: bar(-s * 0.22, s * 0.24); bar(s * 0.22, s * 0.24)
        case .playPause: triangle(-s * 0.42, s * 0.66, 1); bar(s * 0.18, s * 0.18); bar(s * 0.5, s * 0.18)
        case .next: triangle(-s * 0.42, s * 0.68, 1); triangle(s * 0.2, s * 0.68, 1); bar(s * 0.66, s * 0.17)
        case .previous: triangle(s * 0.42, s * 0.68, -1); triangle(-s * 0.2, s * 0.68, -1); bar(-s * 0.66, s * 0.17)
        case .stop: p.addRect(CGRect(x: c.x - s * 0.4, y: c.y - s * 0.4, width: s * 0.8, height: s * 0.8))
        }
        return p
    }

    /// Niveau de la batterie du Mac (0…1), ou nil sur un Mac de bureau.
    static func batteryLevel() -> Double? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return Double(now) / Double(max)
        }
        return nil
    }
}

/// Position lue à l'instant : la dernière position reçue plus le temps écoulé depuis.
struct PocketClock {
    private var base = 0.0, stamp = 0.0, playing = false, duration = 0.0

    mutating func sync(position: Double, duration: Double, playing: Bool) {
        base = position
        self.duration = duration
        self.playing = playing
        stamp = CACurrentMediaTime()
    }

    var now: Double {
        let p = base + (playing ? CACurrentMediaTime() - stamp : 0)
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }
}

/// Une ligne de texte qui défile quand elle dépasse sa largeur.
final class PocketMarquee: CALayer {
    private let strip = CALayer()
    private var signature = ""

    override init() {
        super.init()
        masksToBounds = true
        addSublayer(strip)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    /// `font` et la taille de la couche sont en points de la vue.
    func set(_ string: String, font: NSFont, color: CGColor, scale: CGFloat, centered: Bool = false) {
        let key = "\(string)|\(font.fontName)|\(font.pointSize)|\(color.components ?? [])|\(bounds.size)|\(centered)|\(scale)"
        guard key != signature, bounds.width > 1 else { return }
        signature = key
        let attributed = NSAttributedString(string: string, attributes: [
            .font: font, .foregroundColor: NSColor(cgColor: color) ?? .white])
        let width = ceil(attributed.size().width) + 2
        let gap = font.pointSize * 2.5
        let scrolls = width > bounds.width && !Motion.reduced
        let total = scrolls ? width * 2 + gap : bounds.width
        strip.removeAllAnimations()
        strip.anchorPoint = .zero
        strip.bounds = CGRect(x: 0, y: 0, width: total, height: bounds.height)
        strip.position = .zero
        strip.contentsScale = scale
        let h = ceil(attributed.size().height)
        let size = bounds.size
        strip.contents = Materials.image(CGSize(width: total, height: size.height), scale: scale) { ctx in
            let r = CGRect(x: 0, y: 0, width: scrolls ? width : size.width, height: size.height)
            if scrolls {
                PocketKit.text(string, in: ctx, r, font: font, color: color)
                PocketKit.text(string, in: ctx, r.offsetBy(dx: width + gap, dy: 0), font: font, color: color)
            } else {
                PocketKit.text(string, in: ctx, CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h),
                               font: font, color: color, align: centered ? .center : .left)
            }
        }
        guard scrolls else { return }
        let travel = Double(width + gap)
        let pause = 1.8, duration = pause + travel / Double(font.pointSize * 2.4)
        let a = CAKeyframeAnimation(keyPath: "position.x")
        a.values = [0, 0, -travel]
        a.keyTimes = [0, NSNumber(value: pause / duration), 1]
        a.duration = duration
        a.repeatCount = .infinity
        a.isRemovedOnCompletion = false
        strip.add(a, forKey: "scroll")
    }
}

// MARK: - Baladeur à molette

/// Baladeur à molette : coque épaisse à bas arrondi, écran couleur et molette crantée.
/// La molette (glisser en cercle ou molette de la souris) avance dans le morceau,
/// le bouton central change de vue, MENU liste les vues, HOLD verrouille tout.
final class WheelPlayerView: DeckView {
    override class var design: CGSize { CGSize(width: 250, height: 440) }

    enum Screen: Int, CaseIterable {
        case playing, cover, details
        var label: String {
            switch self {
            case .playing: return String(localized: "En lecture")
            case .cover: return String(localized: "Grande pochette")
            case .details: return String(localized: "Détails du morceau")
            }
        }
    }

    enum Zone: Equatable { case menu, next, playPause, previous, center, hold }

    // Géométrie (grille).
    static let wheelCenter = CGPoint(x: 122, y: 106)
    static let outerRadius: CGFloat = 74
    static let ringRadius: CGFloat = 64.5
    static let centerRadius: CGFloat = 26
    private static let lcd = CGRect(x: 34, y: 212, width: 176, height: 184)
    private static let holdSlot = CGRect(x: 160, y: 418, width: 44, height: 11)
    private static let menuItems = Screen.allCases.map(\.label) + [String(localized: "Revenir au début")]
    /// Un tour complet de molette = une minute de musique.
    static let secondsPerTurn = 60.0

    private(set) var screen: Screen = .playing
    private(set) var menuOpen = false
    private(set) var menuIndex = 0
    private(set) var locked = false
    /// Position visée pendant qu'on tourne la molette.
    private(set) var scrubPosition: Double?

    private var clock = PocketClock()
    private let lcdLayer = CALayer()
    private let barFill = CALayer()
    private let playhead = CALayer()
    private let elapsed = CATextLayer()
    private let remaining = CATextLayer()
    private let titleLine = PocketMarquee()
    private let knurl = CALayer()
    private let knurlLight = CAGradientLayer()
    private let knurlMask = CAShapeLayer()
    private let knurlBox = CALayer()
    private let touchPress = CAShapeLayer()
    private let holdKnob = CALayer()
    private let glass = CALayer()
    private var wheelAngle: CGFloat = 0
    private var screenKey = ""
    private var scrubTitle = ""
    private var battery: Double?

    private var grab: (angle: CGFloat, travelled: CGFloat, turned: Bool, zone: Zone, menuRest: CGFloat)?
    private var scrollSend: DispatchWorkItem?

    override var buttons: [(Action, CGRect)] {
        let c = Self.wheelCenter
        return [(.previous, CGRect(x: c.x - 66, y: c.y - 18, width: 36, height: 36)),
                (.playPause, CGRect(x: c.x - 18, y: c.y - 66, width: 36, height: 36)),
                (.next, CGRect(x: c.x + 30, y: c.y - 18, width: 36, height: 36))]
    }

    // MARK: Finitions

    struct Skin {
        let ring: (PocketKit.RGB, PocketKit.RGB)      // métal cranté : clair, sombre
        let touch: (PocketKit.RGB, PocketKit.RGB)     // surface tactile : haut, bas
        let touchInk: PocketKit.RGB
        let screenTop: PocketKit.RGB, screenBottom: PocketKit.RGB
        let ink: PocketKit.RGB, dim: PocketKit.RGB, accent: PocketKit.RGB
        let engraving: PocketKit.RGB
    }

    static func skin(_ f: DeviceFinish) -> Skin {
        switch f {
        case .satin:
            return Skin(ring: ((0.52, 0.54, 0.57), (0.12, 0.13, 0.15)), touch: ((0.17, 0.175, 0.19), (0.10, 0.105, 0.115)),
                        touchInk: (0.78, 0.79, 0.81), screenTop: (0.075, 0.085, 0.11), screenBottom: (0.02, 0.025, 0.035),
                        ink: (0.95, 0.96, 0.98), dim: (0.55, 0.59, 0.66), accent: (1.0, 0.66, 0.18), engraving: (0.62, 0.64, 0.68))
        case .walnut:
            return Skin(ring: ((0.93, 0.76, 0.45), (0.40, 0.27, 0.11)), touch: ((0.94, 0.90, 0.80), (0.82, 0.76, 0.63)),
                        touchInk: (0.27, 0.18, 0.09), screenTop: (0.14, 0.09, 0.06), screenBottom: (0.045, 0.03, 0.022),
                        ink: (0.98, 0.93, 0.83), dim: (0.67, 0.56, 0.42), accent: (0.93, 0.70, 0.34), engraving: (0.93, 0.79, 0.52))
        case .aluminium:
            return Skin(ring: ((0.96, 0.97, 0.98), (0.45, 0.47, 0.50)), touch: ((0.165, 0.175, 0.19), (0.075, 0.08, 0.09)),
                        touchInk: (0.88, 0.89, 0.91), screenTop: (0.93, 0.95, 0.96), screenBottom: (0.80, 0.84, 0.86),
                        ink: (0.07, 0.10, 0.13), dim: (0.33, 0.39, 0.45), accent: (0.0, 0.47, 0.58), engraving: (0.20, 0.21, 0.23))
        case .ivory:
            return Skin(ring: ((0.98, 0.98, 0.97), (0.52, 0.50, 0.47)), touch: ((0.91, 0.32, 0.17), (0.73, 0.19, 0.09)),
                        touchInk: (1.0, 0.95, 0.89), screenTop: (0.99, 0.975, 0.93), screenBottom: (0.93, 0.90, 0.82),
                        ink: (0.16, 0.12, 0.10), dim: (0.47, 0.41, 0.35), accent: (0.83, 0.25, 0.11), engraving: (0.45, 0.38, 0.29))
        }
    }

    private var skin: Skin { Self.skin(state.finish) }

    // MARK: Calques

    override func buildLayers() {
        for l in [lcdLayer, barFill, playhead] { layer?.addSublayer(l) }
        for t in [elapsed, remaining] { layer?.addSublayer(t) }
        layer?.addSublayer(titleLine)
        layer?.addSublayer(glass)
        knurlBox.addSublayer(knurl)
        knurlBox.addSublayer(knurlLight)
        knurlBox.mask = knurlMask
        layer?.addSublayer(knurlBox)
        layer?.addSublayer(touchPress)
        layer?.addSublayer(holdKnob)
    }

    /// Silhouette de la face : épaules serrées, bas largement arrondi.
    private static func shell(_ r: CGRect, top: CGFloat, bottom: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX, y: r.minY + bottom))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - top))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX + top, y: r.maxY), radius: top)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.maxY - top), radius: top)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX - bottom, y: r.minY), radius: bottom)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.minY + bottom), radius: bottom)
        p.closeSubpath()
        return p
    }

    private static let face = CGRect(x: 13, y: 19, width: 217, height: 401)
    private static let depth = CGSize(width: 7, height: -9)

    override func drawBody(_ ctx: CGContext) {
        let s = skin, light = state.finish.isLight
        let face = Self.shell(Self.face, top: 20, bottom: 62)

        // Prise casque sur le dessus.
        for (r, g) in [(CGRect(x: 44, y: 414, width: 26, height: 11), 0.55), (CGRect(x: 47, y: 421, width: 20, height: 7), 0.30)] {
            PocketKit.fill(ctx, Materials.roundedRect(r, 2), [Materials.gray(g - 0.2), Materials.gray(g + 0.35),
                           Materials.gray(g), Materials.gray(g - 0.22)], [0, 0.3, 0.65, 1],
                           from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
        }
        PocketKit.solid(ctx, CGPath(ellipseIn: CGRect(x: 50, y: 425.5, width: 14, height: 4), transform: nil), Materials.gray(0.03))
        // Logement du verrou.
        let slot = Self.holdSlot
        let track = CGRect(x: slot.minX - 1, y: slot.minY, width: slot.width + 2, height: 7)
        PocketKit.solid(ctx, Materials.roundedRect(track, 2.5), Materials.gray(0.05))
        PocketKit.stroke(ctx, Materials.roundedRect(track, 2.5), Materials.gray(light ? 0.55 : 0.3), 0.8)
        PocketKit.solid(ctx, Materials.roundedRect(CGRect(x: slot.minX + 3, y: slot.minY + 2, width: 17, height: 6), 1.5),
                        Materials.rgb(0.86, 0.22, 0.12))   // repère orange, visible quand c'est verrouillé

        // Épaisseur : la tranche, faite de la même silhouette empilée vers l'arrière.
        let side = sideColors
        var back = CGAffineTransform(translationX: Self.depth.width, y: Self.depth.height)
        let rear = face.copy(using: &back)!
        PocketKit.solid(ctx, rear, side.1, shadow: (CGSize(width: 3, height: -7), 14, 0.5))
        for i in stride(from: 9, through: 1, by: -1) {
            let t = CGFloat(i) / 9
            var move = CGAffineTransform(translationX: Self.depth.width * t, y: Self.depth.height * t)
            let p = face.copy(using: &move)!
            let mix = { (a: CGFloat, b: CGFloat) in a + (b - a) * t }
            let a = side.0.components!, b = side.1.components!
            PocketKit.solid(ctx, p, Materials.rgb(mix(a[0], b[0]), mix(a[1], b[1]), mix(a[2], b[2])))
        }
        PocketKit.stroke(ctx, rear, Materials.gray(0, 0.35), 0.8)
        var half = CGAffineTransform(translationX: Self.depth.width * 0.55, y: Self.depth.height * 0.55)
        PocketKit.stroke(ctx, face.copy(using: &half)!, Materials.gray(1, light ? 0.3 : 0.1), 3)
        // Connecteur dans la tranche du bas.
        let dock = CGRect(x: 100, y: 11.5, width: 52, height: 5.5)
        PocketKit.solid(ctx, Materials.roundedRect(dock, 2.7), Materials.gray(0.03))
        PocketKit.stroke(ctx, Materials.roundedRect(dock.insetBy(dx: -0.8, dy: -0.8), 3.2), Materials.gray(0.8, 0.35), 0.7)

        // La face avant.
        ctx.saveGState()
        ctx.addPath(face)
        ctx.clip()
        drawFace(ctx)
        ctx.restoreGState()
        PocketKit.bevel(ctx, face, width: 5, light: light ? 0.95 : (state.finish == .walnut ? 0.24 : 0.42), dark: light ? 0.30 : 0.55)
        PocketKit.stroke(ctx, face, Materials.gray(0, 0.45), 0.8)

        // Verre de l'écran : bord noir sur les coques sombres, cerclage clair sur les claires.
        let glassRect = CGRect(x: 27, y: 204, width: 190, height: 200)
        let glassPath = Materials.roundedRect(glassRect, 11)
        PocketKit.solid(ctx, Materials.roundedRect(glassRect.insetBy(dx: -2, dy: -2), 13),
                        Materials.gray(light ? 0.62 : 0.02))
        PocketKit.fill(ctx, glassPath, [Materials.gray(0.075), Materials.gray(0.02)], [0, 1],
                       from: CGPoint(x: glassRect.minX, y: glassRect.maxY), to: CGPoint(x: glassRect.maxX, y: glassRect.minY))
        PocketKit.bevel(ctx, glassPath, width: 1.6, light: 0.3, dark: 0.1)
        PocketKit.stroke(ctx, Materials.roundedRect(Self.lcd.insetBy(dx: -1, dy: -1), 3), Materials.gray(0.22), 1)

        // Inscriptions.
        let ink = PocketKit.color(s.engraving)
        let lip = Materials.gray(light ? 1 : 0, light ? 0.8 : 0.7)
        PocketKit.engraved("PLATINE", in: ctx, CGRect(x: 62, y: 185, width: 120, height: 15),
                           font: PocketKit.font("Futura-Medium", 11), ink: ink, lip: lip, kern: 4.5)
        PocketKit.engraved("HOLD ▸", in: ctx, CGRect(x: 160, y: 406, width: 46, height: 10),
                           font: PocketKit.font("DINAlternate-Bold", 7), ink: ink, lip: lip, kern: 1)

        drawWheel(ctx)
    }

    private var sideColors: (CGColor, CGColor) {
        switch state.finish {
        case .satin: return (Materials.rgb(0.20, 0.21, 0.23), Materials.rgb(0.045, 0.047, 0.055))
        case .walnut: return (Materials.rgb(0.33, 0.20, 0.11), Materials.rgb(0.10, 0.055, 0.03))
        case .aluminium: return (Materials.rgb(0.70, 0.72, 0.74), Materials.rgb(0.33, 0.34, 0.37))
        case .ivory: return (Materials.rgb(0.85, 0.82, 0.73), Materials.rgb(0.54, 0.50, 0.42))
        }
    }

    private func drawFace(_ ctx: CGContext) {
        let r = Self.face
        switch state.finish {
        case .satin:
            // Aluminium anodisé microbillé.
            Materials.fill(ctx, r, finish: .satin, seed: 31)
            Materials.linear(ctx, [Materials.gray(1, 0.07), Materials.gray(1, 0), Materials.gray(0, 0.2)], [0, 0.45, 1],
                             from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
        case .walnut:
            // Noyer : le veinage court dans la hauteur de l'objet.
            ctx.saveGState()
            ctx.translateBy(x: r.midX, y: r.midY)
            ctx.rotate(by: .pi / 2)
            Materials.fill(ctx, CGRect(x: -r.height / 2, y: -r.width / 2, width: r.height, height: r.width),
                           finish: .walnut, seed: 12)
            ctx.restoreGState()
            ctx.setFillColor(Materials.rgb(0.72, 0.30, 0.08, 0.13))   // vernis chaud
            ctx.fill(r)
            Materials.linear(ctx, [Materials.gray(0, 0.22), Materials.gray(1, 0.09), Materials.gray(0, 0), Materials.gray(0, 0.3)],
                             [0, 0.22, 0.55, 1], from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
        case .aluminium:
            Materials.fill(ctx, r, finish: .aluminium, seed: 5)
            Materials.linear(ctx, [Materials.gray(0, 0.18), Materials.gray(1, 0.22), Materials.gray(1, 0), Materials.gray(0, 0.22)],
                             [0, 0.2, 0.55, 1], from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
        case .ivory:
            // Laque : un aplat profond et deux reflets nets.
            Materials.fill(ctx, r, finish: .ivory, seed: 3)
            Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.48), Materials.gray(1, 0.1), Materials.gray(1, 0)],
                             [0.02, 0.07, 0.15, 0.2], from: CGPoint(x: r.minX, y: r.midY), to: CGPoint(x: r.maxX, y: r.midY))
            Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.35), Materials.gray(1, 0)],
                             [0.60, 0.70, 0.71], from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
        }
    }

    private func drawWheel(_ ctx: CGContext) {
        let s = skin, c = Self.wheelCenter, light = state.finish.isLight
        // Cuvette fraisée dans la coque.
        let bowl = CGPath(ellipseIn: PocketKit.ellipse(c, Self.outerRadius + 4), transform: nil)
        PocketKit.fill(ctx, bowl, [Materials.gray(0, light ? 0.42 : 0.75), Materials.gray(0, light ? 0.12 : 0.35),
                                   Materials.gray(1, light ? 0.9 : 0.25)], [0, 0.5, 1],
                       from: CGPoint(x: c.x - 55, y: c.y + 60), to: CGPoint(x: c.x + 55, y: c.y - 60))
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, Self.outerRadius + 1), transform: nil), Materials.gray(0.05))
        // Fond métallique de la couronne (les crans tournent par-dessus).
        PocketKit.fill(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, Self.outerRadius), transform: nil),
                       [PocketKit.color(s.ring.0), PocketKit.color(s.ring.1), PocketKit.color(s.ring.0), PocketKit.color(s.ring.1)],
                       [0, 0.42, 0.68, 1], from: CGPoint(x: c.x - 50, y: c.y + 60), to: CGPoint(x: c.x + 50, y: c.y - 60))
        // Surface tactile.
        let touch = CGPath(ellipseIn: PocketKit.ellipse(c, Self.ringRadius), transform: nil)
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, Self.ringRadius + 1.4), transform: nil), Materials.gray(0, 0.6))
        PocketKit.fill(ctx, touch, [PocketKit.color(s.touch.0), PocketKit.color(s.touch.1)], [0, 1],
                       from: CGPoint(x: c.x - 30, y: c.y + 66), to: CGPoint(x: c.x + 30, y: c.y - 66))
        // Grain concentrique, comme un métal tourné.
        for i in stride(from: Self.centerRadius + 4, to: Self.ringRadius - 1, by: 2.2) {
            PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, i), transform: nil),
                             Materials.gray(Int(i) % 2 == 0 ? 1 : 0, 0.035), 0.6)
        }
        PocketKit.bevel(ctx, touch, width: 1.6, light: 0.5, dark: 0.45)

        // Inscriptions de la molette.
        let ink = PocketKit.color(s.touchInk)
        let lip = Materials.gray(state.finish == .walnut ? 1 : 0, 0.45)
        let mid = (Self.ringRadius + Self.centerRadius) / 2 + 1
        PocketKit.engraved(String(localized: "MENU"), in: ctx, CGRect(x: c.x - 30, y: c.y + mid - 7, width: 60, height: 14),
                           font: PocketKit.font("DINAlternate-Bold", 11), ink: ink, lip: lip, kern: 2)
        for (icon, p, size) in [(PocketKit.Icon.previous, CGPoint(x: c.x - mid, y: c.y), 9.0),
                                (.next, CGPoint(x: c.x + mid, y: c.y), 9.0),
                                (.playPause, CGPoint(x: c.x, y: c.y - mid), 9.5)] {
            PocketKit.solid(ctx, PocketKit.icon(icon, center: CGPoint(x: p.x, y: p.y - 0.7), size: size), lip)
            PocketKit.solid(ctx, PocketKit.icon(icon, center: p, size: size), ink)
        }

        // Bouton central : une coupelle de métal, creusée.
        let button = CGPath(ellipseIn: PocketKit.ellipse(c, Self.centerRadius), transform: nil)
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, Self.centerRadius + 2.2), transform: nil), Materials.gray(0, 0.65))
        PocketKit.fill(ctx, button, [PocketKit.color(s.ring.0), PocketKit.color(s.ring.1)], [0, 1],
                       from: CGPoint(x: c.x - 18, y: c.y + 24), to: CGPoint(x: c.x + 18, y: c.y - 24))
        let dish = CGPath(ellipseIn: PocketKit.ellipse(c, Self.centerRadius - 4), transform: nil)
        PocketKit.fill(ctx, dish, [PocketKit.color(s.ring.1), PocketKit.color(s.ring.0)], [0, 1],
                       from: CGPoint(x: c.x - 14, y: c.y + 20), to: CGPoint(x: c.x + 14, y: c.y - 20))
        ctx.saveGState()
        ctx.addPath(dish)
        ctx.clip()
        for i in stride(from: CGFloat(2), to: Self.centerRadius - 4, by: 1.6) {
            PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, i), transform: nil),
                             Materials.gray(Int(i * 10) % 3 == 0 ? 1 : 0, 0.055), 0.5)
        }
        ctx.restoreGState()
        PocketKit.bevel(ctx, button, width: 1.2, light: 0.8, dark: 0.4)
    }

    override func layoutParts() {
        screenKey = ""
        battery = PocketKit.batteryLevel()
        lcdLayer.frame = scaled(Self.lcd)
        lcdLayer.cornerRadius = 2 * k
        lcdLayer.masksToBounds = true

        // Reflet du verre.
        let glassRect = CGRect(x: 27, y: 204, width: 190, height: 200)
        glass.frame = scaled(glassRect)
        glass.contents = Materials.image(glass.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            let r = CGRect(origin: .zero, size: glassRect.size)
            ctx.addPath(Materials.roundedRect(r, 11))
            ctx.clip()
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: r.height))
            p.addLine(to: CGPoint(x: r.width * 0.72, y: r.height))
            p.addLine(to: CGPoint(x: 0, y: r.height * 0.30))
            p.closeSubpath()
            PocketKit.fill(ctx, p, [Materials.gray(1, 0.10), Materials.gray(1, 0.0)], [0, 1],
                           from: CGPoint(x: 0, y: r.height), to: CGPoint(x: r.width * 0.36, y: r.height * 0.64))
        }

        // Couronne crantée : les crans tournent, l'éclairage reste fixe.
        let c = Self.wheelCenter, R = Self.outerRadius
        let box = CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)
        knurlBox.frame = scaled(box)
        knurl.bounds = knurlBox.bounds
        knurl.position = CGPoint(x: knurlBox.bounds.midX, y: knurlBox.bounds.midY)
        let s = skin
        knurl.contents = Materials.image(knurl.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: R, y: R)
            let teeth = 90
            for i in 0..<teeth {
                let a = CGFloat(i) / CGFloat(teeth) * 2 * .pi
                for (offset, color, width) in [(0.0, PocketKit.color(s.ring.1, 0.85), 1.9),
                                               (0.028, Materials.gray(1, 0.55), 0.9)] {
                    ctx.setStrokeColor(color)
                    ctx.setLineWidth(width)
                    ctx.move(to: CGPoint(x: cos(a + offset) * (Self.ringRadius + 2), y: sin(a + offset) * (Self.ringRadius + 2)))
                    ctx.addLine(to: CGPoint(x: cos(a + offset) * (R - 0.6), y: sin(a + offset) * (R - 0.6)))
                    ctx.strokePath()
                }
            }
            // Un repère gravé : on voit la couronne tourner.
            ctx.setFillColor(PocketKit.color(s.accent))
            ctx.fillEllipse(in: PocketKit.ellipse(CGPoint(x: 0, y: (R + Self.ringRadius) / 2 + 0.8), 2.3))
        }
        knurlLight.frame = knurlBox.bounds
        knurlLight.colors = [Materials.gray(1, 0.35), Materials.gray(1, 0), Materials.gray(0, 0.45)]
        knurlLight.startPoint = CGPoint(x: 0.15, y: 0.85)
        knurlLight.endPoint = CGPoint(x: 0.85, y: 0.15)
        knurlMask.frame = knurlBox.bounds
        knurlMask.fillRule = .evenOdd
        knurlMask.path = PocketKit.ring(CGPoint(x: R * k, y: R * k), outer: (R - 0.3) * k, inner: (Self.ringRadius + 1.5) * k)
        knurl.setAffineTransform(CGAffineTransform(rotationAngle: wheelAngle))

        touchPress.frame = bounds
        touchPress.fillColor = Materials.gray(0, 0.24)
        touchPress.fillRule = .evenOdd
        touchPress.path = nil

        holdKnob.bounds = CGRect(x: 0, y: 0, width: 23 * k, height: 9 * k)
        holdKnob.contents = Materials.image(holdKnob.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            let r = CGRect(x: 0, y: 0, width: 23, height: 9)
            PocketKit.fill(ctx, Materials.roundedRect(r, 3), [PocketKit.color(s.ring.0), PocketKit.color(s.ring.1)], [0, 1],
                           from: CGPoint(x: 0, y: 9), to: CGPoint(x: 0, y: 0))
            for x in stride(from: CGFloat(6), through: 18, by: 3) {
                ctx.setFillColor(Materials.gray(0, 0.45))
                ctx.fill(CGRect(x: x, y: 2, width: 1, height: 5.5))
                ctx.setFillColor(Materials.gray(1, 0.4))
                ctx.fill(CGRect(x: x + 1, y: 2, width: 0.7, height: 5.5))
            }
        }
        placeHold()
        drawScreen()
    }

    private func placeHold() {
        let slot = Self.holdSlot
        holdKnob.position = scaled(CGPoint(x: locked ? slot.maxX - 11 : slot.minX + 11, y: slot.midY + 0.5))
    }

    // MARK: Écran

    private var barRect: CGRect {
        screen == .cover && !menuOpen ? CGRect(x: 10, y: 17, width: 156, height: 3) : CGRect(x: 12, y: 18, width: 152, height: 4)
    }

    private func local(_ r: CGRect) -> CGRect { scaled(r.offsetBy(dx: Self.lcd.minX, dy: Self.lcd.minY)) }

    /// Redessine le fond de l'écran seulement quand son contenu change.
    private func drawScreen() {
        guard bounds.width > 10 else { return }
        let key = "\(screen)|\(menuOpen)|\(menuIndex)|\(state.title)|\(state.artist)|\(state.finish)|\(state.playing)|\(locked)"
            + "|\(state.artwork.map { ObjectIdentifier($0).hashValue } ?? 0)|\(Int(state.duration))|\(k)"
        guard key != screenKey else { return }
        screenKey = key
        lcdLayer.contents = Materials.image(lcdLayer.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            renderScreen(ctx)
        }
    }

    private func renderScreen(_ ctx: CGContext) {
        let s = skin
        let r = CGRect(origin: .zero, size: Self.lcd.size)
        let ink = PocketKit.color(s.ink), dim = PocketKit.color(s.dim), accent = PocketKit.color(s.accent)
        Materials.linear(ctx, [PocketKit.color(s.screenTop), PocketKit.color(s.screenBottom)], [0, 1],
                         from: CGPoint(x: 0, y: r.maxY), to: .zero)
        let empty = state.title.isEmpty

        if screen == .cover && !menuOpen {
            drawArtwork(ctx, r)
            // Voile sombre pour lire le titre sur n'importe quelle pochette.
            Materials.linear(ctx, [Materials.gray(0, 0.86), Materials.gray(0, 0.7), Materials.gray(0, 0)], [0, 0.6, 1],
                             from: .zero, to: CGPoint(x: 0, y: 86))
            PocketKit.text(empty ? "" : state.artist, in: ctx, CGRect(x: 10, y: 24, width: 156, height: 13),
                           font: PocketKit.font("AvenirNextCondensed-Medium", 11), color: Materials.gray(0.82))
            if locked { drawLock(ctx, CGPoint(x: 161, y: 172), Materials.gray(1)) }
            drawTrack(ctx, Materials.gray(1, 0.28))
            return
        }

        // Barre de titre.
        ctx.setFillColor(state.finish.isLight ? Materials.gray(0, 0.07) : Materials.gray(1, 0.07))
        ctx.fill(CGRect(x: 0, y: 166, width: r.width, height: 18))
        ctx.setFillColor(accent.copy(alpha: 0.75)!)
        ctx.fill(CGRect(x: 0, y: 165.2, width: r.width, height: 0.8))
        PocketKit.solid(ctx, PocketKit.icon(state.playing ? .play : .pause, center: CGPoint(x: 11, y: 175), size: 8), accent)
        let header = menuOpen ? "PLATINE" : (screen == .details ? String(localized: "DÉTAILS") : String(localized: "EN LECTURE"))
        PocketKit.text(header, in: ctx, CGRect(x: 30, y: 168, width: 116, height: 14),
                       font: PocketKit.font("DINAlternate-Bold", 10.5), color: ink, align: .center, kern: 1.6)
        drawBattery(ctx, CGRect(x: 149, y: 171, width: 19, height: 8.5), ink)
        if locked { drawLock(ctx, CGPoint(x: 139, y: 175), accent) }

        if menuOpen {
            for (i, item) in Self.menuItems.enumerated() {
                let row = CGRect(x: 0, y: 137 - CGFloat(i) * 27, width: r.width, height: 27)
                let selected = i == menuIndex
                if selected {
                    ctx.setFillColor(accent)
                    ctx.fill(row)
                }
                let fg = selected ? PocketKit.color(s.screenBottom) : ink
                PocketKit.text(item, in: ctx, row.insetBy(dx: 12, dy: 0),
                               font: PocketKit.font("AvenirNextCondensed-DemiBold", 13.5), color: fg)
                PocketKit.text("›", in: ctx, CGRect(x: 156, y: row.minY + 1, width: 12, height: 27),
                               font: PocketKit.font("AvenirNextCondensed-DemiBold", 16), color: fg)
                ctx.setFillColor(dim.copy(alpha: 0.22)!)
                ctx.fill(CGRect(x: 12, y: row.minY, width: r.width - 12, height: 0.6))
            }
            PocketKit.text(empty ? String(localized: "Aucun morceau") : state.title, in: ctx, CGRect(x: 12, y: 8, width: 152, height: 14),
                           font: PocketKit.font("AvenirNextCondensed-Medium", 10.5), color: dim, align: .center)
            return
        }

        switch screen {
        case .playing:
            let art = CGRect(x: 38, y: 62, width: 100, height: 99)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -3 * scale * k), blur: 7 * scale * k, color: Materials.gray(0, 0.45))
            ctx.setFillColor(Materials.gray(0.2))
            ctx.fill(art)
            ctx.restoreGState()
            ctx.saveGState()
            ctx.clip(to: art)
            drawArtwork(ctx, art)
            ctx.restoreGState()
            PocketKit.stroke(ctx, CGPath(rect: art.insetBy(dx: 0.4, dy: 0.4), transform: nil), Materials.gray(1, 0.18), 0.8)
            PocketKit.text(empty ? "" : (state.artist.isEmpty ? String(localized: "Artiste inconnu") : state.artist), in: ctx,
                           CGRect(x: 10, y: 26, width: 156, height: 13),
                           font: PocketKit.font("AvenirNextCondensed-Medium", 11), color: dim, align: .center)
        case .details:
            let rows: [(String, String)] = [("TITRE", empty ? "—" : ""), ("ARTISTE", state.artist.isEmpty ? "—" : state.artist),
                                            (String(localized: "DURÉE"), state.duration > 0 ? PocketKit.time(state.duration) : "inconnue"),
                                            ("SOURCE", empty ? "—" : (state.playing ? String(localized: "en lecture") : String(localized: "en pause")))]
            for (i, row) in rows.enumerated() {
                let y = 133 - CGFloat(i) * 29
                PocketKit.text(i == 3 ? String(localized: "ÉTAT") : row.0, in: ctx, CGRect(x: 12, y: y + 15, width: 152, height: 11),
                               font: PocketKit.font("DINAlternate-Bold", 8), color: accent, kern: 1.5)
                PocketKit.text(row.1, in: ctx, CGRect(x: 12, y: y, width: 152, height: 16),
                               font: PocketKit.font("AvenirNextCondensed-DemiBold", 13), color: ink)
                ctx.setFillColor(dim.copy(alpha: 0.22)!)
                ctx.fill(CGRect(x: 12, y: y - 1, width: 152, height: 0.6))
            }
        case .cover: break
        }
        drawTrack(ctx, dim.copy(alpha: 0.3)!)
    }

    private func drawTrack(_ ctx: CGContext, _ color: CGColor) {
        PocketKit.solid(ctx, Materials.roundedRect(barRect, barRect.height / 2), color)
    }

    private func drawArtwork(_ ctx: CGContext, _ r: CGRect) {
        if let cg = state.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let ratio = CGFloat(cg.width) / CGFloat(max(cg.height, 1))
            var w = r.width, h = r.width / ratio
            if h < r.height { h = r.height; w = h * ratio }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h))
        } else {
            // Sans pochette : un disque dessiné, aux couleurs de l'appareil.
            let s = skin
            Materials.linear(ctx, [PocketKit.color(s.accent, 0.85), PocketKit.color(s.accent, 0.35)], [0, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
            let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) * 0.36
            PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, R), transform: nil), Materials.gray(0.07, 0.92))
            for i in stride(from: R * 0.45, to: R, by: 3) {
                PocketKit.stroke(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, i), transform: nil), Materials.gray(1, 0.09), 0.6)
            }
            PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, R * 0.34), transform: nil), PocketKit.color(s.accent))
            PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, 2.5), transform: nil), Materials.gray(0.95))
        }
    }

    private func drawBattery(_ ctx: CGContext, _ r: CGRect, _ color: CGColor) {
        // La batterie du Mac ; pleine sur un Mac de bureau (secteur).
        let level = CGFloat(battery ?? 1)
        PocketKit.stroke(ctx, Materials.roundedRect(r, 2), color.copy(alpha: 0.8)!, 0.9)
        ctx.setFillColor(color.copy(alpha: 0.8)!)
        ctx.fill(CGRect(x: r.maxX + 0.8, y: r.midY - 2, width: 1.8, height: 4))
        ctx.setFillColor(level < 0.2 ? Materials.rgb(0.9, 0.2, 0.15) : PocketKit.color(skin.accent))
        ctx.fill(CGRect(x: r.minX + 1.6, y: r.minY + 1.6, width: max(1, (r.width - 3.2) * level), height: r.height - 3.2))
    }

    private func drawLock(_ ctx: CGContext, _ c: CGPoint, _ color: CGColor) {
        PocketKit.solid(ctx, Materials.roundedRect(CGRect(x: c.x - 4, y: c.y - 5, width: 8, height: 6.5), 1.2), color)
        let shackle = CGMutablePath()
        shackle.move(to: CGPoint(x: c.x - 2.4, y: c.y + 1))
        shackle.addArc(center: CGPoint(x: c.x, y: c.y + 2.6), radius: 2.4, startAngle: .pi, endAngle: 0, clockwise: true)
        shackle.addLine(to: CGPoint(x: c.x + 2.4, y: c.y + 1))
        PocketKit.stroke(ctx, shackle, color, 1.3)
    }

    /// Barre de progression, temps et titre : les seules choses qui bougent sur l'écran.
    private func updateProgress() {
        let s = skin
        let live = scrubPosition ?? clock.now
        let known = state.duration > 0
        let p = known ? CGFloat(min(max(live / state.duration, 0), 1)) : 0
        let cover = screen == .cover && !menuOpen
        let bar = barRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [barFill, playhead, elapsed, remaining] as [CALayer] { l.isHidden = menuOpen }
        barFill.backgroundColor = PocketKit.color(s.accent)
        barFill.cornerRadius = bar.height / 2 * k
        barFill.frame = local(CGRect(x: bar.minX, y: bar.minY, width: bar.width * p, height: bar.height))
        let side: CGFloat = scrubPosition == nil ? 8 : 12
        barFill.isHidden = menuOpen || p <= 0
        playhead.isHidden = menuOpen || !known
        playhead.bounds = CGRect(x: 0, y: 0, width: (scrubPosition == nil ? 3 : 5) * k, height: side * k)
        playhead.cornerRadius = 1.4 * k
        playhead.backgroundColor = cover ? Materials.gray(1) : PocketKit.color(s.ink)
        playhead.position = scaled(CGPoint(x: Self.lcd.minX + bar.minX + bar.width * p, y: Self.lcd.minY + bar.midY))

        let font = PocketKit.font("DINAlternate-Bold", 9.5)
        let timeColor = scrubPosition != nil ? PocketKit.color(s.accent) : (cover ? Materials.gray(0.85) : PocketKit.color(s.dim))
        for (t, string, x, mode) in [(elapsed, known || live > 0 ? PocketKit.time(live) : "-:--", bar.minX,
                                      CATextLayerAlignmentMode.left),
                                     (remaining, known ? "-" + PocketKit.time(state.duration - live) : "-:--", bar.maxX - 60,
                                      .right)] {
            t.font = font
            t.fontSize = 9.5 * k
            t.foregroundColor = timeColor
            t.alignmentMode = mode
            t.contentsScale = scale
            t.string = string
            t.frame = local(CGRect(x: x, y: 3, width: 60, height: 12))
        }

        // Titre.
        let title = state.title.isEmpty ? String(localized: "Aucun morceau") : state.title
        titleLine.isHidden = menuOpen
        switch screen {
        case .playing:
            titleLine.frame = local(CGRect(x: 10, y: 40, width: 156, height: 19))
            titleLine.set(title, font: PocketKit.font("AvenirNextCondensed-Bold", 14.5 * k), color: PocketKit.color(s.ink),
                          scale: scale, centered: true)
        case .cover:
            titleLine.frame = local(CGRect(x: 10, y: 37, width: 156, height: 20))
            titleLine.set(title, font: PocketKit.font("AvenirNextCondensed-Bold", 15.5 * k), color: Materials.gray(1), scale: scale)
        case .details:
            titleLine.isHidden = menuOpen || state.title.isEmpty
            titleLine.frame = local(CGRect(x: 12, y: 133, width: 152, height: 16))
            titleLine.set(state.title, font: PocketKit.font("AvenirNextCondensed-DemiBold", 13 * k),
                          color: PocketKit.color(s.ink), scale: scale)
        }
        CATransaction.commit()
    }

    override func refresh() {
        clock.sync(position: state.position, duration: state.duration, playing: state.playing)
        // Le morceau a changé sous le doigt : la position visée n'a plus de sens.
        if scrubTitle != state.title {
            scrubTitle = state.title
            scrubPosition = nil
            scrollSend?.cancel()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawScreen()
        updateProgress()
        CATransaction.commit()
    }

    private var ticks = 0
    override func tick() {
        ticks += 1
        // La barre avance 4 fois par seconde : bien assez pour un écran de cette taille.
        if ticks % 5 == 0 || !state.playing { updateProgress() }
    }

    // MARK: Commandes

    func zone(at p: CGPoint) -> Zone? {
        if Self.holdSlot.insetBy(dx: -6, dy: -7).contains(p) { return .hold }
        let dx = p.x - Self.wheelCenter.x, dy = p.y - Self.wheelCenter.y
        let d = (dx * dx + dy * dy).squareRoot()
        if d <= Self.centerRadius { return .center }
        guard d <= Self.outerRadius + 3 else { return nil }
        if abs(dx) > abs(dy) { return dx > 0 ? .next : .previous }
        return dy > 0 ? .menu : .playPause
    }

    override func mouseDown(with event: NSEvent) { press(at: gridPoint(event)) }
    override func mouseDragged(with event: NSEvent) { turn(to: gridPoint(event)) }
    override func mouseUp(with event: NSEvent) { release(at: gridPoint(event)) }

    func press(at p: CGPoint) {
        guard let z = zone(at: p) else {
            // L'écran : un clic change de vue, comme le bouton central.
            if !locked && Self.lcd.contains(p) { select() }
            return
        }
        if z == .hold {
            locked.toggle()
            scrubPosition = nil
            UISound.play(.click)
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.12)
            placeHold()
            CATransaction.commit()
            refresh()
            return
        }
        if locked { flashLock(); return }
        let angle = atan2(p.y - Self.wheelCenter.y, p.x - Self.wheelCenter.x)
        grab = (angle, 0, false, z, 0)
        showPress(z)
    }

    func turn(to p: CGPoint) {
        guard var g = grab, g.zone != .center, !locked else { return }
        let angle = atan2(p.y - Self.wheelCenter.y, p.x - Self.wheelCenter.x)
        // Sens horaire = avancer.
        let step = -PocketKit.angleDelta(from: g.angle, to: angle)
        g.angle = angle
        g.travelled += step
        if !g.turned {
            // En dessous de 9°, c'est un appui, pas une rotation.
            guard abs(g.travelled) > 0.16 else { grab = g; return }
            g.turned = true
            touchPress.path = nil
            g.menuRest = g.travelled
            if !menuOpen { rotate(by: g.travelled) }
        } else {
            g.menuRest += step
            if !menuOpen { rotate(by: step) }
        }
        spinKnurl(by: step)
        if menuOpen {
            let notch: CGFloat = .pi / 5
            while abs(g.menuRest) >= notch {
                let dir = g.menuRest > 0 ? 1 : -1
                g.menuRest -= CGFloat(dir) * notch
                moveMenu(dir)
            }
        }
        grab = g
    }

    func release(at p: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        touchPress.path = nil
        CATransaction.commit()
        guard let g = grab else { return }
        grab = nil
        if g.turned { commitScrub(); return }
        guard zone(at: p) == g.zone else { return }
        UISound.play(.click)
        switch g.zone {
        case .menu:
            menuOpen.toggle()
            menuIndex = screen.rawValue
            refresh()
        case .next: onAction?(.next)
        case .previous: onAction?(.previous)
        case .playPause: onAction?(.playPause)
        case .center: select()
        case .hold: break
        }
    }

    /// Bouton central : valide le menu, sinon passe à la vue suivante.
    private func select() {
        if menuOpen {
            menuOpen = false
            if let s = Screen(rawValue: menuIndex) {
                screen = s
            } else {
                seek(0)
            }
        } else {
            screen = Screen(rawValue: (screen.rawValue + 1) % Screen.allCases.count) ?? .playing
        }
        refresh()
    }

    private func moveMenu(_ direction: Int) {
        let next = min(max(menuIndex + direction, 0), Self.menuItems.count - 1)
        guard next != menuIndex else { return }
        menuIndex = next
        drawScreen()
    }

    /// Avance la position visée d'un angle de molette (radians, positif = horaire).
    private func rotate(by angle: CGFloat) {
        guard state.duration > 0 else { return }
        scrubPosition = PocketKit.position(scrubPosition ?? clock.now, adding: Double(angle) / (2 * .pi) * Self.secondsPerTurn,
                                           duration: state.duration)
        updateProgress()
    }

    private func spinKnurl(by clockwise: CGFloat) {
        wheelAngle -= clockwise
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        knurl.setAffineTransform(CGAffineTransform(rotationAngle: wheelAngle))
        CATransaction.commit()
    }

    private func commitScrub() {
        scrollSend?.cancel()
        guard let target = scrubPosition, state.duration > 0 else { scrubPosition = nil; return }
        scrubPosition = nil
        clock.sync(position: target, duration: state.duration, playing: state.playing)
        seek(target / state.duration)
        updateProgress()
    }

    private var scrollRest: CGFloat = 0
    override func scroll(by delta: CGFloat, at point: CGPoint) -> Bool {
        if locked { flashLock(); return true }
        // Faire rouler vers le haut : avancer, comme en tournant la couronne dans le sens horaire.
        spinKnurl(by: delta * 0.12)
        if menuOpen {
            scrollRest -= delta
            while abs(scrollRest) >= 1 {
                let dir = scrollRest > 0 ? 1 : -1
                scrollRest -= CGFloat(dir)
                moveMenu(dir)
            }
            return true
        }
        rotate(by: delta * 0.3)
        scrollSend?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commitScrub() }
        scrollSend = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        return true
    }

    private func showPress(_ z: Zone) {
        let c = scaled(Self.wheelCenter)
        let path = CGMutablePath()
        if z == .center {
            path.addEllipse(in: PocketKit.ellipse(c, Self.centerRadius * k))
        } else {
            let mid: CGFloat = z == .next ? 0 : (z == .menu ? .pi / 2 : (z == .previous ? .pi : -.pi / 2))
            path.addArc(center: c, radius: Self.ringRadius * k, startAngle: mid - .pi / 4, endAngle: mid + .pi / 4, clockwise: false)
            path.addArc(center: c, radius: (Self.centerRadius + 2) * k, startAngle: mid + .pi / 4, endAngle: mid - .pi / 4,
                        clockwise: true)
            path.closeSubpath()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        touchPress.path = path
        CATransaction.commit()
    }

    /// Verrouillé : le loquet clignote pour le rappeler.
    private func flashLock() {
        guard !Motion.reduced, holdKnob.animation(forKey: "flash") == nil else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 0.25
        a.toValue = 1
        a.duration = 0.18
        a.repeatCount = 3
        holdKnob.add(a, forKey: "flash")
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        (super.accessibilityCustomActions() ?? []) + [
            NSAccessibilityCustomAction(name: String(localized: "Changer de vue")) { [weak self] in
                guard let self, !self.locked else { return false }
                self.select()
                return true
            },
        ]
    }
}
