import AppKit
import SwiftUI

// MARK: - Pièces communes aux deux lecteurs de disques

/// Numéro de piste affiché. Le lecteur de musique du Mac ne le donne pas : on compte les morceaux
/// entendus depuis le lancement (la touche « précédent » fait reculer le compteur).
struct DiscTrackCounter {
    private(set) var number = 0
    private var key = ""
    private var backwardsUntil: TimeInterval = 0

    static var shared = DiscTrackCounter()

    mutating func pressedPrevious(now: TimeInterval) { backwardsUntil = now + 4 }
    mutating func pressedNext() { backwardsUntil = 0 }

    mutating func observe(title: String, artist: String, now: TimeInterval) -> Int {
        guard !title.isEmpty else { return 0 }
        let new = title + "\u{1}" + artist
        if new != key {
            if number == 0 {
                number = 1
            } else if now < backwardsUntil {
                number = max(1, number - 1)
            } else {
                number = number % 99 + 1
            }
            key = new
            backwardsUntil = 0
        }
        return number
    }
}

/// Dessins partagés : disque, moyeu, chiffres à segments, pictogrammes.
enum DiscKit {
    static func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2) }

    static func disc(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, fill: CGColor) {
        ctx.setFillColor(fill)
        ctx.fillEllipse(in: circle(c, r))
    }

    static func ring(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, color: CGColor, width: CGFloat) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.strokeEllipse(in: circle(c, r))
    }

    static func annulus(_ c: CGPoint, _ outer: CGFloat, _ inner: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.addEllipse(in: circle(c, outer))
        p.addEllipse(in: circle(c, inner))
        return p
    }

    static func gradientFill(_ ctx: CGContext, _ path: CGPath, _ colors: [CGColor], _ stops: [CGFloat],
                             from: CGPoint, to: CGPoint, evenOdd: Bool = false) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip(using: evenOdd ? .evenOdd : .winding)
        Materials.linear(ctx, colors, stops, from: from, to: to)
        ctx.restoreGState()
    }

    static func shadowed(_ ctx: CGContext, _ path: CGPath, fill: CGColor, dy: CGFloat, blur: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        // Les ombres ne suivent pas la matrice courante : on les met à l'échelle à la main.
        let s = abs(ctx.ctm.a)
        ctx.setShadow(offset: CGSize(width: -dy * s * 0.35, height: -dy * s), blur: blur * s, color: Materials.gray(0, alpha))
        ctx.addPath(path)
        ctx.setFillColor(fill)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// Couronne métallique : reflets alternés autour du cercle, comme un métal tourné éclairé en haut à gauche.
    static func metalRing(_ ctx: CGContext, _ c: CGPoint, outer: CGFloat, inner: CGFloat, tint: (CGFloat, CGFloat, CGFloat)) {
        ctx.saveGState()
        ctx.addPath(annulus(c, outer, inner))
        ctx.clip(using: .evenOdd)
        let n = 120
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi
            let light = 0.62 + 0.3 * cos(a - 2.25) + 0.14 * cos(2 * (a - 0.7))
            ctx.setFillColor(Materials.rgb(min(1, tint.0 * light), min(1, tint.1 * light), min(1, tint.2 * light)))
            ctx.move(to: c)
            ctx.addArc(center: c, radius: outer + 1, startAngle: a, endAngle: a + 2 * .pi / CGFloat(n) + 0.012, clockwise: false)
            ctx.fillPath()
        }
        ctx.restoreGState()
        ring(ctx, c, outer - 0.5, color: Materials.gray(0, 0.45), width: 1)
        ring(ctx, c, outer - 1.6, color: Materials.gray(1, 0.3), width: 0.7)
        ring(ctx, c, inner + 0.5, color: Materials.gray(0, 0.55), width: 1)
    }

    /// Décomposition de la lumière : secteurs colorés dans une couronne.
    static func iridescence(_ ctx: CGContext, _ c: CGPoint, outer: CGFloat, inner: CGFloat, alpha: CGFloat) {
        ctx.saveGState()
        ctx.addPath(annulus(c, outer, inner))
        ctx.clip(using: .evenOdd)
        let n = 180
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * 2 * .pi
            // Deux faisceaux opposés, chacun parcourant le spectre.
            var d = (a - 2.2).truncatingRemainder(dividingBy: .pi)
            if d > .pi / 2 { d -= .pi } else if d < -.pi / 2 { d += .pi }
            let strength = exp(-d * d / 0.16)
            guard strength > 0.02 else { continue }
            let hue = max(0, min(0.85, 0.42 + d * 0.75))
            let color = NSColor(hue: hue, saturation: 0.8, brightness: 1, alpha: alpha * strength)
                .usingColorSpace(.sRGB)?.cgColor ?? Materials.gray(1, 0)
            ctx.setFillColor(color)
            ctx.move(to: c)
            ctx.addArc(center: c, radius: outer + 1, startAngle: a, endAngle: a + 2 * .pi / CGFloat(n), clockwise: false)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    static func curvedText(_ ctx: CGContext, _ string: String, center c: CGPoint, radius: CGFloat, size: CGFloat, color: CGColor) {
        // Chaque lettre occupe sa propre largeur, sinon les « I » laissent des trous.
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let letters = string.map { String($0) }
        let widths = letters.map { ($0 as NSString).size(withAttributes: [.font: font]).width + size * 0.12 }
        var angle = -CGFloat.pi / 2 - widths.reduce(0, +) / radius / 2
        for (letter, width) in zip(letters, widths) {
            angle += width / radius / 2
            ctx.saveGState()
            ctx.translateBy(x: c.x + cos(angle) * radius, y: c.y + sin(angle) * radius)
            ctx.rotate(by: angle + .pi / 2)
            Materials.text(letter, in: ctx, center: .zero, size: size, weight: .semibold, color: color)
            ctx.restoreGState()
            angle += width / radius / 2
        }
    }

    /// Face imprimée, posée vers le haut : la pochette couvre le disque, seul le moyeu reste transparent.
    static func labelFace(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat, artwork: NSImage?, title: String, artist: String) {
        // Tranche en polycarbonate, visible sur un liseré.
        ctx.addPath(annulus(c, r, r * 0.345))
        ctx.setFillColor(Materials.gray(0.82))
        ctx.fillPath(using: .evenOdd)
        iridescence(ctx, c, outer: r, inner: r * 0.972, alpha: 0.65)
        let printed = annulus(c, r * 0.966, r * 0.345)
        ctx.saveGState()
        ctx.addPath(printed)
        ctx.clip(using: .evenOdd)
        let box = circle(c, r * 0.966)
        if let cg = artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let ratio = CGFloat(cg.width) / CGFloat(max(cg.height, 1))
            var target = box
            if ratio > 1 { target = box.insetBy(dx: -box.width * (ratio - 1) / 2, dy: 0) }
            else { target = box.insetBy(dx: 0, dy: -box.height * (1 / ratio - 1) / 2) }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: target)
        } else {
            // Disque sans pochette : sérigraphie maison, deux tons.
            Materials.linear(ctx, [Materials.rgb(0.90, 0.87, 0.80), Materials.rgb(0.72, 0.70, 0.66)], [0, 1],
                             from: CGPoint(x: box.minX, y: box.maxY), to: CGPoint(x: box.maxX, y: box.minY))
            ctx.setFillColor(Materials.rgb(0.76, 0.30, 0.16))
            ctx.fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: r * 0.5))
            var v = r * 0.94
            while v > r * 0.8 {
                ring(ctx, c, v, color: Materials.gray(0.15, 0.25), width: 0.6)
                v -= r * 0.035
            }
            let ink = Materials.gray(0.12)
            Materials.text(title.isEmpty ? "PLATINE" : title, in: ctx, center: CGPoint(x: c.x, y: c.y + r * 0.6),
                           size: r * 0.1, weight: .heavy, color: ink, maxWidth: r * 1.25)
            Materials.text(artist, in: ctx, center: CGPoint(x: c.x, y: c.y + r * 0.47), size: r * 0.07,
                           weight: .medium, color: ink, maxWidth: r * 1.3)
            Materials.text("PLATINE", in: ctx, center: CGPoint(x: c.x, y: c.y - r * 0.64), size: r * 0.11,
                           weight: .black, color: Materials.gray(0.97), kern: r * 0.03)
        }
        // Vernis : un léger voile clair en haut à gauche, sombre en bas à droite.
        Materials.linear(ctx, [Materials.gray(1, 0.16), Materials.gray(1, 0), Materials.gray(0, 0.14)], [0, 0.5, 1],
                         from: CGPoint(x: box.minX, y: box.maxY), to: CGPoint(x: box.maxX, y: box.minY))
        if artwork != nil {
            ring(ctx, c, r * 0.9, color: Materials.gray(0, 0.11), width: r * 0.11)
            curvedText(ctx, String(localized: "AUDIO NUMÉRIQUE · STÉRÉO · PLATINE"), center: c, radius: r * 0.9,
                       size: r * 0.052, color: Materials.gray(1, 0.82))
        }
        ctx.restoreGState()
        ring(ctx, c, r * 0.966, color: Materials.gray(1, 0.45), width: 0.8)
        ring(ctx, c, r - 0.5, color: Materials.gray(0.2, 0.7), width: 1)
        clearHub(ctx, center: c, radius: r)
    }

    /// Moyeu transparent : bande miroir, anneau d'empilage, trou central.
    static func clearHub(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        // Bande miroir (le métal s'arrête là).
        ctx.saveGState()
        ctx.addPath(annulus(c, r * 0.345, r * 0.285))
        ctx.clip(using: .evenOdd)
        Materials.linear(ctx, [Materials.gray(0.95), Materials.gray(0.55), Materials.gray(0.85)], [0, 0.55, 1],
                         from: CGPoint(x: c.x - r * 0.35, y: c.y + r * 0.35), to: CGPoint(x: c.x + r * 0.35, y: c.y - r * 0.35))
        ctx.restoreGState()
        iridescence(ctx, c, outer: r * 0.345, inner: r * 0.285, alpha: 0.55)
        // Plastique clair : on voit à travers jusqu'au fond de la cuve.
        ctx.addPath(annulus(c, r * 0.285, r * 0.125))
        ctx.setFillColor(Materials.gray(0.9, 0.17))
        ctx.fillPath(using: .evenOdd)
        ring(ctx, c, r * 0.285, color: Materials.gray(1, 0.55), width: 0.8)
        ring(ctx, c, r * 0.235, color: Materials.gray(1, 0.6), width: 1.6)
        ring(ctx, c, r * 0.222, color: Materials.gray(0, 0.25), width: 0.8)
        ring(ctx, c, r * 0.128, color: Materials.gray(0.95, 0.9), width: 1.2)
    }

    /// Face de lecture : métal nu et irisation. On ne la voit que si l'on retourne le disque.
    static func dataFace(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        ctx.addPath(annulus(c, r, r * 0.345))
        ctx.setFillColor(Materials.gray(0.78))
        ctx.fillPath(using: .evenOdd)
        gradientFill(ctx, annulus(c, r * 0.97, r * 0.345), [Materials.gray(0.9), Materials.gray(0.52), Materials.gray(0.82)],
                     [0, 0.55, 1], from: CGPoint(x: c.x - r, y: c.y + r), to: CGPoint(x: c.x + r, y: c.y - r), evenOdd: true)
        iridescence(ctx, c, outer: r * 0.96, inner: r * 0.37, alpha: 0.72)
        var v = r * 0.95
        while v > r * 0.38 {
            ring(ctx, c, v, color: Materials.gray(1, 0.1), width: 0.35)
            v -= 1.6
        }
        // Limite de la zone gravée : les plages se devinent.
        for f in [0.83, 0.66, 0.52] as [CGFloat] { ring(ctx, c, r * f, color: Materials.gray(0.15, 0.2), width: 0.8) }
        ring(ctx, c, r - 0.5, color: Materials.gray(0.2, 0.7), width: 1)
        clearHub(ctx, center: c, radius: r)
    }

    /// Reflets fixes au-dessus du disque : la lumière ne tourne pas avec lui.
    static func glint(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        iridescence(ctx, c, outer: r, inner: r * 0.94, alpha: 0.4)
        iridescence(ctx, c, outer: r * 0.345, inner: r * 0.285, alpha: 0.5)
        ctx.saveGState()
        ctx.addPath(annulus(c, r * 0.966, r * 0.345))
        ctx.clip(using: .evenOdd)
        for (angle, a) in [(CGFloat(2.3), CGFloat(0.11)), (CGFloat(-0.85), CGFloat(0.06))] {
            for i in 0..<10 {
                let spread = CGFloat(i + 1) * 0.028
                ctx.setFillColor(Materials.gray(1, a / 6))
                ctx.move(to: c)
                ctx.addArc(center: c, radius: r, startAngle: angle - spread, endAngle: angle + spread, clockwise: false)
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
    }

    /// Axe du moteur et ses trois billes-ressorts qui retiennent le disque.
    static func spindle(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        let body = CGPath(ellipseIn: circle(c, r), transform: nil)
        shadowed(ctx, body, fill: Materials.gray(0.16), dy: 2.5, blur: 4, alpha: 0.6)
        gradientFill(ctx, body, [Materials.gray(0.40), Materials.gray(0.09)], [0, 1],
                     from: CGPoint(x: c.x - r, y: c.y + r), to: CGPoint(x: c.x + r, y: c.y - r))
        for i in 0..<3 {
            let a = CGFloat(i) * 2 * .pi / 3 + .pi / 2
            let p = CGPoint(x: c.x + cos(a) * r * 0.68, y: c.y + sin(a) * r * 0.68)
            disc(ctx, p, r * 0.27, fill: Materials.gray(0.04))
            disc(ctx, p, r * 0.19, fill: Materials.gray(0.72))
            disc(ctx, CGPoint(x: p.x - r * 0.05, y: p.y + r * 0.06), r * 0.07, fill: Materials.gray(1, 0.9))
        }
        ring(ctx, c, r - 0.6, color: Materials.gray(1, 0.3), width: 1)
        disc(ctx, c, r * 0.36, fill: Materials.gray(0.22))
        ring(ctx, c, r * 0.36, color: Materials.gray(0.65), width: 0.8)
    }

    /// Le fond de la cuve : plastique noir, fente de la lentille et son chariot.
    static func well(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat) {
        let path = CGPath(ellipseIn: circle(c, r), transform: nil)
        gradientFill(ctx, path, [Materials.gray(0.02), Materials.gray(0.13)], [0, 1],
                     from: CGPoint(x: c.x - r, y: c.y + r), to: CGPoint(x: c.x + r, y: c.y - r))
        ring(ctx, c, r * 0.8, color: Materials.gray(1, 0.05), width: 1)
        ring(ctx, c, r * 0.5, color: Materials.gray(1, 0.05), width: 1)
        // Fente radiale du chariot, vers le bas à droite.
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: -0.9)
        let slot = CGRect(x: r * 0.32, y: -r * 0.12, width: r * 0.58, height: r * 0.24)
        ctx.addPath(Materials.roundedRect(slot, r * 0.11))
        ctx.setFillColor(Materials.gray(0))
        ctx.fillPath()
        ctx.addPath(Materials.roundedRect(CGRect(x: r * 0.37, y: -r * 0.085, width: r * 0.24, height: r * 0.17), 4))
        ctx.setFillColor(Materials.gray(0.24))
        ctx.fillPath()
        let lens = CGPoint(x: r * 0.49, y: 0)
        disc(ctx, lens, r * 0.06, fill: Materials.gray(0.55))
        disc(ctx, lens, r * 0.042, fill: Materials.rgb(0.12, 0.10, 0.28))
        disc(ctx, CGPoint(x: lens.x - r * 0.012, y: lens.y + r * 0.015), r * 0.012, fill: Materials.gray(1, 0.8))
        ctx.restoreGState()
        ring(ctx, c, r - 1, color: Materials.gray(1, 0.1), width: 1.5)
    }

    // MARK: Afficheur

    private static let segmentMap: [Character: [Int]] = [
        "0": [0, 1, 2, 3, 4, 5], "1": [1, 2], "2": [0, 1, 6, 4, 3], "3": [0, 1, 6, 2, 3], "4": [5, 6, 1, 2],
        "5": [0, 5, 6, 2, 3], "6": [0, 5, 6, 4, 2, 3], "7": [0, 1, 2], "8": [0, 1, 2, 3, 4, 5, 6],
        "9": [0, 1, 2, 3, 5, 6], "-": [6], " ": [],
    ]

    /// Chiffres à sept segments, avec les segments éteints en filigrane. Renvoie la largeur occupée.
    @discardableResult
    static func segments(_ ctx: CGContext, _ string: String, at origin: CGPoint, height h: CGFloat, ink: CGColor) -> CGFloat {
        let w = h * 0.54, t = h * 0.125, gap = h * 0.2
        var x: CGFloat = 0
        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.08, d: 1, tx: 0, ty: 0))
        let ghost = ink.copy(alpha: 0.09) ?? ink
        for ch in string {
            if ch == ":" {
                ctx.setFillColor(ink)
                ctx.fill(CGRect(x: x, y: h * 0.25, width: t, height: t))
                ctx.fill(CGRect(x: x, y: h * 0.65, width: t, height: t))
                x += t + gap
                continue
            }
            let lit = segmentMap[ch] ?? []
            // a, b, c, d, e, f, g : (centre, horizontal)
            let parts: [(CGPoint, Bool)] = [
                (CGPoint(x: w / 2, y: h - t / 2), true), (CGPoint(x: w - t / 2, y: h * 0.73), false),
                (CGPoint(x: w - t / 2, y: h * 0.27), false), (CGPoint(x: w / 2, y: t / 2), true),
                (CGPoint(x: t / 2, y: h * 0.27), false), (CGPoint(x: t / 2, y: h * 0.73), false),
                (CGPoint(x: w / 2, y: h / 2), true),
            ]
            for (i, part) in parts.enumerated() {
                let len = (part.1 ? w - t : h / 2 - t * 0.7) / 2, half = t / 2
                let c = CGPoint(x: x + part.0.x, y: part.0.y)
                let pts = [CGPoint(x: -len - half * 0.6, y: 0), CGPoint(x: -len, y: half), CGPoint(x: len, y: half),
                           CGPoint(x: len + half * 0.6, y: 0), CGPoint(x: len, y: -half), CGPoint(x: -len, y: -half)]
                    .map { part.1 ? CGPoint(x: c.x + $0.x, y: c.y + $0.y) : CGPoint(x: c.x + $0.y, y: c.y + $0.x) }
                ctx.addLines(between: pts)
                ctx.closePath()
                ctx.setFillColor(lit.contains(i) ? ink : ghost)
                ctx.fillPath()
            }
            x += w + gap
        }
        ctx.restoreGState()
        return x - gap
    }

    static func timeString(_ seconds: Double) -> String {
        let s = seconds.isFinite ? min(max(Int(seconds), 0), 99 * 60 + 59) : 0
        return String(format: "%2d:%02d", s / 60, s % 60)
    }

    /// Texte d'un afficheur trop étroit : les caractères défilent d'un cran à la fois.
    static func marquee(_ text: String, width: Int, step: Int) -> String {
        guard text.count > width else { return text }
        let loop = Array(text + "   •   ")
        // Quelques crans d'arrêt au début, pour lire le commencement.
        let cycle = loop.count + 6
        let offset = max(0, step % cycle - 6)
        return String((0..<width).map { loop[(offset + $0) % loop.count] })
    }

    static func leftText(_ ctx: CGContext, _ string: String, x: CGFloat, midY: CGFloat, size: CGFloat, color: CGColor,
                         bold: Bool = false, kern: CGFloat = 0) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let font = NSFont(name: bold ? "Menlo-Bold" : "Menlo-Regular", size: size) ?? .systemFont(ofSize: size)
        let s = NSAttributedString(string: string, attributes: [
            .font: font, .foregroundColor: NSColor(cgColor: color) ?? .black, .kern: kern,
        ])
        s.draw(at: CGPoint(x: x, y: midY - s.size().height / 2))
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: Pictogrammes (tracés, pas des caractères)

    enum Glyph { case previous, playPause, next, stop, play, pause, eject }

    static func glyph(_ ctx: CGContext, _ g: Glyph, at c: CGPoint, size s: CGFloat, color: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.setFillColor(color)
        func triangle(_ x: CGFloat, _ dir: CGFloat, _ w: CGFloat) {
            ctx.addLines(between: [CGPoint(x: x - dir * w / 2, y: s / 2), CGPoint(x: x + dir * w / 2, y: 0),
                                   CGPoint(x: x - dir * w / 2, y: -s / 2)])
            ctx.closePath()
            ctx.fillPath()
        }
        func bar(_ x: CGFloat, _ w: CGFloat) { ctx.fill(CGRect(x: x - w / 2, y: -s / 2, width: w, height: s)) }
        switch g {
        case .previous: bar(-s * 0.62, s * 0.18); triangle(-s * 0.2, -1, s * 0.62); triangle(s * 0.42, -1, s * 0.62)
        case .next: triangle(-s * 0.42, 1, s * 0.62); triangle(s * 0.2, 1, s * 0.62); bar(s * 0.62, s * 0.18)
        case .playPause: triangle(-s * 0.3, 1, s * 0.7); bar(s * 0.28, s * 0.2); bar(s * 0.6, s * 0.2)
        case .play: triangle(0, 1, s * 0.85)
        case .pause: bar(-s * 0.24, s * 0.26); bar(s * 0.24, s * 0.26)
        case .stop: ctx.fill(CGRect(x: -s * 0.4, y: -s * 0.4, width: s * 0.8, height: s * 0.8))
        case .eject:
            ctx.addLines(between: [CGPoint(x: -s * 0.5, y: -s * 0.05), CGPoint(x: 0, y: s * 0.5), CGPoint(x: s * 0.5, y: -s * 0.05)])
            ctx.closePath()
            ctx.fillPath()
            ctx.fill(CGRect(x: -s * 0.5, y: -s * 0.45, width: s, height: s * 0.2))
        }
        ctx.restoreGState()
    }
}

/// Mouvement du couvercle : il se replie sur sa charnière puis réapparaît dressé à l'arrière.
extension CALayer {
    func discLidScale(_ to: CGFloat, delay: CFTimeInterval, duration: CFTimeInterval, animated: Bool) {
        removeAnimation(forKey: "lid")
        let from = (presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat) ?? (value(forKeyPath: "transform.scale.y") as? CGFloat) ?? 1
        setValue(to, forKeyPath: "transform.scale.y")
        guard animated, !Motion.reduced else { return }
        let a = CABasicAnimation(keyPath: "transform.scale.y")
        a.fromValue = from
        a.toValue = to
        a.duration = duration
        a.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
        a.fillMode = .backwards
        a.timingFunction = CAMediaTimingFunction(name: to > from ? .easeOut : .easeIn)
        add(a, forKey: "lid")
    }

    /// Retourne une pièce autour de son axe vertical.
    func discFlip(animated: Bool) {
        guard animated, !Motion.reduced else { return }
        let a = CAKeyframeAnimation(keyPath: "transform.scale.x")
        a.values = [1, 0.04, 1]
        a.duration = 0.36
        add(a, forKey: "flip")
    }
}

// MARK: - Lecteur CD de table

/// Lecteur CD à chargement par le dessus : couvercle à charnière, moyeu à clips, pupitre avec afficheur.
/// Le bouton OPEN lève le couvercle ; couvercle levé, un clic sur le disque le retourne.
final class CDPlayerView: DeckView {
    override class var design: CGSize { CGSize(width: 440, height: 528) }

    private let discLayer = CALayer()
    private let glint = CALayer()
    private let cap = CALayer()
    private let lid = CALayer()
    private let lidUp = CALayer()
    private let lcd = CALayer()
    private let led = CALayer()
    private var keys: [CALayer] = []
    private var bars: [CALayer] = []

    private(set) var lidOpen = false
    private(set) var discFlipped = false
    private var stopped = false
    private var wasPlaying = false
    private var lastTitle = ""
    private var ticks = 0
    private var lcdSignature = ""

    private static let center = CGPoint(x: 220, y: 286)
    private static let discRadius: CGFloat = 128
    private static let wellRadius: CGFloat = 133
    private static let lidRadius: CGFloat = 146
    private static let hingeY: CGFloat = 440
    private static let glass = CGRect(x: 36, y: 46, width: 200, height: 72)
    static let seekBar = CGRect(x: 48, y: 49, width: 176, height: 12)

    private enum Key: Int, CaseIterable { case previous, playPause, next, stop, open }

    private static func keyRect(_ key: Key) -> CGRect {
        switch key {
        case .previous: return CGRect(x: 249, y: 52, width: 34, height: 34)
        case .playPause: return CGRect(x: 286, y: 49, width: 40, height: 40)
        case .next: return CGRect(x: 329, y: 52, width: 34, height: 34)
        case .stop: return CGRect(x: 375, y: 52, width: 34, height: 34)
        case .open: return CGRect(x: 252, y: 99, width: 154, height: 22)
        }
    }

    override var buttons: [(Action, CGRect)] {
        [(.previous, Self.keyRect(.previous)), (.playPause, Self.keyRect(.playPause)), (.next, Self.keyRect(.next))]
    }

    // MARK: Matières propres à chaque finition

    private struct Style {
        var metal: (CGFloat, CGFloat, CGFloat)
        var panelTop: CGColor, panelBottom: CGColor
        var keyTop: CGColor, keyBottom: CGColor, keyInk: CGColor
        var lcdTop: CGColor, lcdBottom: CGColor, ink: CGColor
        var print: CGColor, panelPrint: CGColor
    }

    private var style: Style {
        let g = Materials.gray, c = Materials.rgb
        switch state.finish {
        case .satin:
            return Style(metal: (0.80, 0.81, 0.83), panelTop: g(0.10, 1), panelBottom: g(0.035, 1),
                         keyTop: g(0.30, 1), keyBottom: g(0.11, 1), keyInk: g(0.92, 1),
                         lcdTop: c(0.13, 0.085, 0.03, 1), lcdBottom: c(0.19, 0.12, 0.04, 1), ink: c(1.0, 0.66, 0.20, 1),
                         print: g(0.72, 1), panelPrint: g(0.55, 1))
        case .walnut:
            return Style(metal: (0.98, 0.80, 0.48), panelTop: c(0.87, 0.75, 0.52, 1), panelBottom: c(0.66, 0.52, 0.31, 1),
                         keyTop: c(0.99, 0.91, 0.70, 1), keyBottom: c(0.70, 0.54, 0.29, 1), keyInk: c(0.22, 0.13, 0.05, 1),
                         lcdTop: c(0.93, 0.66, 0.27, 1), lcdBottom: c(0.98, 0.77, 0.38, 1), ink: c(0.22, 0.11, 0.02, 1),
                         print: c(0.95, 0.84, 0.62, 1), panelPrint: c(0.25, 0.15, 0.06, 1))
        case .aluminium:
            return Style(metal: (0.92, 0.94, 0.97), panelTop: g(0.30, 1), panelBottom: g(0.19, 1),
                         keyTop: g(0.95, 1), keyBottom: g(0.62, 1), keyInk: g(0.12, 1),
                         lcdTop: c(0.04, 0.13, 0.27, 1), lcdBottom: c(0.07, 0.22, 0.40, 1), ink: c(0.70, 0.93, 1.0, 1),
                         print: g(0.22, 1), panelPrint: g(0.80, 1))
        case .ivory:
            return Style(metal: (0.90, 0.91, 0.93), panelTop: c(0.90, 0.87, 0.80, 1), panelBottom: c(0.80, 0.76, 0.67, 1),
                         keyTop: c(1.0, 0.99, 0.96, 1), keyBottom: c(0.83, 0.80, 0.73, 1), keyInk: c(0.80, 0.30, 0.10, 1),
                         lcdTop: c(0.62, 0.69, 0.57, 1), lcdBottom: c(0.73, 0.79, 0.66, 1), ink: c(0.10, 0.15, 0.10, 1),
                         print: c(0.35, 0.31, 0.26, 1), panelPrint: c(0.35, 0.31, 0.26, 1))
        }
    }

    // MARK: Construction

    override func buildLayers() {
        body.shadowOpacity = 0.5
        [discLayer, glint, cap].forEach { layer?.addSublayer($0) }
        layer?.addSublayer(lid)
        layer?.addSublayer(lidUp)
        lidUp.setValue(0, forKeyPath: "transform.scale.y")
        lidUp.isHidden = true
        layer?.addSublayer(lcd)
        for _ in 0..<14 {
            let b = CALayer()
            layer?.addSublayer(b)
            bars.append(b)
        }
        for _ in Key.allCases {
            let k = CALayer()
            layer?.addSublayer(k)
            keys.append(k)
        }
        layer?.addSublayer(led)
    }

    override func drawBody(_ ctx: CGContext) {
        let s = style
        let top = CGRect(x: 14, y: 34, width: 412, height: 422)
        // Épaisseur du coffret : le chant avant, puis deux pieds.
        for x in [44.0, 348.0] as [CGFloat] {
            ctx.addPath(Materials.roundedRect(CGRect(x: x, y: 8, width: 48, height: 14), 5))
            ctx.setFillColor(Materials.gray(0.06))
            ctx.fillPath()
        }
        let lip = Materials.roundedRect(CGRect(x: 14, y: 16, width: 412, height: 60), 22)
        ctx.saveGState()
        ctx.addPath(lip)
        ctx.clip()
        Materials.fill(ctx, CGRect(x: 14, y: 16, width: 412, height: 60), finish: state.finish, seed: 3)
        ctx.setFillColor(Materials.gray(0, state.finish.isLight ? 0.28 : 0.45))
        ctx.fill(CGRect(x: 14, y: 16, width: 412, height: 60))
        ctx.restoreGState()
        // Dessus.
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(top, 24))
        ctx.clip()
        Materials.fill(ctx, top, finish: state.finish)
        ctx.restoreGState()
        ctx.addPath(Materials.roundedRect(top.insetBy(dx: 0.8, dy: 0.8), 23))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.65 : 0.2))
        ctx.setLineWidth(1.4)
        ctx.strokePath()

        // Cuve du disque et sa collerette métallique.
        let c = Self.center
        DiscKit.shadowed(ctx, CGPath(ellipseIn: DiscKit.circle(c, Self.lidRadius - 7), transform: nil),
                         fill: Materials.gray(0.05), dy: 1, blur: 5, alpha: 0.45)
        DiscKit.metalRing(ctx, c, outer: Self.lidRadius - 7, inner: Self.wellRadius, tint: s.metal)
        DiscKit.well(ctx, center: c, radius: Self.wellRadius)
        DiscKit.spindle(ctx, center: c, radius: Self.discRadius * 0.12)

        // Charnière à l'arrière : deux chapes et leur axe.
        let axle = CGRect(x: 160, y: Self.hingeY - 1, width: 120, height: 6)
        DiscKit.gradientFill(ctx, Materials.roundedRect(axle, 3), [Materials.gray(0.85), Materials.gray(0.3)], [0, 1],
                             from: CGPoint(x: 0, y: axle.maxY), to: CGPoint(x: 0, y: axle.minY))
        for x in [160.0, 252.0] as [CGFloat] {
            let block = CGRect(x: x, y: Self.hingeY - 6, width: 28, height: 18)
            DiscKit.shadowed(ctx, Materials.roundedRect(block, 4), fill: Materials.gray(0.3), dy: 2, blur: 3, alpha: 0.5)
            DiscKit.gradientFill(ctx, Materials.roundedRect(block, 4),
                                 [Materials.rgb(min(1, s.metal.0 * 0.95), min(1, s.metal.1 * 0.95), min(1, s.metal.2 * 0.95)),
                                  Materials.rgb(s.metal.0 * 0.45, s.metal.1 * 0.45, s.metal.2 * 0.45)], [0, 1],
                                 from: CGPoint(x: 0, y: block.maxY), to: CGPoint(x: 0, y: block.minY))
        }

        // Sérigraphie dans les angles laissés libres par le couvercle.
        DiscKit.leftText(ctx, "PLATINE", x: 30, midY: 436, size: 13, color: s.print, bold: true, kern: 3)
        DiscKit.leftText(ctx, "CD · 01", x: 360, midY: 436, size: 9, color: s.print, bold: true, kern: 1)
        DiscKit.leftText(ctx, "CHARGEMENT", x: 30, midY: 156, size: 6.5, color: s.print, kern: 1)
        DiscKit.leftText(ctx, String(localized: "PAR LE DESSUS"), x: 30, midY: 147, size: 6.5, color: s.print, kern: 1)
        DiscKit.leftText(ctx, "16 bits", x: 372, midY: 156, size: 6.5, color: s.print, kern: 1)
        DiscKit.leftText(ctx, "44,1 kHz", x: 372, midY: 147, size: 6.5, color: s.print, kern: 1)

        // Pupitre.
        let panel = CGRect(x: 24, y: 39, width: 392, height: 90)
        DiscKit.shadowed(ctx, Materials.roundedRect(panel, 11), fill: s.panelBottom, dy: 1.5, blur: 3, alpha: 0.5)
        DiscKit.gradientFill(ctx, Materials.roundedRect(panel, 11), [s.panelTop, s.panelBottom], [0, 1],
                             from: CGPoint(x: 0, y: panel.maxY), to: CGPoint(x: 0, y: panel.minY))
        var y = panel.minY + 1
        var r = SeededRandom(seed: 11)
        while y < panel.maxY - 1 {
            ctx.setFillColor(Materials.gray(r.next() < 0.5 ? 0 : 1, 0.05 * CGFloat(r.next())))
            ctx.fill(CGRect(x: panel.minX + 3, y: y, width: panel.width - 6, height: 0.6))
            y += 0.9
        }
        ctx.addPath(Materials.roundedRect(panel.insetBy(dx: 0.6, dy: 0.6), 10.4))
        ctx.setStrokeColor(Materials.gray(1, 0.3))
        ctx.setLineWidth(1)
        ctx.strokePath()
        // Logement de l'afficheur et des touches.
        ctx.addPath(Materials.roundedRect(Self.glass.insetBy(dx: -4, dy: -4), 7))
        ctx.setFillColor(Materials.gray(0.02))
        ctx.fillPath()
        for key in Key.allCases {
            let k = Self.keyRect(key).insetBy(dx: -2, dy: -2)
            ctx.addPath(Materials.roundedRect(k, k.height / 2))
            ctx.setFillColor(Materials.gray(0, 0.55))
            ctx.fillPath()
        }
        Materials.text(String(localized: "LECTURE"), in: ctx, center: CGPoint(x: 306, y: 43.5), size: 5.5, color: s.panelPrint, kern: 1.5)
        Materials.text("STOP", in: ctx, center: CGPoint(x: 392, y: 44.5), size: 5.5, color: s.panelPrint, kern: 1.5)
    }

    override func layoutParts() {
        let c = Self.center, r = Self.discRadius
        place(discLayer, DiscKit.circle(c, r))
        discLayer.contents = image(of: DiscKit.circle(c, r)) { ctx in
            if discFlipped {
                DiscKit.dataFace(ctx, center: c, radius: r)
            } else {
                DiscKit.labelFace(ctx, center: c, radius: r, artwork: state.artwork, title: state.title, artist: state.artist)
            }
        }
        place(glint, DiscKit.circle(c, r))
        glint.contents = image(of: DiscKit.circle(c, r)) { DiscKit.glint($0, center: c, radius: r) }
        let capBox = DiscKit.circle(c, 24)
        place(cap, capBox)
        cap.contents = image(of: capBox) { DiscKit.spindle($0, center: c, radius: r * 0.135) }

        let R = Self.lidRadius
        let closed = CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: Self.hingeY + 2 - (c.y - R))
        place(lid, closed, anchor: CGPoint(x: 0.5, y: 1))
        lid.contents = image(of: closed) { drawClosedLid($0) }
        let up = CGRect(x: c.x - R, y: Self.hingeY, width: R * 2, height: 86)
        place(lidUp, up, anchor: CGPoint(x: 0.5, y: 0))
        lidUp.contents = image(of: up) { drawRaisedLid($0, in: up) }

        place(lcd, Self.glass)
        lcdSignature = ""

        for key in Key.allCases {
            let rect = Self.keyRect(key), box = rect.insetBy(dx: -3, dy: -4)
            let l = keys[key.rawValue]
            place(l, box)
            l.contents = image(of: box) { drawCap($0, rect, key) }
        }
        place(led, CGRect(x: 241, y: 107.5, width: 5, height: 5))
        led.cornerRadius = 2.5 * k
        applyLid(animated: false)
        updateLCD()
    }

    private func place(_ l: CALayer, _ r: CGRect, anchor: CGPoint = CGPoint(x: 0.5, y: 0.5)) {
        l.anchorPoint = anchor
        l.bounds = CGRect(origin: .zero, size: scaled(r).size)
        l.position = scaled(CGPoint(x: r.minX + r.width * anchor.x, y: r.minY + r.height * anchor.y))
    }

    /// Image d'une pièce, dessinée en coordonnées de la grille.
    private func image(of r: CGRect, _ draw: (CGContext) -> Void) -> CGImage? {
        Materials.image(scaled(r).size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            ctx.translateBy(x: -r.minX, y: -r.minY)
            draw(ctx)
        }
    }

    private func drawClosedLid(_ ctx: CGContext) {
        let c = Self.center, R = Self.lidRadius
        let s = style
        // Verre fumé : presque invisible au centre, deux reflets francs.
        ctx.saveGState()
        ctx.addEllipse(in: DiscKit.circle(c, R - 10))
        ctx.clip()
        ctx.setFillColor(Materials.gray(0.04, 0.17))
        ctx.fill(DiscKit.circle(c, R))
        Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.24), Materials.gray(1, 0.04),
                               Materials.gray(1, 0.14), Materials.gray(1, 0)],
                         [0.16, 0.24, 0.33, 0.36, 0.42], from: CGPoint(x: c.x - R, y: c.y + R), to: CGPoint(x: c.x + R, y: c.y - R))
        ctx.restoreGState()
        ctx.addArc(center: c, radius: R - 17, startAngle: -1.3, endAngle: -0.25, clockwise: false)
        ctx.setStrokeColor(Materials.gray(1, 0.3))
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        ctx.strokePath()
        // Bord épais du plexiglas et palet presseur, translucide : on devine le moyeu dessous.
        DiscKit.ring(ctx, c, R - 19, color: Materials.gray(1, 0.2), width: 1.2)
        DiscKit.ring(ctx, c, R - 21, color: Materials.gray(0, 0.18), width: 1.2)
        let puck = CGPath(ellipseIn: DiscKit.circle(c, 31), transform: nil)
        DiscKit.shadowed(ctx, puck, fill: Materials.gray(0.9, 0.16), dy: 3, blur: 5, alpha: 0.45)
        DiscKit.gradientFill(ctx, puck, [Materials.gray(1, 0.4), Materials.gray(1, 0.06), Materials.gray(0, 0.16)], [0, 0.55, 1],
                             from: CGPoint(x: c.x - 31, y: c.y + 31), to: CGPoint(x: c.x + 31, y: c.y - 31))
        DiscKit.ring(ctx, c, 30.3, color: Materials.gray(1, 0.55), width: 1.2)
        DiscKit.metalRing(ctx, c, outer: 10, inner: 6, tint: s.metal)
        DiscKit.metalRing(ctx, c, outer: R, inner: R - 10, tint: s.metal)
        // Languette de préhension, à l'avant.
        let tab = CGRect(x: c.x - 26, y: c.y - R + 1, width: 52, height: 10)
        DiscKit.gradientFill(ctx, Materials.roundedRect(tab, 5), [Materials.gray(0.22), Materials.gray(0.05)], [0, 1],
                             from: CGPoint(x: 0, y: tab.maxY), to: CGPoint(x: 0, y: tab.minY))
        // Bras de charnière.
        for x in [c.x - 46, c.x + 34] {
            let arm = CGRect(x: x, y: c.y + R - 8, width: 12, height: Self.hingeY + 3 - (c.y + R - 8))
            DiscKit.shadowed(ctx, Materials.roundedRect(arm, 4), fill: Materials.gray(0.3), dy: 1.5, blur: 2, alpha: 0.45)
            DiscKit.gradientFill(ctx, Materials.roundedRect(arm, 4),
                                 [Materials.rgb(s.metal.0 * 0.95, s.metal.1 * 0.95, s.metal.2 * 0.95),
                                  Materials.rgb(s.metal.0 * 0.45, s.metal.1 * 0.45, s.metal.2 * 0.45)], [0, 1],
                                 from: CGPoint(x: arm.minX, y: 0), to: CGPoint(x: arm.maxX, y: 0))
        }
    }

    /// Couvercle dressé, vu en raccourci : on en voit le dessous et le palet presseur.
    private func drawRaisedLid(_ ctx: CGContext, in r: CGRect) {
        let s = style
        let oval = CGRect(x: r.minX + 2, y: r.minY + 8, width: r.width - 4, height: r.height - 12)
        for x in [r.midX - 46, r.midX + 34] {
            ctx.setFillColor(Materials.rgb(s.metal.0 * 0.5, s.metal.1 * 0.5, s.metal.2 * 0.5))
            ctx.fill(CGRect(x: x, y: r.minY, width: 12, height: 14))
        }
        ctx.setFillColor(Materials.rgb(s.metal.0 * 0.35, s.metal.1 * 0.35, s.metal.2 * 0.35))
        ctx.fillEllipse(in: oval.offsetBy(dx: 0, dy: -3))
        let rim = CGMutablePath()
        rim.addEllipse(in: oval)
        rim.addEllipse(in: oval.insetBy(dx: 11, dy: 5))
        DiscKit.gradientFill(ctx, rim, [Materials.rgb(min(1, s.metal.0 * 1.02), min(1, s.metal.1 * 1.02), min(1, s.metal.2 * 1.02)),
                                        Materials.rgb(s.metal.0 * 0.5, s.metal.1 * 0.5, s.metal.2 * 0.5)], [0, 1],
                             from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY), evenOdd: true)
        let pane = CGPath(ellipseIn: oval.insetBy(dx: 11, dy: 5), transform: nil)
        DiscKit.gradientFill(ctx, pane, [Materials.gray(0.55, 0.6), Materials.gray(0.15, 0.6), Materials.gray(0.35, 0.6)],
                             [0, 0.6, 1], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY))
        let puck = CGRect(x: r.midX - 24, y: oval.midY - 8, width: 48, height: 16)
        ctx.setFillColor(Materials.gray(0.08))
        ctx.fillEllipse(in: puck.offsetBy(dx: 0, dy: -3))
        DiscKit.gradientFill(ctx, CGPath(ellipseIn: puck, transform: nil), [Materials.gray(0.5), Materials.gray(0.14)], [0, 1],
                             from: CGPoint(x: puck.minX, y: puck.maxY), to: CGPoint(x: puck.maxX, y: puck.minY))
        ctx.setStrokeColor(Materials.gray(1, 0.35))
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: puck.insetBy(dx: 9, dy: 3))
    }

    private func drawCap(_ ctx: CGContext, _ rect: CGRect, _ key: Key) {
        let s = style
        let path = Materials.roundedRect(rect, rect.height / 2)
        DiscKit.shadowed(ctx, path, fill: s.keyBottom, dy: 2.5, blur: 3, alpha: 0.6)
        DiscKit.gradientFill(ctx, path, [s.keyTop, s.keyBottom], [0, 1],
                             from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.minX + rect.width * 0.3, y: rect.minY))
        let inner = rect.insetBy(dx: 3, dy: 3)
        DiscKit.gradientFill(ctx, Materials.roundedRect(inner, inner.height / 2), [s.keyBottom, s.keyTop], [0, 1],
                             from: CGPoint(x: rect.midX, y: inner.maxY), to: CGPoint(x: rect.midX, y: inner.minY))
        ctx.addPath(Materials.roundedRect(rect.insetBy(dx: 0.5, dy: 0.5), rect.height / 2))
        ctx.setStrokeColor(Materials.gray(1, 0.35))
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        let mid = CGPoint(x: rect.midX, y: rect.midY)
        switch key {
        case .previous: DiscKit.glyph(ctx, .previous, at: mid, size: 10, color: s.keyInk)
        case .playPause: DiscKit.glyph(ctx, .playPause, at: mid, size: 12, color: s.keyInk)
        case .next: DiscKit.glyph(ctx, .next, at: mid, size: 10, color: s.keyInk)
        case .stop: DiscKit.glyph(ctx, .stop, at: mid, size: 12, color: s.keyInk)
        case .open:
            DiscKit.glyph(ctx, .eject, at: CGPoint(x: rect.midX - 34, y: rect.midY), size: 9, color: s.keyInk)
            Materials.text("OPEN / CLOSE", in: ctx, center: CGPoint(x: rect.midX + 10, y: rect.midY), size: 8,
                           weight: .bold, color: s.keyInk, kern: 1.2)
        }
    }

    // MARK: Afficheur

    private var trackNumber: Int {
        DiscTrackCounter.shared.observe(title: state.title, artist: state.artist, now: CACurrentMediaTime())
    }

    private func updateLCD() {
        let s = style
        let hasDisc = !state.title.isEmpty
        let number = trackNumber
        let elapsed = stopped ? 0 : state.position
        let known = state.duration > 0
        let remaining = known ? max(0, state.duration - elapsed) : 0
        let status: String = lidOpen ? "OUVERT" : !hasDisc ? String(localized: "AUCUN DISQUE") : stopped ? "STOP" : state.playing ? String(localized: "LECTURE") : String(localized: "PAUSE")
        let line = state.artist.isEmpty ? state.title : state.title + " — " + state.artist
        let text = hasDisc ? DiscKit.marquee(line.uppercased(), width: 29, step: Motion.reduced ? 0 : ticks / 6) : String(localized: "INSÉREZ UN DISQUE")
        let signature = "\(number)|\(DiscKit.timeString(elapsed))|\(DiscKit.timeString(remaining))|\(known)|\(status)|\(text)|\(Int(state.progress * 176))|\(state.finish.rawValue)|\(k)"
        guard signature != lcdSignature else { return }
        lcdSignature = signature
        let g = Self.glass
        lcd.contents = image(of: g) { ctx in
            DiscKit.gradientFill(ctx, Materials.roundedRect(g, 4), [s.lcdTop, s.lcdBottom], [0, 1],
                                 from: CGPoint(x: 0, y: g.maxY), to: CGPoint(x: 0, y: g.minY))
            let ink = s.ink, faint = ink.copy(alpha: 0.6) ?? ink
            DiscKit.leftText(ctx, "PLAGE", x: g.minX + 8, midY: g.maxY - 8, size: 6, color: faint, bold: true)
            DiscKit.segments(ctx, number > 0 && hasDisc ? String(format: "%02d", number) : "  ",
                             at: CGPoint(x: g.minX + 8, y: g.minY + 32), height: 22, ink: ink)
            DiscKit.leftText(ctx, String(localized: "ÉCOULÉ"), x: g.minX + 48, midY: g.maxY - 8, size: 6, color: faint, bold: true)
            DiscKit.segments(ctx, hasDisc ? DiscKit.timeString(elapsed) : "     ",
                             at: CGPoint(x: g.minX + 45, y: g.minY + 32), height: 22, ink: ink)
            DiscKit.leftText(ctx, "RESTE", x: g.minX + 128, midY: g.minY + 52, size: 6, color: faint, bold: true)
            DiscKit.segments(ctx, hasDisc && known ? "-" + DiscKit.timeString(remaining) : "      ",
                             at: CGPoint(x: g.minX + 126, y: g.minY + 31), height: 15, ink: ink)
            DiscKit.leftText(ctx, text, x: g.minX + 8, midY: g.minY + 22, size: 9.5, color: ink, bold: true)
            // Barre de progression (cliquable).
            let bar = Self.seekBar
            for i in 0..<36 {
                let on = known && hasDisc && !stopped && Double(i) / 36 < state.progress
                ctx.setFillColor(ink.copy(alpha: on ? 1 : 0.14) ?? ink)
                ctx.fill(CGRect(x: bar.minX + CGFloat(i) * bar.width / 36, y: bar.minY + 4, width: 3.4, height: 4))
            }
            let statusX = g.maxX - 7 - CGFloat(status.count) * 3.95
            DiscKit.leftText(ctx, status, x: statusX, midY: g.maxY - 8, size: 6.5, color: ink, bold: true)
            if status == String(localized: "LECTURE") { DiscKit.glyph(ctx, .play, at: CGPoint(x: statusX - 6, y: g.maxY - 8), size: 5.5, color: ink) }
            if status == String(localized: "PAUSE") { DiscKit.glyph(ctx, .pause, at: CGPoint(x: statusX - 6, y: g.maxY - 8), size: 5.5, color: ink) }
            // Reflet de la vitre.
            ctx.saveGState()
            ctx.addPath(Materials.roundedRect(g, 4))
            ctx.clip()
            ctx.addLines(between: [CGPoint(x: g.minX, y: g.maxY), CGPoint(x: g.minX + 96, y: g.maxY),
                                   CGPoint(x: g.minX + 62, y: g.minY), CGPoint(x: g.minX, y: g.minY)])
            ctx.closePath()
            ctx.setFillColor(Materials.gray(1, 0.055))
            ctx.fillPath()
            ctx.setFillColor(Materials.gray(0, 0.3))
            ctx.fill(CGRect(x: g.minX, y: g.maxY - 2, width: g.width, height: 2))
            ctx.restoreGState()
        }
    }

    // MARK: État

    override func refresh() {
        if state.playing && !wasPlaying {
            // La lecture a repris (ici ou depuis une autre app) : un lecteur ne lit pas couvercle ouvert.
            stopped = false
            if lidOpen { setLid(open: false, animated: true) }
        }
        if state.title != lastTitle { stopped = false }
        wasPlaying = state.playing
        lastTitle = state.title
        let hasDisc = !state.title.isEmpty
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        discLayer.isHidden = !hasDisc
        glint.isHidden = !hasDisc || discFlipped
        cap.isHidden = !hasDisc
        led.backgroundColor = state.playing ? Materials.rgb(0.25, 1.0, 0.45) : Materials.rgb(0.55, 0.10, 0.06)
        updateLCD()
        CATransaction.commit()
        setRunning(state.playing)
    }

    override func tick() {
        if state.playing { ticks += 1 }
        let level = state.playing ? AudioLevelMonitor.shared.sample().level : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let s = style
        // Petit indicateur de niveau à diodes, sous la charnière avant.
        for (i, bar) in bars.enumerated() {
            let lit = Int((CGFloat(level) * 7).rounded())
            let side = i < 7 ? i : i - 7
            let offset = CGFloat(side) * 7
            let x: CGFloat = i < 7 ? 204 - offset : 231 + offset
            bar.frame = scaled(CGRect(x: x, y: 132, width: 4, height: 4))
            bar.cornerRadius = 2 * k
            var color: CGColor = Materials.gray(0, 0.35)
            if side < lit {
                let top = side > 4
                let green: CGColor = state.finish == .satin ? s.ink : Materials.rgb(0.35, 0.95, 0.5)
                color = top ? Materials.rgb(1, 0.35, 0.2) : green
            }
            bar.backgroundColor = color
        }
        updateLCD()
        CATransaction.commit()
    }

    override func setRunning(_ running: Bool) {
        spin(discLayer, period: 1.8, running: running && !lidOpen && !stopped)
    }

    // MARK: Commandes

    func setLid(open: Bool, animated: Bool) {
        guard open != lidOpen else { return }
        lidOpen = open
        if !open && discFlipped { flipDisc(animated: false) }
        applyLid(animated: animated)
        lcdSignature = ""
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateLCD()
        CATransaction.commit()
        setRunning(state.playing)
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

    /// Retourne le disque (seulement couvercle levé).
    func flipDisc(animated: Bool) {
        discFlipped.toggle()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let c = Self.center, r = Self.discRadius
        discLayer.contents = image(of: DiscKit.circle(c, r)) { ctx in
            if discFlipped {
                DiscKit.dataFace(ctx, center: c, radius: r)
            } else {
                DiscKit.labelFace(ctx, center: c, radius: r, artwork: state.artwork, title: state.title, artist: state.artist)
            }
        }
        glint.isHidden = discFlipped || state.title.isEmpty
        discLayer.discFlip(animated: animated)
        CATransaction.commit()
    }

    private func sink(_ key: Key) {
        let l = keys[key.rawValue]
        let a = CAKeyframeAnimation(keyPath: "transform.translation.y")
        a.values = [0, -2.5 * k, -2.5 * k, 0]
        a.keyTimes = [0, 0.2, 0.7, 1]
        a.duration = 0.22
        l.add(a, forKey: "press")
        UISound.play(.click)
    }

    func pressStop() {
        sink(.stop)
        guard !state.title.isEmpty else { return }
        stopped = true
        if state.playing { onAction?(.playPause) }
        seek(0)
        refresh()
    }

    func pressOpen() {
        sink(.open)
        if !lidOpen && state.playing { onAction?(.playPause) }
        UISound.play(lidOpen ? .close : .open)
        setLid(open: !lidOpen, animated: true)
    }

    private func pressTransport(_ action: Action) {
        switch action {
        case .previous: sink(.previous); DiscTrackCounter.shared.pressedPrevious(now: CACurrentMediaTime())
        case .next: sink(.next); DiscTrackCounter.shared.pressedNext()
        default: sink(.playPause)
        }
        if lidOpen { setLid(open: false, animated: true) }
        onAction?(action)
    }

    override func mouseDown(with event: NSEvent) {
        let p = gridPoint(event)
        if let hit = buttons.first(where: { $0.1.contains(p) }) { pressTransport(hit.0) }
        else if Self.keyRect(.stop).contains(p) { pressStop() }
        else if Self.keyRect(.open).contains(p) { pressOpen() }
        else if lidOpen && p.y > Self.hingeY && abs(p.x - Self.center.x) < Self.lidRadius { pressOpen() }
        else if lidOpen && !state.title.isEmpty && hypot(p.x - Self.center.x, p.y - Self.center.y) <= Self.discRadius {
            flipDisc(animated: true)
        } else { super.mouseDown(with: event) }
    }

    override func beginDrag(at point: CGPoint) -> Bool {
        Self.seekBar.insetBy(dx: -4, dy: -3).contains(point) && state.duration > 0
    }

    override func endDrag(at point: CGPoint) {
        stopped = false
        seek(Double((point.x - Self.seekBar.minX) / Self.seekBar.width))
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        (super.accessibilityCustomActions() ?? []) + [
            NSAccessibilityCustomAction(name: String(localized: "Arrêt")) { [weak self] in self?.pressStop(); return true },
            NSAccessibilityCustomAction(name: String(localized: "Ouvrir ou fermer le couvercle")) { [weak self] in self?.pressOpen(); return true },
        ]
    }
}
