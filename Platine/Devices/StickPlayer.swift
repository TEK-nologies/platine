import AppKit
import SwiftUI

// MARK: - Afficheur à points (clé MP3 et MiniDisc)

/// Police à points 5 × 7 et petite trame d'afficheur à cristaux liquides.
struct PocketDots: Equatable {
    let width: Int, height: Int
    private(set) var on: [Bool]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        on = Array(repeating: false, count: width * height)
    }

    /// (0, 0) en haut à gauche.
    mutating func set(_ x: Int, _ y: Int) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        on[y * width + x] = true
    }

    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        guard w > 0, h > 0 else { return }
        for j in y..<(y + h) { for i in x..<(x + w) { set(i, j) } }
    }

    /// Dessin donné ligne par ligne, « # » allumé.
    mutating func art(_ rows: [String], at x: Int, _ y: Int) {
        for (j, row) in rows.enumerated() {
            for (i, c) in row.enumerated() where c == "#" { set(x + i, y + j) }
        }
    }

    /// Écrit `string` à partir de `x`, sans sortir de l'intervalle `clip`.
    mutating func text(_ string: String, x: Int, y: Int, clip: Range<Int>? = nil, zoom: Int = 1) {
        let range = clip ?? 0..<width
        var cursor = x
        for column in Self.columns(string) {
            for dx in 0..<zoom {
                if range.contains(cursor + dx) {
                    for bit in 0..<7 where column & (1 << bit) != 0 { fill(cursor + dx, y + bit * zoom, 1, zoom) }
                }
            }
            cursor += zoom
        }
    }

    /// Décalage d'un texte défilant au pas `step` : 0 s'il tient, sinon une pause puis un point par pas, en boucle.
    static func scrollOffset(step: Int, textWidth: Int, viewWidth: Int, pause: Int = 30, gap: Int = 18) -> Int {
        guard textWidth > viewWidth else { return 0 }
        let cycle = pause + textWidth + gap
        return max(0, step % cycle - pause)
    }

    /// Texte défilant dans `clip` (centré s'il tient).
    mutating func marquee(_ string: String, y: Int, clip: Range<Int>, step: Int, centered: Bool = true) {
        let w = Self.width(string)
        if w <= clip.count {
            text(string, x: clip.lowerBound + (centered ? (clip.count - w) / 2 : 0), y: y, clip: clip)
            return
        }
        let offset = Self.scrollOffset(step: step, textWidth: w, viewWidth: clip.count)
        text(string, x: clip.lowerBound - offset, y: y, clip: clip)
        text(string, x: clip.lowerBound - offset + w + 18, y: y, clip: clip)
    }

    static func width(_ string: String) -> Int { max(0, columns(string).count - 1) }

    static func columns(_ string: String) -> [UInt8] {
        let plain = string.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "fr_FR"))
            .uppercased()
            .replacingOccurrences(of: "Œ", with: "OE")
            .replacingOccurrences(of: "Æ", with: "AE")
        var out: [UInt8] = []
        for c in plain {
            let ch: Character
            switch c {
            case "’", "‘", "`": ch = "'"
            case "—", "–": ch = "-"
            case "«", "»", "“", "”": ch = "\""
            case "[": ch = "("
            case "]": ch = ")"
            default: ch = c
            }
            if ch == " " { out += [0, 0, 0, 0] ; continue }
            out += glyphs[ch] ?? glyphs["?"]!
            out.append(0)
        }
        return out
    }

    /// Cinq colonnes par caractère, bit 0 en haut.
    private static let glyphs: [Character: [UInt8]] = [
        "!": [0x00, 0x00, 0x5F, 0x00, 0x00], "\"": [0x00, 0x07, 0x00, 0x07, 0x00], "#": [0x14, 0x7F, 0x14, 0x7F, 0x14],
        "'": [0x00, 0x05, 0x03, 0x00, 0x00], "(": [0x00, 0x1C, 0x22, 0x41, 0x00], ")": [0x00, 0x41, 0x22, 0x1C, 0x00],
        "*": [0x14, 0x08, 0x3E, 0x08, 0x14], "+": [0x08, 0x08, 0x3E, 0x08, 0x08], ",": [0x00, 0x50, 0x30, 0x00, 0x00],
        "-": [0x08, 0x08, 0x08, 0x08, 0x08], ".": [0x00, 0x60, 0x60, 0x00, 0x00], "/": [0x20, 0x10, 0x08, 0x04, 0x02],
        "0": [0x3E, 0x51, 0x49, 0x45, 0x3E], "1": [0x00, 0x42, 0x7F, 0x40, 0x00], "2": [0x42, 0x61, 0x51, 0x49, 0x46],
        "3": [0x21, 0x41, 0x45, 0x4B, 0x31], "4": [0x18, 0x14, 0x12, 0x7F, 0x10], "5": [0x27, 0x45, 0x45, 0x45, 0x39],
        "6": [0x3C, 0x4A, 0x49, 0x49, 0x30], "7": [0x01, 0x71, 0x09, 0x05, 0x03], "8": [0x36, 0x49, 0x49, 0x49, 0x36],
        "9": [0x06, 0x49, 0x49, 0x29, 0x1E], ":": [0x00, 0x36, 0x36, 0x00, 0x00], "?": [0x02, 0x01, 0x51, 0x09, 0x06],
        "&": [0x36, 0x49, 0x55, 0x22, 0x50], "$": [0x24, 0x2A, 0x7F, 0x2A, 0x12], "%": [0x23, 0x13, 0x08, 0x64, 0x62],
        "A": [0x7E, 0x11, 0x11, 0x11, 0x7E], "B": [0x7F, 0x49, 0x49, 0x49, 0x36], "C": [0x3E, 0x41, 0x41, 0x41, 0x22],
        "D": [0x7F, 0x41, 0x41, 0x22, 0x1C], "E": [0x7F, 0x49, 0x49, 0x49, 0x41], "F": [0x7F, 0x09, 0x09, 0x09, 0x01],
        "G": [0x3E, 0x41, 0x49, 0x49, 0x7A], "H": [0x7F, 0x08, 0x08, 0x08, 0x7F], "I": [0x00, 0x41, 0x7F, 0x41, 0x00],
        "J": [0x20, 0x40, 0x41, 0x3F, 0x01], "K": [0x7F, 0x08, 0x14, 0x22, 0x41], "L": [0x7F, 0x40, 0x40, 0x40, 0x40],
        "M": [0x7F, 0x02, 0x0C, 0x02, 0x7F], "N": [0x7F, 0x04, 0x08, 0x10, 0x7F], "O": [0x3E, 0x41, 0x41, 0x41, 0x3E],
        "P": [0x7F, 0x09, 0x09, 0x09, 0x06], "Q": [0x3E, 0x41, 0x51, 0x21, 0x5E], "R": [0x7F, 0x09, 0x19, 0x29, 0x46],
        "S": [0x46, 0x49, 0x49, 0x49, 0x31], "T": [0x01, 0x01, 0x7F, 0x01, 0x01], "U": [0x3F, 0x40, 0x40, 0x40, 0x3F],
        "V": [0x1F, 0x20, 0x40, 0x20, 0x1F], "W": [0x3F, 0x40, 0x38, 0x40, 0x3F], "X": [0x63, 0x14, 0x08, 0x14, 0x63],
        "Y": [0x07, 0x08, 0x70, 0x08, 0x07], "Z": [0x61, 0x51, 0x49, 0x45, 0x43],
    ]

    /// Trame éteinte : les points à peine visibles d'un vrai afficheur. `origin` = coin bas gauche.
    func drawGhost(_ ctx: CGContext, origin: CGPoint, pitch: CGFloat, color: CGColor) {
        ctx.setFillColor(color)
        for y in 0..<height {
            for x in 0..<width {
                ctx.fill(CGRect(x: origin.x + CGFloat(x) * pitch, y: origin.y + CGFloat(height - 1 - y) * pitch,
                                width: pitch * 0.86, height: pitch * 0.86))
            }
        }
    }

    func draw(_ ctx: CGContext, origin: CGPoint, pitch: CGFloat, color: CGColor) {
        ctx.setFillColor(color)
        // Un seul remplissage pour tous les points : bien moins coûteux qu'un appel par point.
        var dots: [CGRect] = []
        dots.reserveCapacity(width * height / 3)
        for y in 0..<height {
            for x in 0..<width where on[y * width + x] {
                dots.append(CGRect(x: origin.x + CGFloat(x) * pitch, y: origin.y + CGFloat(height - 1 - y) * pitch,
                                   width: pitch * 0.88, height: pitch * 0.88))
            }
        }
        ctx.fill(dots)
    }
}

// MARK: - Clé MP3

/// Clé MP3 : corps fin, capuchon USB amovible, afficheur à points et pavé rond à cinq touches.
final class StickPlayerView: DeckView {
    override class var design: CGSize { CGSize(width: 500, height: 200) }

    enum Page: Int, CaseIterable { case track, spectrum, time }
    enum Key: Equatable { case view, restart, previous, next, centre, cap }

    private static let face = CGRect(x: 90, y: 46, width: 386, height: 122)
    private static let window = CGRect(x: 108, y: 58, width: 232, height: 98)
    private static let columns = 96, rows = 40
    private static let pitch: CGFloat = 2.2
    private static var dotsOrigin: CGPoint {
        CGPoint(x: window.midX - CGFloat(columns) * pitch / 2, y: window.midY - CGFloat(rows) * pitch / 2)
    }
    static let padCentre = CGPoint(x: 410, y: 107)
    static let padRadius: CGFloat = 48, centreRadius: CGFloat = 19
    private static let capRect = CGRect(x: 14, y: 33, width: 80, height: 137)

    private(set) var page: Page = .track
    private(set) var capOff = false
    private var clock = PocketClock()
    private let dotsLayer = CALayer()
    private let glass = CALayer()
    private let cap = CALayer()
    private let press = CAShapeLayer()
    private var lastDots: PocketDots?
    private var step = 0
    private var battery = 1.0
    private var levels = [CGFloat](repeating: 0, count: 16)
    private var pending: Double?
    private var send: DispatchWorkItem?

    override var buttons: [(Action, CGRect)] {
        let c = Self.padCentre, r = Self.centreRadius
        return [(.previous, CGRect(x: c.x - 46, y: c.y - 14, width: 25, height: 28)),
                (.playPause, CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                (.next, CGRect(x: c.x + 21, y: c.y - 14, width: 25, height: 28))]
    }

    private struct Skin {
        let body: (PocketKit.RGB, PocketKit.RGB)
        let cap: (PocketKit.RGB, PocketKit.RGB)
        let metal: (PocketKit.RGB, PocketKit.RGB)
        let lcd: (PocketKit.RGB, PocketKit.RGB)
        let dots: PocketKit.RGB
        let ghost: CGFloat
        let glow: Bool
        let key: (PocketKit.RGB, PocketKit.RGB)
        let ink: PocketKit.RGB
    }

    private var skin: Skin {
        switch state.finish {
        case .satin:   // noir satiné, afficheur électroluminescent bleu
            return Skin(body: ((0.19, 0.20, 0.22), (0.05, 0.053, 0.062)), cap: ((0.16, 0.17, 0.19), (0.04, 0.042, 0.05)),
                        metal: ((0.86, 0.88, 0.91), (0.34, 0.36, 0.40)), lcd: ((0.015, 0.03, 0.055), (0.0, 0.008, 0.02)),
                        dots: (0.55, 0.83, 1.0), ghost: 0.055, glow: true,
                        key: ((0.14, 0.15, 0.17), (0.07, 0.075, 0.085)), ink: (0.80, 0.82, 0.86))
        case .walnut:   // bois et laiton, afficheur ambre
            return Skin(body: ((0.42, 0.26, 0.15), (0.20, 0.11, 0.06)), cap: ((0.93, 0.77, 0.47), (0.46, 0.31, 0.13)),
                        metal: ((0.95, 0.80, 0.50), (0.44, 0.30, 0.12)), lcd: ((0.10, 0.052, 0.012), (0.045, 0.022, 0.005)),
                        dots: (1.0, 0.70, 0.22), ghost: 0.06, glow: true,
                        key: ((0.90, 0.74, 0.45), (0.62, 0.45, 0.21)), ink: (0.24, 0.14, 0.05))
        case .aluminium:   // alu brossé, cristaux liquides gris-vert
            return Skin(body: ((0.83, 0.84, 0.86), (0.57, 0.59, 0.62)), cap: ((0.34, 0.36, 0.39), (0.13, 0.14, 0.16)),
                        metal: ((0.97, 0.98, 0.99), (0.48, 0.50, 0.54)), lcd: ((0.69, 0.76, 0.62), (0.56, 0.64, 0.50)),
                        dots: (0.07, 0.12, 0.07), ghost: 0.075, glow: false,
                        key: ((0.90, 0.91, 0.93), (0.64, 0.66, 0.69)), ink: (0.14, 0.15, 0.17))
        case .ivory:   // laque ivoire, capuchon corail, rétroéclairage orange
            return Skin(body: ((0.97, 0.95, 0.89), (0.80, 0.76, 0.66)), cap: ((0.95, 0.38, 0.22), (0.66, 0.16, 0.07)),
                        metal: ((0.99, 0.99, 0.98), (0.56, 0.54, 0.50)), lcd: ((1.0, 0.64, 0.26), (0.90, 0.46, 0.12)),
                        dots: (0.20, 0.07, 0.02), ghost: 0.075, glow: false,
                        key: ((0.96, 0.37, 0.21), (0.76, 0.21, 0.10)), ink: (1.0, 0.96, 0.91))
        }
    }

    override func buildLayers() {
        layer?.addSublayer(dotsLayer)
        layer?.addSublayer(glass)
        layer?.addSublayer(press)
        layer?.addSublayer(cap)
    }

    private static var bodyPath: CGPath {
        let r = face, p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX, y: r.minY + 8))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX + 8, y: r.maxY), radius: 8)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: 56)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: 56)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.minY + 8), radius: 8)
        p.closeSubpath()
        return p
    }

    override func drawBody(_ ctx: CGContext) {
        let s = skin, light = state.finish.isLight
        let body = Self.bodyPath

        // Connecteur USB (caché sous le capuchon).
        let usb = CGRect(x: 44, y: 76, width: 50, height: 62)
        PocketKit.solid(ctx, Materials.roundedRect(usb, 3), Materials.gray(0.6), shadow: (CGSize(width: 1, height: -5), 8, 0.45))
        PocketKit.fill(ctx, Materials.roundedRect(usb, 3), [Materials.gray(0.93), Materials.gray(0.62), Materials.gray(0.80),
                       Materials.gray(0.46)], [0, 0.4, 0.62, 1], from: CGPoint(x: usb.midX, y: usb.maxY),
                       to: CGPoint(x: usb.midX, y: usb.minY))
        for y in [usb.minY + 12, usb.maxY - 24] {
            let hole = CGRect(x: usb.minX + 11, y: y, width: 12, height: 12)
            PocketKit.solid(ctx, CGPath(rect: hole, transform: nil), Materials.gray(0.12))
            PocketKit.solid(ctx, CGPath(rect: CGRect(x: hole.minX, y: hole.minY, width: 12, height: 3), transform: nil),
                            Materials.gray(0.55))
        }
        PocketKit.stroke(ctx, Materials.roundedRect(usb.insetBy(dx: 0.5, dy: 0.5), 2.5), Materials.gray(0.3), 0.8)

        // Anneau pour la dragonne.
        let eye = CGMutablePath()
        eye.addPath(Materials.roundedRect(CGRect(x: 462, y: 83, width: 32, height: 46), 12))
        eye.addPath(Materials.roundedRect(CGRect(x: 476, y: 92, width: 10, height: 28), 5))
        ctx.saveGState()
        ctx.addPath(eye)
        ctx.clip(using: .evenOdd)
        Materials.linear(ctx, [PocketKit.color(s.metal.0), PocketKit.color(s.metal.1), PocketKit.color(s.metal.0),
                               PocketKit.color(s.metal.1)], [0, 0.45, 0.65, 1],
                         from: CGPoint(x: 462, y: 132), to: CGPoint(x: 494, y: 80))
        ctx.restoreGState()

        // Tranche (épaisseur).
        var back = CGAffineTransform(translationX: 0, y: -11)
        PocketKit.solid(ctx, body.copy(using: &back)!, PocketKit.color(s.body.1, 1),
                        shadow: (CGSize(width: 2, height: -6), 12, 0.55))
        for i in stride(from: 10, through: 1, by: -1) {
            var move = CGAffineTransform(translationX: 0, y: -CGFloat(i))
            let t = CGFloat(i) / 10
            let dim = 0.75 - 0.4 * t
            PocketKit.solid(ctx, body.copy(using: &move)!, Materials.rgb(s.body.1.0 * (dim + 0.35), s.body.1.1 * (dim + 0.35),
                                                                        s.body.1.2 * (dim + 0.35)))
        }
        // Jonc métallique au milieu de la tranche.
        var mid = CGAffineTransform(translationX: 0, y: -5)
        ctx.saveGState()
        ctx.addPath(body)
        ctx.addRect(CGRect(origin: .zero, size: Self.design))
        ctx.clip(using: .evenOdd)
        PocketKit.stroke(ctx, body.copy(using: &mid)!, PocketKit.color(s.metal.0, 0.75), 1.6)
        ctx.restoreGState()

        // Face.
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        let r = Self.face
        switch state.finish {
        case .walnut:
            Materials.fill(ctx, r, finish: .walnut, seed: 44)
            ctx.setFillColor(Materials.rgb(0.72, 0.30, 0.08, 0.14))   // vernis chaud
            ctx.fill(r)
        case .aluminium: Materials.fill(ctx, r, finish: .aluminium, seed: 19)
        case .satin, .ivory:
            Materials.linear(ctx, [PocketKit.color(s.body.0), PocketKit.color(s.body.1)], [0, 1],
                             from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
        }
        // Galbe : un reflet long près de l'arête haute, l'ombre en bas.
        Materials.linear(ctx, [Materials.gray(0, 0), Materials.gray(1, light ? 0.6 : 0.2), Materials.gray(1, 0),
                               Materials.gray(0, 0), Materials.gray(0, 0.28)], [0, 0.07, 0.18, 0.72, 1],
                         from: CGPoint(x: r.midX, y: r.maxY), to: CGPoint(x: r.midX, y: r.minY))
        ctx.restoreGState()
        PocketKit.bevel(ctx, body, width: 3.5, light: light ? 0.9 : (state.finish == .walnut ? 0.24 : 0.4), dark: light ? 0.25 : 0.5)
        PocketKit.stroke(ctx, body, Materials.gray(0, 0.4), 0.8)

        // Hublot de l'afficheur.
        let w = Self.window
        let frame = Materials.roundedRect(w, 14)
        PocketKit.solid(ctx, Materials.roundedRect(w.insetBy(dx: -2.5, dy: -2.5), 16), PocketKit.color(s.metal.1))
        PocketKit.fill(ctx, frame, [Materials.gray(0.09), Materials.gray(0.02)], [0, 1],
                       from: CGPoint(x: w.minX, y: w.maxY), to: CGPoint(x: w.maxX, y: w.minY))
        let area = CGRect(origin: Self.dotsOrigin, size: CGSize(width: CGFloat(Self.columns) * Self.pitch,
                                                               height: CGFloat(Self.rows) * Self.pitch)).insetBy(dx: -5, dy: -3)
        let lcd = Materials.roundedRect(area, 4)
        PocketKit.fill(ctx, lcd, [PocketKit.color(s.lcd.0), PocketKit.color(s.lcd.1)], [0, 1],
                       from: CGPoint(x: area.minX, y: area.maxY), to: CGPoint(x: area.maxX, y: area.minY))
        PocketDots(width: Self.columns, height: Self.rows)
            .drawGhost(ctx, origin: Self.dotsOrigin, pitch: Self.pitch, color: PocketKit.color(s.dots, s.ghost))
        PocketKit.stroke(ctx, lcd, Materials.gray(0, 0.5), 1)

        // Marque, à la verticale entre l'écran et le pavé.
        ctx.saveGState()
        ctx.translateBy(x: 351, y: 107)
        ctx.rotate(by: .pi / 2)
        PocketKit.engraved("PLATINE", in: ctx, CGRect(x: -45, y: -6, width: 90, height: 12),
                           font: PocketKit.font("Futura-Medium", 9),
                           ink: state.finish == .walnut ? PocketKit.color((0.94, 0.80, 0.52))
                                : (light ? Materials.gray(0.22) : Materials.gray(0.72)),
                           lip: Materials.gray(light ? 1 : 0, 0.6), kern: 3)
        ctx.restoreGState()

        drawPad(ctx, s)
    }

    private func drawPad(_ ctx: CGContext, _ s: Skin) {
        let c = Self.padCentre, R = Self.padRadius
        let well = CGPath(ellipseIn: PocketKit.ellipse(c, R + 4), transform: nil)
        PocketKit.fill(ctx, well, [Materials.gray(0, 0.55), Materials.gray(0, 0.15), Materials.gray(1, state.finish.isLight ? 0.6 : 0.18)], [0, 0.55, 1],
                       from: CGPoint(x: c.x - 34, y: c.y + 38), to: CGPoint(x: c.x + 34, y: c.y - 38))
        // Couronne métallique puis disque à quatre appuis.
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, R + 1), transform: nil), PocketKit.color(s.metal.1),
                        shadow: (CGSize(width: 1, height: -2.5), 4, 0.5))
        PocketKit.fill(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, R + 0.5), transform: nil),
                       [PocketKit.color(s.metal.0), PocketKit.color(s.metal.1), PocketKit.color(s.metal.0),
                        PocketKit.color(s.metal.1)], [0, 0.4, 0.68, 1],
                       from: CGPoint(x: c.x - 30, y: c.y + 40), to: CGPoint(x: c.x + 30, y: c.y - 40))
        let disc = CGPath(ellipseIn: PocketKit.ellipse(c, R - 3), transform: nil)
        PocketKit.fill(ctx, disc, [PocketKit.color(s.key.0), PocketKit.color(s.key.1)], [0, 1],
                       from: CGPoint(x: c.x - 24, y: c.y + 40), to: CGPoint(x: c.x + 24, y: c.y - 40))
        PocketKit.bevel(ctx, disc, width: 2, light: 0.55, dark: 0.45)

        let ink = PocketKit.color(s.ink)
        PocketKit.solid(ctx, PocketKit.icon(.previous, center: CGPoint(x: c.x - 32, y: c.y), size: 9), ink)
        PocketKit.solid(ctx, PocketKit.icon(.next, center: CGPoint(x: c.x + 32, y: c.y), size: 9), ink)
        PocketKit.text(String(localized: "VUE"), in: ctx, CGRect(x: c.x - 20, y: c.y + 25, width: 40, height: 12),
                       font: PocketKit.font("DINAlternate-Bold", 9), color: ink, align: .center, kern: 1)
        // Retour au début : flèche en boucle.
        let loop = CGPoint(x: c.x, y: c.y - 31)
        let arc = CGMutablePath()
        arc.addArc(center: loop, radius: 4.6, startAngle: .pi * 0.75, endAngle: .pi * 0.25, clockwise: false)
        PocketKit.stroke(ctx, arc, ink, 1.6)
        let tip = CGMutablePath()
        tip.move(to: CGPoint(x: loop.x - 6.4, y: loop.y + 6.2))
        tip.addLine(to: CGPoint(x: loop.x - 0.6, y: loop.y + 3.6))
        tip.addLine(to: CGPoint(x: loop.x - 5.6, y: loop.y + 0.2))
        tip.closeSubpath()
        PocketKit.solid(ctx, tip, ink)

        // Bouton central, bombé.
        let button = CGPath(ellipseIn: PocketKit.ellipse(c, Self.centreRadius), transform: nil)
        PocketKit.solid(ctx, CGPath(ellipseIn: PocketKit.ellipse(c, Self.centreRadius + 2), transform: nil), Materials.gray(0, 0.6))
        PocketKit.solid(ctx, button, PocketKit.color(s.metal.1), shadow: (CGSize(width: 1, height: -3), 4, 0.55))
        ctx.saveGState()
        ctx.addPath(button)
        ctx.clip()
        Materials.radial(ctx, [PocketKit.color(s.metal.0), PocketKit.color(s.metal.0), PocketKit.color(s.metal.1)],
                         [0, 0.3, 1], center: CGPoint(x: c.x - 6, y: c.y + 7), radius: Self.centreRadius * 1.6)
        ctx.restoreGState()
        PocketKit.bevel(ctx, button, width: 1.2, light: 0.7, dark: 0.35)
        PocketKit.solid(ctx, PocketKit.icon(.playPause, center: c, size: 11), Materials.gray(0.13, 0.9))
    }

    override func layoutParts() {
        lastDots = nil
        battery = PocketKit.batteryLevel() ?? 1
        let area = CGRect(origin: Self.dotsOrigin, size: CGSize(width: CGFloat(Self.columns) * Self.pitch,
                                                               height: CGFloat(Self.rows) * Self.pitch))
        dotsLayer.frame = scaled(area)
        let s = skin
        dotsLayer.shadowColor = PocketKit.color(s.dots)
        dotsLayer.shadowOpacity = s.glow ? 0.7 : 0.18
        dotsLayer.shadowRadius = (s.glow ? 2.5 : 0.6) * k
        dotsLayer.shadowOffset = s.glow ? .zero : CGSize(width: k, height: -k)

        let w = Self.window
        glass.frame = scaled(w)
        glass.contents = Materials.image(glass.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            let r = CGRect(origin: .zero, size: w.size)
            ctx.addPath(Materials.roundedRect(r, 14))
            ctx.clip()
            PocketKit.fill(ctx, CGPath(rect: CGRect(x: 0, y: r.height * 0.6, width: r.width, height: r.height * 0.4),
                                       transform: nil), [Materials.gray(1, 0.16), Materials.gray(1, 0.01)], [0, 1],
                           from: CGPoint(x: 0, y: r.height), to: CGPoint(x: 0, y: r.height * 0.6))
        }

        press.frame = bounds
        press.fillColor = Materials.gray(0, 0.25)
        press.path = nil

        let c = Self.capRect
        cap.bounds = CGRect(origin: .zero, size: scaled(c).size)
        cap.contents = Materials.image(cap.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            drawCap(ctx, s)
        }
        placeCap()
    }

    /// Capuchon : dessiné dans son propre repère (80 × 137), à la hauteur du corps.
    private func drawCap(_ ctx: CGContext, _ s: Skin) {
        let face = Materials.roundedRect(CGRect(x: 8, y: 13, width: 70, height: 122), 14)
        var back = CGAffineTransform(translationX: 0, y: -11)
        PocketKit.solid(ctx, face.copy(using: &back)!, PocketKit.color(s.cap.1), shadow: (CGSize(width: 2, height: -3), 6, 0.45))
        for i in stride(from: 10, through: 1, by: -1) {
            var move = CGAffineTransform(translationX: 0, y: -CGFloat(i))
            PocketKit.solid(ctx, face.copy(using: &move)!,
                            Materials.rgb(s.cap.1.0 * 0.75, s.cap.1.1 * 0.75, s.cap.1.2 * 0.75))
        }
        PocketKit.fill(ctx, face, [PocketKit.color(s.cap.0), PocketKit.color(s.cap.1)], [0, 1],
                       from: CGPoint(x: 20, y: 135), to: CGPoint(x: 50, y: 13))
        PocketKit.fill(ctx, face, [Materials.gray(0, 0), Materials.gray(1, 0.35), Materials.gray(1, 0), Materials.gray(0, 0),
                       Materials.gray(0, 0.25)], [0, 0.07, 0.18, 0.72, 1], from: CGPoint(x: 40, y: 135), to: CGPoint(x: 40, y: 13))
        PocketKit.bevel(ctx, face, width: 3, light: 0.6, dark: 0.4)
        // Stries pour les doigts.
        for x in stride(from: CGFloat(20), through: 44, by: 8) {
            PocketKit.solid(ctx, Materials.roundedRect(CGRect(x: x, y: 43, width: 3, height: 62), 1.5), Materials.gray(0, 0.38))
            PocketKit.solid(ctx, Materials.roundedRect(CGRect(x: x + 3, y: 42, width: 1.2, height: 62), 0.6), Materials.gray(1, 0.3))
        }
        PocketKit.stroke(ctx, face, Materials.gray(0, 0.4), 0.8)
    }

    private func placeCap() {
        let c = Self.capRect
        cap.position = scaled(CGPoint(x: c.midX - (capOff ? 34 : 0), y: c.midY))
        cap.opacity = capOff ? 0 : 1
    }

    // MARK: Affichage

    private func compose() -> PocketDots {
        var d = PocketDots(width: Self.columns, height: Self.rows)
        let live = pending ?? clock.now
        let known = state.duration > 0
        let p = known ? min(max(live / state.duration, 0), 1) : 0

        // Ligne d'état : lecture, temps, batterie.
        d.art(state.playing ? ["#....", "##...", "###..", "####.", "###..", "##...", "#...."]
                            : ["##.##", "##.##", "##.##", "##.##", "##.##", "##.##", "##.##"], at: 0, 0)
        let elapsed = known || live > 0 ? PocketKit.time(live) : "-:--"
        d.text(elapsed, x: 9, y: 0)
        if known {
            let total = PocketKit.time(state.duration)
            d.text(total, x: 79 - PocketDots.width(total), y: 0)
        }
        // Pile : la charge du Mac (pleine sur un Mac de bureau).
        d.art(["##########.", "#........#.", "#........###", "#........###", "#........#.", "##########."], at: 84, 0)
        d.fill(86, 2, max(1, Int((6 * battery).rounded())), 2)

        let title = state.title.isEmpty ? String(localized: "AUCUN MORCEAU") : state.title
        let motion = Motion.reduced ? 0 : step
        // La page du temps n'a pas de titre : les grands chiffres prennent la place.
        if page != .time { d.marquee(title, y: 10, clip: 0..<Self.columns, step: motion) }

        switch page {
        case .track:
            d.marquee(state.artist, y: 19, clip: 0..<Self.columns, step: motion)
            drawBars(&d, top: 28, height: 9)
        case .spectrum:
            drawBars(&d, top: 19, height: 18)
        case .time:
            d.text(elapsed, x: (Self.columns - PocketDots.width(elapsed) * 2) / 2, y: 12, zoom: 2)
            let rest = known ? "-" + PocketKit.time(state.duration - live) : String(localized: "DUREE INCONNUE")
            d.text(rest, x: (Self.columns - PocketDots.width(rest)) / 2, y: 28)
        }
        // Avancement, sur la dernière ligne.
        for x in stride(from: 0, to: Self.columns, by: 2) { d.set(x, 39) }
        if known { d.fill(0, 38, max(1, Int(Double(Self.columns) * p)), 2) }
        return d
    }

    private func drawBars(_ d: inout PocketDots, top: Int, height: Int) {
        for (i, level) in levels.enumerated() {
            let h = max(1, Int((level * CGFloat(height)).rounded()))
            d.fill(i * 6, top + height - 1, 5, 1)
            // Segments empilés, séparés d'un point.
            for j in 0..<h where j % 3 != 2 { d.fill(i * 6, top + height - 1 - j, 5, 1) }
        }
    }

    private func redraw() {
        let d = compose()
        guard d != lastDots, dotsLayer.bounds.width > 1 else { return }
        lastDots = d
        let s = skin
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dotsLayer.contents = Materials.image(dotsLayer.bounds.size, scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            d.draw(ctx, origin: .zero, pitch: Self.pitch, color: PocketKit.color(s.dots))
        }
        CATransaction.commit()
    }

    override func refresh() {
        clock.sync(position: state.position, duration: state.duration, playing: state.playing)
        redraw()
    }

    override func tick() {
        step += 1
        guard step % 2 == 0 || !state.playing else { return }   // 10 images/s suffisent à un petit afficheur
        if state.playing {
            let monitor = AudioLevelMonitor.shared
            var level: CGFloat = 0.6
            if monitor.isCapturing { level = CGFloat(monitor.sample().level) }
            let t = Double(step)
            for i in levels.indices {
                // Forme propre à chaque barre, modulée par le niveau réel du son (quand il est écouté).
                let shape = 0.6 + 0.4 * sin(t * (0.21 + Double(i % 3) * 0.05) + Double(i) * 0.75)
                let tilt = 1 - Double(i) / 40
                let target = Motion.reduced ? level * CGFloat(tilt) * 0.6 : min(1, level * CGFloat(shape * tilt) * 1.35)
                levels[i] = target > levels[i] ? target : max(target, levels[i] - 0.22)
            }
        } else {
            levels = levels.map { _ in 0 }
        }
        redraw()
    }

    override func setRunning(_ running: Bool) {
        if !running { levels = levels.map { _ in 0 } }
    }

    // MARK: Commandes

    func key(at p: CGPoint) -> Key? {
        let c = Self.padCentre
        let dx = p.x - c.x, dy = p.y - c.y, d = (dx * dx + dy * dy).squareRoot()
        if d <= Self.centreRadius + 1 { return .centre }
        if d <= Self.padRadius + 3 {
            if abs(dx) > abs(dy) { return dx > 0 ? .next : .previous }
            return dy > 0 ? .view : .restart
        }
        // Capuchon posé, ou connecteur nu (pour le remettre).
        if CGRect(x: capOff ? 40 : 14, y: 33, width: capOff ? 52 : 80, height: 137).contains(p) { return .cap }
        return nil
    }

    override func mouseDown(with event: NSEvent) { push(at: gridPoint(event)) }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { press.path = nil }

    func push(at p: CGPoint) {
        guard let key = key(at: p) else {
            if Self.window.contains(p) { cyclePage() }
            return
        }
        UISound.play(.click)
        switch key {
        case .cap:
            capOff.toggle()
            CATransaction.begin()
            CATransaction.setAnimationDuration(Motion.reduced ? 0 : 0.28)
            placeCap()
            CATransaction.commit()
            return
        case .view: cyclePage()
        case .restart: seek(0)
        case .previous: onAction?(.previous)
        case .next: onAction?(.next)
        case .centre: onAction?(.playPause)
        }
        showPress(key)
    }

    private func showPress(_ key: Key) {
        let c = scaled(Self.padCentre)
        let path = CGMutablePath()
        if key == .centre {
            path.addEllipse(in: PocketKit.ellipse(c, Self.centreRadius * k))
        } else {
            let mid: CGFloat = key == .next ? 0 : (key == .view ? .pi / 2 : (key == .previous ? .pi : -.pi / 2))
            path.addArc(center: c, radius: (Self.padRadius - 3) * k, startAngle: mid - .pi / 4, endAngle: mid + .pi / 4,
                        clockwise: false)
            path.addArc(center: c, radius: (Self.centreRadius + 2) * k, startAngle: mid + .pi / 4, endAngle: mid - .pi / 4,
                        clockwise: true)
            path.closeSubpath()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        press.path = path
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in self?.press.path = nil }
    }

    private func cyclePage() {
        page = Page(rawValue: (page.rawValue + 1) % Page.allCases.count) ?? .track
        redraw()
    }

    override func scroll(by delta: CGFloat, at point: CGPoint) -> Bool {
        guard state.duration > 0 else { return false }
        pending = PocketKit.position(pending ?? clock.now, adding: Double(delta) * 3, duration: state.duration)
        redraw()
        send?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let target = self.pending else { return }
            self.pending = nil
            self.clock.sync(position: target, duration: self.state.duration, playing: self.state.playing)
            self.seek(target / self.state.duration)
        }
        send = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        return true
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        (super.accessibilityCustomActions() ?? []) + [
            NSAccessibilityCustomAction(name: String(localized: "Revenir au début")) { [weak self] in self?.seek(0); return true },
            NSAccessibilityCustomAction(name: String(localized: "Changer de vue")) { [weak self] in self?.cyclePage(); return true },
        ]
    }
}
