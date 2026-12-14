import AppKit
import SwiftUI

/// Juke-box à dôme : arche de tubes lumineux à bulles, carrousel de disques derrière la vitre,
/// bras qui prend le disque joué, fiches des titres, touches de sélection et grille chromée.
final class JukeboxView: DeckView {
    override class var design: CGSize { CGSize(width: 340, height: 540) }

    // MARK: - Géométrie (coordonnées de la grille)

    enum Layout {
        static let center = CGPoint(x: 170, y: 356)     // centre du dôme
        static let cabinetRadius: CGFloat = 162
        static let tubeRadius: CGFloat = 140
        static let tubeBottom: CGFloat = 44
        static let tubeWidth: CGFloat = 19
        static let windowRadius: CGFloat = 120
        static let windowBottom: CGFloat = 262
        static let platter = CGPoint(x: 170, y: 340)    // centre du disque joué
        static let discRadius: CGFloat = 56
        static let rackRadius: CGFloat = 96
        static let armPivot = CGPoint(x: 72, y: 274)
        static let tonePivot = CGPoint(x: 268, y: 296)
        static let cards = CGRect(x: 50, y: 194, width: 240, height: 60)
        static let keys: [CGRect] = [CGRect(x: 50, y: 108, width: 74, height: 36),
                                     CGRect(x: 129, y: 108, width: 82, height: 36),
                                     CGRect(x: 216, y: 108, width: 74, height: 36)]
        static let grille = CGRect(x: 52, y: 34, width: 236, height: 62)
    }

    /// Code de la sélection (lettre A-H, chiffre 1-8), stable d'un lancement à l'autre.
    static func selection(for title: String) -> (letter: Int, number: Int) {
        var h: UInt64 = 1469598103934665603
        for b in title.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return (Int(h % 8), Int((h >> 8) % 8))
    }

    override var buttons: [(Action, CGRect)] {
        [(.previous, Layout.keys[0]), (.playPause, Layout.keys[1]), (.next, Layout.keys[2])]
    }

    // MARK: - Calques

    private let tubes = CALayer()
    private let glow = CAShapeLayer()
    private let colour = CAGradientLayer()
    private let colourMask = CAShapeLayer()
    private let bubbles = CALayer()
    private let tubeGlass = CALayer()
    private let carrier = CALayer()          // le disque et la pince qui le tient
    private let disc = CALayer()
    private let discLight = CALayer()
    private let armEdge = CAShapeLayer()
    private let arm = CAShapeLayer()
    private let armShine = CAShapeLayer()
    private let claw = CALayer()
    private let tone = CALayer()
    private let windowGlass = CALayer()
    private let playKey = CALayer()

    private var shownTitle: String?
    private var discKey = ""
    private var builtKey = ""
    private var keyKey = ""
    private var glowLevel: CGFloat = 0

    /// Instant de la dernière mise à jour du lecteur : entre deux, la position est estimée.
    private var stamp = Date()

    private var liveProgress: Double {
        guard state.duration > 0 else { return 0 }
        let elapsed = state.playing ? Date().timeIntervalSince(stamp) : 0
        return min(max(state.progress + elapsed / state.duration, 0), 1)
    }

    override func buildLayers() {
        colour.mask = colourMask
        [glow, colour, bubbles, tubeGlass].forEach { tubes.addSublayer($0) }
        carrier.addSublayer(disc)
        carrier.addSublayer(discLight)
        [tubes, carrier, armEdge, arm, armShine, claw, tone, windowGlass, playKey].forEach { body.addSublayer($0) }
    }

    // MARK: - Finitions

    /// Couleurs des tubes, de bas en haut.
    private var neon: [CGColor] {
        switch state.finish {
        case .walnut: return [Materials.rgb(0.85, 0.09, 0.06), Materials.rgb(1.0, 0.42, 0.03),
                              Materials.rgb(1.0, 0.78, 0.18), Materials.rgb(1.0, 0.42, 0.03)]
        case .satin: return [Materials.rgb(0.95, 0.06, 0.55), Materials.rgb(0.55, 0.18, 0.98),
                             Materials.rgb(0.05, 0.75, 0.98), Materials.rgb(0.55, 0.18, 0.98)]
        case .aluminium: return [Materials.rgb(0.08, 0.28, 0.95), Materials.rgb(0.02, 0.68, 0.85),
                                 Materials.rgb(0.22, 0.90, 0.55), Materials.rgb(0.02, 0.68, 0.85)]
        case .ivory: return [Materials.rgb(0.98, 0.36, 0.34), Materials.rgb(1.0, 0.68, 0.30),
                             Materials.rgb(0.36, 0.80, 0.68), Materials.rgb(1.0, 0.68, 0.30)]
        }
    }

    private var velvet: (CGColor, CGColor) {
        switch state.finish {
        case .walnut: return (Materials.rgb(0.45, 0.06, 0.07), Materials.rgb(0.10, 0.01, 0.02))
        case .satin: return (Materials.rgb(0.16, 0.10, 0.32), Materials.rgb(0.02, 0.01, 0.07))
        case .aluminium: return (Materials.rgb(0.07, 0.24, 0.36), Materials.rgb(0.01, 0.04, 0.09))
        case .ivory: return (Materials.rgb(0.20, 0.50, 0.46), Materials.rgb(0.04, 0.15, 0.15))
        }
    }

    private var chromeColors: [CGColor] {
        if state.finish == .walnut {        // laiton doré sur le noyer
            return [Materials.rgb(1.0, 0.93, 0.70), Materials.rgb(0.66, 0.48, 0.20),
                    Materials.rgb(0.95, 0.80, 0.48), Materials.rgb(0.40, 0.27, 0.10)]
        }
        return [Materials.gray(0.98), Materials.gray(0.52), Materials.gray(0.86), Materials.gray(0.30)]
    }

    // MARK: - Formes

    private func dome(_ radius: CGFloat, bottom: CGFloat) -> CGPath {
        let c = Layout.center
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x - radius, y: bottom))
        p.addLine(to: CGPoint(x: c.x - radius, y: c.y))
        p.addArc(center: c, radius: radius, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addLine(to: CGPoint(x: c.x + radius, y: bottom))
        p.closeSubpath()
        return p
    }

    /// Axe des tubes : montant gauche, arche, montant droit.
    private func tubeLine(scaledBy s: CGFloat, offset: CGFloat = 0) -> CGPath {
        let c = Layout.center, r = Layout.tubeRadius + offset
        let p = CGMutablePath()
        let t = CGAffineTransform(scaleX: s, y: s)
        p.move(to: CGPoint(x: c.x - r, y: Layout.tubeBottom), transform: t)
        p.addLine(to: CGPoint(x: c.x - r, y: c.y), transform: t)
        p.addArc(center: c, radius: r, startAngle: .pi, endAngle: 0, clockwise: true, transform: t)
        p.addLine(to: CGPoint(x: c.x + r, y: Layout.tubeBottom), transform: t)
        return p
    }

    private func circle(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }

    private func chrome(_ ctx: CGContext, _ path: CGPath, shadow: Bool = true) {
        let r = path.boundingBox
        if shadow {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 1, height: -2), blur: 4, color: Materials.gray(0, 0.5))
            ctx.addPath(path)
            ctx.setFillColor(chromeColors[1])
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        Materials.linear(ctx, chromeColors, [0, 0.45, 0.66, 1],
                         from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.minX + r.height * 0.35, y: r.minY))
        ctx.restoreGState()
    }

    // MARK: - Décor fixe

    override func drawBody(_ ctx: CGContext) {
        drawPlinth(ctx)
        drawCabinet(ctx)
        drawTubeBed(ctx)
        drawWindow(ctx)
        drawCards(ctx)
        drawSelector(ctx)
        drawGrille(ctx)
    }

    private func drawPlinth(_ ctx: CGContext) {
        for x: CGFloat in [20, 270] {
            let foot = Materials.roundedRect(CGRect(x: x, y: 8, width: 50, height: 16), 5)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 5, color: Materials.gray(0, 0.5))
            ctx.addPath(foot)
            ctx.setFillColor(Materials.gray(0.07))
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    private func drawCabinet(_ ctx: CGContext) {
        let shape = dome(Layout.cabinetRadius, bottom: 20)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 9, color: Materials.gray(0, 0.45))
        ctx.addPath(shape)
        ctx.setFillColor(Materials.gray(0.1))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        let rect = CGRect(x: 8, y: 20, width: 324, height: 498)
        Materials.fill(ctx, rect, finish: state.finish, seed: 53)
        // Flancs arrondis.
        Materials.linear(ctx, [Materials.gray(1, 0.14), Materials.gray(1, 0), Materials.gray(0, 0), Materials.gray(0, 0.45)],
                         [0, 0.12, 0.86, 1], from: CGPoint(x: rect.minX, y: 200), to: CGPoint(x: rect.maxX, y: 200))
        ctx.restoreGState()
        ctx.addPath(dome(Layout.cabinetRadius - 1, bottom: 21))
        ctx.setStrokeColor(Materials.gray(1, state.finish.isLight ? 0.7 : 0.25))
        ctx.setLineWidth(1.6)
        ctx.strokePath()
        // Socle chromé.
        chrome(ctx, Materials.roundedRect(CGRect(x: 6, y: 18, width: 328, height: 14), 4))
    }

    /// Gorge chromée qui reçoit les tubes.
    private func drawTubeBed(_ ctx: CGContext) {
        let line = tubeLine(scaledBy: 1)
        let outer = line.copy(strokingWithWidth: Layout.tubeWidth + 9, lineCap: .butt, lineJoin: .round, miterLimit: 4)
        chrome(ctx, outer)
        ctx.addPath(line)
        ctx.setStrokeColor(Materials.gray(0.07))
        ctx.setLineWidth(Layout.tubeWidth + 2)
        ctx.strokePath()
    }

    private func drawWindow(_ ctx: CGContext) {
        let c = Layout.center
        let shape = dome(Layout.windowRadius, bottom: Layout.windowBottom)
        chrome(ctx, dome(Layout.windowRadius + 6, bottom: Layout.windowBottom - 6))
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        ctx.setFillColor(velvet.1)
        ctx.fill(CGRect(origin: .zero, size: design))
        Materials.radial(ctx, [velvet.0, velvet.1], [0, 1], center: CGPoint(x: c.x - 18, y: c.y + 30), radius: 165)
        ctx.setFillColor(velvet.1)
        // Rayons du fond, comme un soleil levant.
        for i in 0..<18 {
            let a = CGFloat(i) * .pi / 9 + .pi / 30      // aucun rayon ne tombe à l'horizontale
            ctx.move(to: CGPoint(x: c.x, y: Layout.platter.y))
            ctx.addArc(center: CGPoint(x: c.x, y: Layout.platter.y), radius: 170, startAngle: a, endAngle: a + .pi / 22,
                       clockwise: false)
        }
        ctx.setAlpha(0.45)
        ctx.fillPath()
        ctx.setAlpha(1)
        drawCarousel(ctx)
        drawDeck(ctx)
        ctx.restoreGState()
    }

    /// Couleurs des pochettes rangées dans le carrousel.
    private func sleeveColor(_ i: Int) -> CGColor {
        let palette = [Materials.rgb(0.93, 0.78, 0.36), Materials.rgb(0.84, 0.25, 0.20), Materials.rgb(0.24, 0.55, 0.72),
                       Materials.rgb(0.92, 0.90, 0.82), Materials.rgb(0.35, 0.62, 0.40)]
        return palette[(i * 3 + i / 4) % palette.count]
    }

    /// Emplacement `i` du carrousel : angle (radians) sur l'arc.
    private func rackAngle(_ i: Int) -> CGFloat { (174 - CGFloat(i) * 8) * .pi / 180 }
    private let rackCount = 22
    private var emptySlot: Int? { state.title.isEmpty ? nil : slot(for: state.title) }
    private func slot(for title: String) -> Int {
        let s = Self.selection(for: title)
        return 2 + (s.letter * 8 + s.number) % (rackCount - 4)
    }

    private func rackPoint(_ i: Int) -> CGPoint {
        let a = rackAngle(i)
        return CGPoint(x: Layout.platter.x + cos(a) * Layout.rackRadius, y: Layout.platter.y + sin(a) * Layout.rackRadius)
    }

    private func drawCarousel(_ ctx: CGContext) {
        // Couronne porte-disques.
        ctx.setStrokeColor(chromeColors[1])
        ctx.setLineWidth(5)
        ctx.addArc(center: Layout.platter, radius: Layout.rackRadius - 17, startAngle: 0, endAngle: .pi, clockwise: false)
        ctx.strokePath()
        ctx.setStrokeColor(chromeColors[0])
        ctx.setLineWidth(1.2)
        ctx.addArc(center: Layout.platter, radius: Layout.rackRadius - 16, startAngle: 0, endAngle: .pi, clockwise: false)
        ctx.strokePath()
        for i in 0..<rackCount where i != emptySlot {
            let p = rackPoint(i)
            ctx.saveGState()
            ctx.translateBy(x: p.x, y: p.y)
            ctx.rotate(by: rackAngle(i))
            // Disque vu par la tranche, avec sa bague de couleur.
            let edge = CGRect(x: -18, y: -3.2, width: 37, height: 6.4)
            ctx.setShadow(offset: CGSize(width: 1.5, height: -2), blur: 3, color: Materials.gray(0, 0.7))
            ctx.setFillColor(Materials.gray(0.05))
            ctx.addPath(Materials.roundedRect(edge, 3))
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setFillColor(sleeveColor(i))
            ctx.fill(CGRect(x: -6, y: -2.6, width: 12, height: 5.2))
            ctx.setFillColor(Materials.gray(1, 0.42))
            ctx.fill(CGRect(x: -16, y: 0.8, width: 32, height: 0.9))
            ctx.restoreGState()
        }
    }

    /// Mécanisme sous le disque : traverse, axe et pivots.
    private func drawDeck(_ ctx: CGContext) {
        chrome(ctx, Materials.roundedRect(CGRect(x: 44, y: Layout.windowBottom + 2, width: 252, height: 12), 3))
        let column = CGMutablePath()
        column.move(to: CGPoint(x: 152, y: 274))
        column.addLine(to: CGPoint(x: 188, y: 274))
        column.addLine(to: CGPoint(x: 178, y: 296))
        column.addLine(to: CGPoint(x: 162, y: 296))
        column.closeSubpath()
        chrome(ctx, column)
        for p in [Layout.armPivot, CGPoint(x: Layout.tonePivot.x, y: 278)] {
            chrome(ctx, CGPath(ellipseIn: circle(p, 11), transform: nil))
        }
        chrome(ctx, CGPath(rect: CGRect(x: Layout.tonePivot.x - 4, y: 278, width: 8, height: 18), transform: nil))
    }

    private func drawCards(_ ctx: CGContext) {
        let r = Layout.cards
        chrome(ctx, Materials.roundedRect(r.insetBy(dx: -6, dy: -5), 8))
        ctx.setFillColor(Materials.gray(0.08))
        ctx.fill(r)
        let code = Self.selection(for: state.title)
        let letters = "ABCDEFGH".map(String.init)
        let paper = Materials.rgb(0.93, 0.89, 0.77)
        let red = Materials.rgb(0.68, 0.10, 0.08)
        // Fiches latérales : les autres disques, réglure sans texte inventé.
        for side in 0..<2 {
            for row in 0..<4 {
                let card = CGRect(x: side == 0 ? r.minX + 2 : r.maxX - 36, y: r.minY + 2 + CGFloat(row) * 14.2,
                                  width: 34, height: 12.6)
                ctx.setFillColor(paper)
                ctx.fill(card)
                ctx.setFillColor(red)
                ctx.fill(CGRect(x: card.minX, y: card.minY, width: 3, height: card.height))
                Materials.text("\(letters[side * 4 + 3 - row])\(1 + (row * 3 + side * 5) % 8)", in: ctx,
                               center: CGPoint(x: card.minX + 10, y: card.midY), size: 6, color: red,
                               font: "AmericanTypewriter-Bold")
                ctx.setFillColor(Materials.gray(0.25, 0.55))
                ctx.fill(CGRect(x: card.minX + 17, y: card.midY + 1.2, width: CGFloat(14 - (row * 5 + side * 3) % 5), height: 1.2))
                ctx.fill(CGRect(x: card.minX + 17, y: card.midY - 2.8, width: CGFloat(9 + (row * 3 + side * 5) % 6), height: 1.2))
            }
        }
        let main = CGRect(x: r.minX + 39, y: r.minY + 2, width: r.width - 78, height: r.height - 4)
        ctx.saveGState()
        ctx.addRect(main)
        ctx.clip()
        Materials.linear(ctx, [Materials.rgb(1.0, 0.98, 0.90), paper], [0, 1],
                         from: CGPoint(x: main.midX, y: main.maxY), to: CGPoint(x: main.midX, y: main.minY))
        ctx.restoreGState()
        ctx.setStrokeColor(red)
        ctx.setLineWidth(1.6)
        ctx.stroke(main.insetBy(dx: 2.2, dy: 2.2))
        let ink = Materials.gray(0.09)
        let width = main.width - 14
        let title = state.title.isEmpty ? String(localized: "Choisissez un disque") : state.title
        ctx.setFillColor(red)
        ctx.fill(CGRect(x: main.midX - 20, y: main.maxY - 15, width: 40, height: 12.5))
        Materials.text(state.title.isEmpty ? "– –" : "\(letters[code.letter])–\(code.number + 1)", in: ctx,
                       center: CGPoint(x: main.midX, y: main.maxY - 8.8), size: 8.5, color: Materials.rgb(1, 0.96, 0.85),
                       font: "AmericanTypewriter-Bold", kern: 0.5)
        Materials.text(title, in: ctx, center: CGPoint(x: main.midX, y: main.midY - 3), size: 11.5, color: ink,
                       font: "AmericanTypewriter-Semibold", maxWidth: width)
        ctx.setFillColor(Materials.gray(0.2, 0.35))
        ctx.fill(CGRect(x: main.minX + 16, y: main.midY - 12, width: main.width - 32, height: 0.7))
        Materials.text(state.artist, in: ctx, center: CGPoint(x: main.midX, y: main.minY + 10.5), size: 9, color: ink,
                       font: "AmericanTypewriter", maxWidth: width)
    }

    /// Rangées de sélection : la lettre et le chiffre du disque joué restent enfoncés et allumés.
    private func drawSelector(_ ctx: CGContext) {
        let code = Self.selection(for: state.title)
        let rows: [(y: CGFloat, labels: [String], lit: Int)] = [
            (172, "ABCDEFGH".map(String.init), code.letter), (155, (1...8).map(String.init), code.number)]
        for row in rows {
            for (i, s) in row.labels.enumerated() {
                let lit = !state.title.isEmpty && i == row.lit
                let c = CGPoint(x: 72.5 + CGFloat(i) * 27.9, y: row.y + (lit ? 0 : 1))
                ctx.setFillColor(Materials.gray(0, 0.45))
                ctx.fillEllipse(in: circle(CGPoint(x: c.x, y: row.y), 8.2))
                chrome(ctx, CGPath(ellipseIn: circle(c, 7.4), transform: nil), shadow: !lit)
                ctx.setFillColor(lit ? Materials.rgb(1.0, 0.66, 0.16) : Materials.rgb(0.94, 0.91, 0.82))
                ctx.fillEllipse(in: circle(c, 5.6))
                Materials.text(s, in: ctx, center: c, size: 7.5, color: Materials.gray(0.1), font: "AmericanTypewriter-Bold")
            }
        }
        for (i, r) in Layout.keys.enumerated() {
            chrome(ctx, Materials.roundedRect(r.insetBy(dx: -1, dy: -1), 9))
            if i != 1 { drawKey(ctx, r, index: i, playing: false) }
        }
    }

    /// Grandes touches de commande (la forme de base `drawKey` de la caisse commune ne convient pas ici).
    private func drawKey(_ ctx: CGContext, _ r: CGRect, index: Int, playing: Bool) {
        let cap = r.insetBy(dx: 3, dy: 3)
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(cap, 6))
        ctx.clip()
        let red = index == 1
        Materials.linear(ctx, red ? [Materials.rgb(0.90, 0.24, 0.16), Materials.rgb(0.52, 0.05, 0.04)]
                                  : [Materials.rgb(0.99, 0.96, 0.87), Materials.rgb(0.79, 0.74, 0.61)], [0, 1],
                         from: CGPoint(x: cap.midX, y: cap.maxY), to: CGPoint(x: cap.midX, y: cap.minY))
        ctx.setFillColor(Materials.gray(1, 0.28))
        ctx.fill(CGRect(x: cap.minX, y: cap.maxY - 6, width: cap.width, height: 3))
        ctx.restoreGState()
        let ink = red ? Materials.rgb(1, 0.96, 0.86) : Materials.gray(0.12)
        let text = index == 0 ? String(localized: "PRÉCÉDENT") : index == 2 ? String(localized: "SUIVANT") : playing ? String(localized: "PAUSE") : String(localized: "LECTURE")
        let name = index == 0 ? "backward.end.fill" : index == 2 ? "forward.end.fill" : playing ? "pause.fill" : "play.fill"
        symbol(ctx, name, center: CGPoint(x: cap.midX, y: cap.midY + 5), height: 9, color: ink)
        Materials.text(text, in: ctx, center: CGPoint(x: cap.midX, y: cap.minY + 8), size: 7.5, color: ink,
                       font: "Futura-Bold", kern: 0.8)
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

    private func drawGrille(_ ctx: CGContext) {
        let r = Layout.grille
        chrome(ctx, Materials.roundedRect(r.insetBy(dx: -5, dy: -5), 16))
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(r, 12))
        ctx.clip()
        ctx.setFillColor(velvet.1)
        ctx.fill(r)
        // Toile derrière les barreaux.
        var y = r.minY
        while y < r.maxY {
            ctx.setFillColor(Materials.gray(1, 0.07))
            ctx.fill(CGRect(x: r.minX, y: y, width: r.width, height: 1))
            y += 3
        }
        ctx.restoreGState()
        // Barreaux chromés en éventail.
        ctx.saveGState()
        ctx.addPath(Materials.roundedRect(r, 12))
        ctx.clip()
        for i in -7...7 {
            let x = r.midX + CGFloat(i) * 15
            let bar = CGMutablePath()
            bar.move(to: CGPoint(x: x - 2.2, y: r.minY))
            bar.addLine(to: CGPoint(x: x + 2.2, y: r.minY))
            bar.addLine(to: CGPoint(x: x + CGFloat(i) * 2.4 + 3, y: r.maxY))
            bar.addLine(to: CGPoint(x: x + CGFloat(i) * 2.4 - 3, y: r.maxY))
            bar.closeSubpath()
            chrome(ctx, bar)
        }
        ctx.restoreGState()
        let badge = CGRect(x: r.midX - 50, y: r.midY - 12, width: 100, height: 24)
        chrome(ctx, Materials.roundedRect(badge, 12))
        ctx.setFillColor(velvet.0)
        ctx.addPath(Materials.roundedRect(badge.insetBy(dx: 3, dy: 3), 9))
        ctx.fillPath()
        Materials.text("PLATINE", in: ctx, center: CGPoint(x: badge.midX, y: badge.midY), size: 10.5,
                       color: Materials.rgb(1, 0.93, 0.76), font: "Futura-Bold", kern: 2.6)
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
        discKey = ""
        keyKey = ""
        let key = "\(state.finish.rawValue)-\(bounds.width)-\(scale)"
        guard key != builtKey else { return }
        builtKey = key
        layoutTubes()

        paint(tone, circle(Layout.tonePivot, 92)) { drawToneArm($0) }
        paint(claw, CGRect(x: 0, y: 0, width: 26, height: 26)) { drawClaw($0) }
        paint(windowGlass, dome(Layout.windowRadius, bottom: Layout.windowBottom).boundingBox) { drawWindowGlass($0) }
        armEdge.fillColor = nil
        armEdge.strokeColor = Materials.gray(0.03, 0.75)
        armEdge.lineWidth = 9.5 * k
        armEdge.lineCap = .round
        armEdge.lineJoin = .round
        arm.fillColor = nil
        arm.strokeColor = chromeColors[1]
        arm.lineWidth = 7 * k
        arm.lineCap = .round
        arm.lineJoin = .round
        arm.shadowOpacity = 0.6
        arm.shadowRadius = 3 * k
        arm.shadowOffset = CGSize(width: 2 * k, height: -3 * k)
        armShine.fillColor = nil
        armShine.strokeColor = chromeColors[0]
        armShine.lineWidth = 2 * k
        armShine.lineCap = .round
        armShine.lineJoin = .round
    }

    private func layoutTubes() {
        tubes.frame = bounds
        let line = tubeLine(scaledBy: k)
        let width = Layout.tubeWidth * k
        let stroked = line.copy(strokingWithWidth: width, lineCap: .butt, lineJoin: .round, miterLimit: 4)

        glow.frame = bounds
        glow.path = stroked
        glow.fillColor = neon[1].copy(alpha: 0.35)
        glow.shadowPath = stroked
        glow.shadowColor = neon[1]
        glow.shadowRadius = 9 * k
        glow.shadowOffset = .zero
        glow.shadowOpacity = 0.5

        colour.frame = bounds
        colour.startPoint = CGPoint(x: 0.5, y: 0)
        colour.endPoint = CGPoint(x: 0.5, y: 1)
        colour.colors = colourRing(0)
        colourMask.frame = bounds
        colourMask.path = line
        colourMask.fillColor = nil
        colourMask.strokeColor = Materials.gray(0)
        colourMask.lineWidth = width
        colourMask.lineJoin = .round
        colour.removeAllAnimations()
        let cycle = CAKeyframeAnimation(keyPath: "colors")
        cycle.values = (0...neon.count).map { colourRing($0) }
        cycle.duration = 6
        cycle.repeatCount = .infinity
        cycle.isRemovedOnCompletion = false
        colour.add(cycle, forKey: "cycle")

        // Bulles qui montent dans chaque montant jusqu'au sommet de l'arche.
        bubbles.frame = bounds
        bubbles.sublayers?.forEach { $0.removeFromSuperlayer() }
        var rng = SeededRandom(seed: 19)
        let c = Layout.center
        for side in 0..<2 {
            let path = CGMutablePath()
            let t = CGAffineTransform(scaleX: k, y: k)
            let x = c.x + (side == 0 ? -1 : 1) * Layout.tubeRadius
            path.move(to: CGPoint(x: x, y: Layout.tubeBottom), transform: t)
            path.addLine(to: CGPoint(x: x, y: c.y), transform: t)
            path.addArc(center: c, radius: Layout.tubeRadius, startAngle: side == 0 ? .pi : 0, endAngle: .pi / 2,
                        clockwise: side == 0, transform: t)
            let count = 11
            for i in 0..<count {
                let r = CGFloat(1.6 + rng.next() * 2.6) * k
                let b = CALayer()
                b.bounds = CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r)
                b.cornerRadius = r
                b.borderWidth = 0.9 * k
                b.borderColor = Materials.gray(1, 0.85)
                b.backgroundColor = Materials.gray(1, 0.22)
                // Position de repos (à l'arrêt ou mouvement réduit) : réparties le long du montant.
                let fraction = (CGFloat(i) + CGFloat(rng.next()) * 0.6) / CGFloat(count)
                b.position = CGPoint(x: (x + CGFloat(rng.next() - 0.5) * 8) * k,
                                     y: (Layout.tubeBottom + fraction * (c.y - Layout.tubeBottom)) * k)
                if !Motion.reduced {
                    let a = CAKeyframeAnimation(keyPath: "position")
                    a.path = path
                    a.calculationMode = .paced
                    a.duration = 7 + rng.next() * 3
                    a.timeOffset = Double(fraction) * a.duration
                    a.repeatCount = .infinity
                    a.isRemovedOnCompletion = false
                    b.add(a, forKey: "rise")
                }
                bubbles.addSublayer(b)
            }
        }
        paint(tubeGlass, CGRect(origin: .zero, size: design)) { drawTubeGlass($0) }
        applyGlow(0)
    }

    private func colourRing(_ shift: Int) -> [CGColor] {
        (0..<7).map { neon[($0 + shift) % neon.count] }
    }

    private func drawTubeGlass(_ ctx: CGContext) {
        ctx.setLineCap(.butt)
        ctx.setLineJoin(.round)
        // Verre : bords sombres, reflet clair côté lumière.
        for (offset, color, width) in [(Layout.tubeWidth / 2 - 1.2, Materials.gray(0, 0.35), CGFloat(2.4)),
                                       (-Layout.tubeWidth / 2 + 1.2, Materials.gray(0, 0.35), 2.4),
                                       (4.2, Materials.gray(1, 0.60), 2.6), (-4.6, Materials.gray(1, 0.18), 1.2)] {
            ctx.addPath(tubeLine(scaledBy: 1, offset: offset))
            ctx.setStrokeColor(color)
            ctx.setLineWidth(width)
            ctx.strokePath()
        }
        // Colliers chromés.
        let c = Layout.center
        for x in [c.x - Layout.tubeRadius, c.x + Layout.tubeRadius] {
            for y: CGFloat in [Layout.tubeBottom + 2, 178, c.y] {
                chrome(ctx, Materials.roundedRect(CGRect(x: x - 15, y: y - 6, width: 30, height: 12), 4))
            }
        }
        chrome(ctx, Materials.roundedRect(CGRect(x: c.x - 9, y: c.y + Layout.tubeRadius - 15, width: 18, height: 30), 6))
    }

    private func drawClaw(_ ctx: CGContext) {
        // Mâchoire en C, ouverte vers le haut à droite (vers le centre du disque).
        let c = CGPoint(x: 13, y: 13)
        for (color, width) in [(chromeColors[3], CGFloat(7)), (chromeColors[2], 4.5), (chromeColors[0], 1.4)] {
            ctx.setStrokeColor(color)
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.addArc(center: c, radius: 8, startAngle: .pi * 0.55, endAngle: .pi * 1.95, clockwise: false)
            ctx.strokePath()
        }
    }

    private func drawDisc(_ ctx: CGContext, radius R: CGFloat) {
        let c = CGPoint(x: R + 1, y: R + 1)
        ctx.setFillColor(Materials.gray(0.045))
        ctx.fillEllipse(in: circle(c, R))
        var r = R - 2.5
        var i = 0
        while r > R * 0.46 {
            ctx.setStrokeColor(Materials.gray(i % 5 == 0 ? 0.38 : 0.19, 0.8))
            ctx.setLineWidth(0.5)
            ctx.strokeEllipse(in: circle(c, r))
            r -= 1.6
            i += 1
        }
        ctx.setStrokeColor(Materials.gray(0.5))
        ctx.setLineWidth(0.8)
        ctx.strokeEllipse(in: circle(c, R - 0.6))
        let label = circle(c, R * 0.43)
        ctx.saveGState()
        ctx.addEllipse(in: label)
        ctx.clip()
        var box = label
        if let art = state.artwork?.cgImage(forProposedRect: &box, context: nil, hints: nil) {
            ctx.draw(art, in: label)
        } else {
            ctx.setFillColor(neon[0])
            ctx.fill(label)
            ctx.setStrokeColor(Materials.rgb(1, 0.93, 0.75))
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: label.insetBy(dx: 3, dy: 3))
            Materials.text("PLATINE", in: ctx, center: CGPoint(x: c.x, y: c.y + R * 0.22), size: 6,
                           color: Materials.rgb(1, 0.93, 0.75), font: "Futura-Bold", kern: 1)
        }
        ctx.restoreGState()
        // Grand trou central du 45 tours et son adaptateur.
        ctx.setFillColor(chromeColors[2])
        ctx.fillEllipse(in: circle(c, 6.5))
        ctx.setFillColor(Materials.gray(0.1))
        ctx.fillEllipse(in: circle(c, 2))
    }

    private func drawDiscLight(_ ctx: CGContext, radius R: CGFloat) {
        let c = CGPoint(x: R + 1, y: R + 1)
        // Reflets en sablier, fixes pendant que le disque tourne.
        for start: CGFloat in [.pi * 0.60, .pi * 1.60] {
            for spread: CGFloat in [0.24, 0.14, 0.06] {
                ctx.setFillColor(Materials.gray(1, 0.055))
                ctx.move(to: c)
                ctx.addArc(center: c, radius: R - 2, startAngle: start + .pi * 0.1 - spread, endAngle: start + .pi * 0.1 + spread,
                           clockwise: false)
                ctx.fillPath()
            }
        }
    }

    private func drawToneArm(_ ctx: CGContext) {
        let p = Layout.tonePivot
        // Dessiné en position de lecture : la pointe touche le bord droit du disque.
        let tip = CGPoint(x: p.x - 49, y: p.y + 61)       // 78 de long : début du sillon
        ctx.setShadow(offset: CGSize(width: 2, height: -3), blur: 3, color: Materials.gray(0, 0.6))
        ctx.setLineCap(.round)
        ctx.setStrokeColor(chromeColors[1])
        ctx.setLineWidth(4.5)
        ctx.move(to: p)
        ctx.addQuadCurve(to: tip, control: CGPoint(x: p.x - 4, y: p.y + 46))
        ctx.strokePath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(chromeColors[0])
        ctx.setLineWidth(1.3)
        ctx.move(to: p)
        ctx.addQuadCurve(to: tip, control: CGPoint(x: p.x - 4, y: p.y + 46))
        ctx.strokePath()
        ctx.saveGState()
        ctx.translateBy(x: tip.x, y: tip.y)
        ctx.rotate(by: 1.0)
        ctx.setFillColor(Materials.gray(0.12))
        ctx.addPath(Materials.roundedRect(CGRect(x: -6, y: -7, width: 11, height: 15), 3))
        ctx.fillPath()
        ctx.setFillColor(neon[2])
        ctx.fill(CGRect(x: -4, y: -5, width: 7, height: 2.5))
        ctx.restoreGState()
        chrome(ctx, CGPath(ellipseIn: circle(p, 8), transform: nil))
        ctx.setFillColor(Materials.gray(0.15))
        ctx.fillEllipse(in: circle(p, 3))
    }

    private func drawWindowGlass(_ ctx: CGContext) {
        let shape = dome(Layout.windowRadius, bottom: Layout.windowBottom)
        let r = shape.boundingBox
        ctx.addPath(shape)
        ctx.clip()
        Materials.linear(ctx, [Materials.gray(1, 0), Materials.gray(1, 0.14), Materials.gray(1, 0.05), Materials.gray(1, 0)],
                         [0.20, 0.21, 0.36, 0.37], from: CGPoint(x: r.minX, y: r.maxY), to: CGPoint(x: r.maxX, y: r.minY + 60))
        ctx.addPath(dome(Layout.windowRadius - 1, bottom: Layout.windowBottom - 20))
        ctx.setStrokeColor(Materials.gray(0, 0.5))
        ctx.setLineWidth(5)
        ctx.strokePath()
        ctx.addPath(dome(Layout.windowRadius - 6, bottom: Layout.windowBottom - 20))
        ctx.setStrokeColor(Materials.gray(1, 0.16))
        ctx.setLineWidth(1.4)
        ctx.strokePath()
    }

    // MARK: - État

    override func refresh() {
        guard k > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let key = "\(state.title)|\(state.finish.rawValue)|\(bounds.width)|\(state.artwork.map { ObjectIdentifier($0).hashValue } ?? 0)"
        if key != discKey {
            discKey = key
            let R = Layout.discRadius
            let size = CGSize(width: (2 * R + 2) * k, height: (2 * R + 2) * k)
            for (layer, draw) in [(disc, drawDisc), (discLight, drawDiscLight)] {
                layer.bounds = CGRect(origin: .zero, size: size)
                layer.position = .zero
                layer.contentsScale = scale
                layer.contents = Materials.image(size, scale: scale) { ctx in
                    ctx.scaleBy(x: k, y: k)
                    draw(ctx, R)
                }
            }
            carrier.bounds = .zero
            carrier.shadowOpacity = 0.65
            carrier.shadowRadius = 7 * k
            carrier.shadowOffset = CGSize(width: 3 * k, height: -5 * k)
        }
        stamp = Date()
        updateMechanism()
        updatePlayKey()
    }

    private func updatePlayKey() {
        let r = Layout.keys[1]
        let key = "\(state.finish.rawValue)-\(state.playing)-\(bounds.width)"
        guard key != keyKey else { return }
        keyKey = key
        paint(playKey, r) { drawKey($0, r, index: 1, playing: state.playing) }
        if state.playing { playKey.position.y -= 2 * k }
    }

    /// Pince en bas à gauche du disque.
    private func gripPoint(discAt c: CGPoint, size: CGFloat) -> CGPoint {
        let d = Layout.discRadius * size * 0.72
        return CGPoint(x: c.x - d, y: c.y - d)
    }

    /// Bras coudé du pivot à la pince.
    private func armPath(to g: CGPoint) -> CGPath {
        let p = Layout.armPivot
        let path = CGMutablePath()
        let t = CGAffineTransform(scaleX: k, y: k)
        path.move(to: p, transform: t)
        path.addLine(to: CGPoint(x: (p.x + g.x) / 2 - 18, y: (p.y + g.y) / 2 + 6), transform: t)
        path.addLine(to: g, transform: t)
        return path
    }

    private func placeToneArm() {
        let playing = state.playing && !state.title.isEmpty
        tone.setAffineTransform(CGAffineTransform(rotationAngle: playing ? CGFloat(liveProgress) * 0.40 : -0.21))
    }

    /// Met le disque, la pince et le bras de lecture à leur place ; anime la prise d'un nouveau disque.
    private func updateMechanism() {
        let empty = state.title.isEmpty
        let home = Layout.platter
        let parked = CGPoint(x: Layout.armPivot.x + 30, y: Layout.armPivot.y + 36)
        carrier.isHidden = empty
        carrier.position = scaled(home)
        let grip = empty ? parked : gripPoint(discAt: home, size: 1)
        arm.path = armPath(to: grip)
        armShine.path = arm.path
        armEdge.path = arm.path
        claw.position = scaled(grip)
        arm.shadowColor = Materials.gray(0)

        // Bras de lecture : écarté à l’arrêt, posé sur le disque en lecture et avançant avec le morceau.
        placeToneArm()

        let changed = shownTitle != nil && shownTitle != state.title
        let previous = shownTitle ?? ""
        shownTitle = state.title
        guard changed, !empty, window != nil, !Motion.reduced else { return }

        // Ancien disque rangé à sa place, puis le nouveau sorti de la sienne.
        let from = previous.isEmpty ? nil : rackPoint(slot(for: previous))
        let to = rackPoint(slot(for: state.title))
        var centers: [CGPoint] = [], sizes: [CGFloat] = []
        if let from { centers += [home, from]; sizes += [1, 0.42] } else { centers += [home, home]; sizes += [0.42, 0.42] }
        centers += [to, home]
        sizes += [0.42, 1]
        let times: [NSNumber] = [0, 0.34, 0.6, 1]
        func animate(_ layer: CALayer, _ path: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.keyTimes = times
            a.duration = 1.8
            a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
            layer.add(a, forKey: "pick-\(path)")
        }
        let grips = zip(centers, sizes).map { gripPoint(discAt: $0, size: $1) }
        animate(carrier, "position", centers.map { NSValue(point: scaled($0)) })
        animate(carrier, "transform.scale", sizes.map { NSNumber(value: Double($0)) })
        animate(claw, "position", grips.map { NSValue(point: scaled($0)) })
        animate(arm, "path", grips.map { armPath(to: $0) })
        animate(armShine, "path", grips.map { armPath(to: $0) })
        animate(armEdge, "path", grips.map { armPath(to: $0) })
    }

    override func setRunning(_ running: Bool) {
        spin(disc, period: 2.2, running: running)
        hold(colour, running: running && !Motion.reduced)
        hold(bubbles, running: running && !Motion.reduced)
        if !running { applyGlow(0) }
    }

    /// Fige ou relance les animations d'un calque sans les faire sauter.
    private func hold(_ layer: CALayer, running: Bool) {
        if running, layer.speed == 0 {
            let paused = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !running, layer.speed != 0 {
            let now = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = now
        }
    }

    private func applyGlow(_ level: CGFloat) {
        let lit: CGFloat = state.playing ? 0.88 + 0.12 * level : 0.78
        colour.opacity = Float(lit)
        glow.shadowOpacity = state.playing ? Float(0.35 + 0.65 * level) : 0.15
        glow.shadowRadius = (6 + 10 * level) * k
    }

    override func tick() {
        let s = state.playing ? AudioLevelMonitor.shared.sample() : (level: Float(0), beat: Float(0))
        let target = Motion.reduced ? 0.4 : min(1, CGFloat(s.level) * 0.5 + CGFloat(s.beat) * 0.7)
        glowLevel += (target - glowLevel) * (target > glowLevel ? 0.7 : 0.25)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyGlow(state.playing ? glowLevel : 0)
        if state.playing { placeToneArm() }
        CATransaction.commit()
    }
}
