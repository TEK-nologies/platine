import AppKit
import SwiftUI

/// Finition du socle de la platine (et, pour le noyer et l'aluminium, des autres appareils).
enum DeviceFinish: String, CaseIterable, Identifiable, Sendable {
    case satin, walnut, aluminium, ivory
    var id: String { rawValue }
    var label: String {
        switch self {
        case .satin: return String(localized: "Noir satiné")
        case .walnut: return "Noyer"
        case .aluminium: return String(localized: "Aluminium brossé")
        case .ivory: return String(localized: "Ivoire laqué")
        }
    }
    /// Sur un fond clair, les inscriptions doivent être sombres.
    var isLight: Bool { self == .aluminium || self == .ivory }
}

/// Matières dessinées à la volée (aucune image livrée avec l'app) : bois, métal brossé, laque, grain.
/// Le tirage est déterministe : le veinage est le même d'un lancement à l'autre.
enum Materials {
    static func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: w, green: w, blue: w, alpha: a) }
    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// Image dessinée en points (origine en bas à gauche) à l'échelle demandée.
    static func image(_ size: CGSize, scale: CGFloat, draw: (CGContext) -> Void) -> CGImage? {
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        draw(ctx)
        return ctx.makeImage()
    }

    static func linear(_ ctx: CGContext, _ colors: [CGColor], _ stops: [CGFloat], from: CGPoint, to: CGPoint) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                                 locations: stops) else { return }
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func radial(_ ctx: CGContext, _ colors: [CGColor], _ stops: [CGFloat], center: CGPoint, radius: CGFloat) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                                 locations: stops) else { return }
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    static func roundedRect(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        let c = max(0, min(radius, r.width / 2, r.height / 2))
        return CGPath(roundedRect: r, cornerWidth: c, cornerHeight: c, transform: nil)
    }

    /// Remplit `rect` avec la matière (l'appelant a déjà découpé la forme s'il le faut).
    static func fill(_ ctx: CGContext, _ rect: CGRect, finish: DeviceFinish, seed: UInt64 = 7) {
        ctx.saveGState()
        ctx.clip(to: rect)
        var r = SeededRandom(seed: seed)
        let top = CGPoint(x: rect.midX, y: rect.maxY), bottom = CGPoint(x: rect.midX, y: rect.minY)
        switch finish {
        case .satin:
            linear(ctx, [gray(0.17), gray(0.085)], [0, 1], from: top, to: bottom)
            grain(ctx, rect, &r, count: Int(rect.width * rect.height / 9), alpha: 0.05)
        case .walnut:
            linear(ctx, [rgb(0.36, 0.22, 0.13), rgb(0.26, 0.15, 0.09)], [0, 1], from: top, to: bottom)
            woodGrain(ctx, rect, &r)
            grain(ctx, rect, &r, count: Int(rect.width * rect.height / 14), alpha: 0.07)
        case .aluminium:
            linear(ctx, [gray(0.80), gray(0.66), gray(0.74), gray(0.58)], [0, 0.45, 0.6, 1], from: top, to: bottom)
            brushed(ctx, rect, &r)
        case .ivory:
            linear(ctx, [rgb(0.95, 0.93, 0.87), rgb(0.84, 0.81, 0.73)], [0, 1], from: top, to: bottom)
            grain(ctx, rect, &r, count: Int(rect.width * rect.height / 20), alpha: 0.03)
        }
        // Lumière de la pièce : un halo doux venu d'en haut à gauche, ce qui donne le relief.
        radial(ctx, [gray(1, finish.isLight ? 0.22 : 0.09), gray(1, 0)], [0, 1],
               center: CGPoint(x: rect.minX + rect.width * 0.22, y: rect.maxY), radius: rect.width * 0.75)
        ctx.restoreGState()
    }

    private static func grain(_ ctx: CGContext, _ rect: CGRect, _ r: inout SeededRandom, count: Int, alpha: CGFloat) {
        for _ in 0..<count {
            let x = rect.minX + CGFloat(r.next()) * rect.width, y = rect.minY + CGFloat(r.next()) * rect.height
            ctx.setFillColor(gray(r.next() < 0.5 ? 0 : 1, alpha * CGFloat(r.next())))
            ctx.fill(CGRect(x: x, y: y, width: 0.8, height: 0.8))
        }
    }

    /// Veines horizontales ondulées, serrées ou larges, avec deux nœuds qui les font dévier.
    private static func woodGrain(_ ctx: CGContext, _ rect: CGRect, _ r: inout SeededRandom) {
        let knots = (0..<2).map { _ in
            CGPoint(x: rect.minX + rect.width * CGFloat(0.15 + 0.7 * r.next()), y: rect.minY + rect.height * CGFloat(r.next()))
        }
        // Larges bandes de ton, puis les veines fines par-dessus.
        var band = rect.minY
        while band < rect.maxY {
            let h = 6 + CGFloat(r.next()) * 26
            ctx.setFillColor(r.next() < 0.5 ? rgb(0.09, 0.04, 0.02, 0.16 * CGFloat(r.next()))
                                            : rgb(0.66, 0.42, 0.22, 0.12 * CGFloat(r.next())))
            ctx.fill(CGRect(x: rect.minX, y: band, width: rect.width, height: h))
            band += h
        }
        var y = rect.minY - 20
        while y < rect.maxY + 20 {
            let dark = r.next() < 0.7
            let phase = CGFloat(r.next()) * 6.28, amplitude = 0.4 + CGFloat(r.next()) * 1.6
            let period = rect.width / CGFloat(0.5 + r.next() * 1.1)
            let path = CGMutablePath()
            var x = rect.minX - 4
            var first = true
            while x <= rect.maxX + 4 {
                var py = y + amplitude * sin(x / period * 6.28 + phase) + 0.35 * sin(x / 31 + phase * 2)
                for k in knots {
                    let dx = (x - k.x) / (rect.width * 0.09), dy = py - k.y
                    py += (dy >= 0 ? 1 : -1) * 11 * exp(-dx * dx) * exp(-abs(dy) / 22)
                }
                if first { path.move(to: CGPoint(x: x, y: py)); first = false } else { path.addLine(to: CGPoint(x: x, y: py)) }
                x += 4
            }
            ctx.addPath(path)
            ctx.setStrokeColor(dark ? rgb(0.11, 0.05, 0.02, 0.12 + 0.3 * CGFloat(r.next()))
                                    : rgb(0.62, 0.40, 0.22, 0.08 + 0.14 * CGFloat(r.next())))
            ctx.setLineWidth(0.4 + CGFloat(r.next()) * (dark ? 2.2 : 3.5))
            ctx.strokePath()
            y += 1.2 + CGFloat(r.next()) * 4.5
        }
    }

    private static func brushed(_ ctx: CGContext, _ rect: CGRect, _ r: inout SeededRandom) {
        for _ in 0..<Int(rect.height * 9) {
            let y = rect.minY + CGFloat(r.next()) * rect.height
            let x = rect.minX + CGFloat(r.next()) * rect.width - rect.width * 0.25
            ctx.setFillColor(gray(r.next() < 0.5 ? 0.25 : 1, 0.04 + 0.09 * CGFloat(r.next())))
            ctx.fill(CGRect(x: x, y: y, width: rect.width * CGFloat(0.15 + 0.6 * r.next()), height: 0.5))
        }
    }

    /// Vis à tête fraisée.
    static func screw(_ ctx: CGContext, at c: CGPoint, radius: CGFloat, angle: CGFloat) {
        let box = CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -0.8), blur: 1.5, color: gray(0, 0.5))
        ctx.setFillColor(gray(0.55))
        ctx.fillEllipse(in: box)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addEllipse(in: box)
        ctx.clip()
        linear(ctx, [gray(0.85), gray(0.35)], [0, 1], from: CGPoint(x: c.x, y: box.maxY), to: CGPoint(x: c.x, y: box.minY))
        ctx.restoreGState()
        ctx.setStrokeColor(gray(0.15, 0.85))
        ctx.setLineWidth(max(0.8, radius * 0.28))
        ctx.move(to: CGPoint(x: c.x - cos(angle) * radius * 0.7, y: c.y - sin(angle) * radius * 0.7))
        ctx.addLine(to: CGPoint(x: c.x + cos(angle) * radius * 0.7, y: c.y + sin(angle) * radius * 0.7))
        ctx.strokePath()
    }

    /// Texte dessiné dans un contexte CoreGraphics, centré sur `center`.
    static func text(_ string: String, in ctx: CGContext, center: CGPoint, size: CGFloat, weight: NSFont.Weight = .semibold,
                     color: CGColor, font: String? = nil, kern: CGFloat = 0, maxWidth: CGFloat? = nil) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let f = font.flatMap { NSFont(name: $0, size: size) } ?? NSFont.systemFont(ofSize: size, weight: weight)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let s = NSAttributedString(string: string, attributes: [
            .font: f, .foregroundColor: NSColor(cgColor: color) ?? .white, .kern: kern, .paragraphStyle: style,
        ])
        let natural = s.size()
        let width = min(ceil(natural.width) + 2, maxWidth ?? .greatestFiniteMagnitude)
        s.draw(with: CGRect(x: center.x - width / 2, y: center.y - natural.height / 2, width: width, height: natural.height),
               options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        NSGraphicsContext.restoreGraphicsState()
    }
}
