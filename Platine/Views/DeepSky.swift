import SwiftUI
import AppKit

/// Ciel profond des constellations : Voie lactée, poussières sombres, milliers d'étoiles de tailles
/// et de températures différentes. Calculé une fois par taille d'écran, puis simplement déplacé.
enum DeepSky {
    private static var cache: (size: CGSize, image: CGImage)?

    /// Marge autour de l'écran : la place de dériver sans montrer le bord.
    static let overscan: CGFloat = 1.18

    static func image(for size: CGSize) -> CGImage? {
        if let cache, cache.size == size { return cache.image }
        guard let image = render(CGSize(width: size.width * overscan, height: size.height * overscan)) else { return nil }
        cache = (size, image)
        return image
    }

    /// Couleur d'une étoile selon sa « température » : bleutée, blanche, jaune ou orangée.
    static func starColor(_ t: Double) -> (CGFloat, CGFloat, CGFloat) {
        switch t {
        case ..<0.18: return (0.68, 0.78, 1.0)
        case ..<0.70: return (0.97, 0.98, 1.0)
        case ..<0.90: return (1.0, 0.92, 0.75)
        default: return (1.0, 0.76, 0.58)
        }
    }

    static func render(_ size: CGSize) -> CGImage? {
        Materials.image(size, scale: 1) { ctx in
            var r = SeededRandom(seed: 90125)
            let w = size.width, h = size.height
            func next() -> CGFloat { CGFloat(r.next()) }
            /// Hasard centré (somme de trois tirages : approche une courbe en cloche).
            func bell() -> CGFloat { (next() + next() + next()) / 1.5 - 1 }

            Materials.linear(ctx, [Materials.rgb(0.012, 0.016, 0.042), Materials.rgb(0.030, 0.026, 0.066),
                                   Materials.rgb(0.008, 0.010, 0.026)], [0, 0.55, 1],
                             from: CGPoint(x: 0, y: h), to: CGPoint(x: w, y: 0))

            // La Voie lactée traverse le ciel en diagonale.
            let start = CGPoint(x: -w * 0.05, y: h * 0.12), end = CGPoint(x: w * 1.05, y: h * 0.86)
            let length = hypot(end.x - start.x, end.y - start.y)
            let normal = CGPoint(x: -(end.y - start.y) / length, y: (end.x - start.x) / length)
            func band(_ spread: CGFloat) -> CGPoint {
                let t = next(), off = bell() * spread
                return CGPoint(x: start.x + (end.x - start.x) * t + normal.x * off,
                               y: start.y + (end.y - start.y) * t + normal.y * off)
            }
            func cloud(_ c: CGPoint, _ radius: CGFloat, _ rgb: (CGFloat, CGFloat, CGFloat), _ alpha: CGFloat) {
                Materials.radial(ctx, [Materials.rgb(rgb.0, rgb.1, rgb.2, alpha), Materials.rgb(rgb.0, rgb.1, rgb.2, 0)],
                                 [0, 1], center: c, radius: radius)
            }
            ctx.setBlendMode(.screen)
            let tints: [(CGFloat, CGFloat, CGFloat)] = [(0.45, 0.50, 0.85), (0.72, 0.55, 0.62), (0.35, 0.62, 0.72), (0.85, 0.78, 0.66)]
            for _ in 0..<420 {
                cloud(band(h * 0.16), h * (0.015 + 0.09 * next() * next()), tints[Int(next() * 3.999)], 0.04 + 0.05 * next())
            }
            // Poussières sombres qui découpent la bande.
            ctx.setBlendMode(.normal)
            for _ in 0..<170 {
                cloud(band(h * 0.05), h * (0.008 + 0.035 * next()), (0.008, 0.008, 0.02), 0.20 + 0.25 * next())
            }

            func star(_ p: CGPoint, _ radius: CGFloat, _ alpha: CGFloat) {
                let c = starColor(r.next())
                ctx.setFillColor(Materials.rgb(c.0, c.1, c.2, alpha))
                ctx.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            }
            let density = w * h / 1_000_000
            for _ in 0..<Int(3200 * density) { star(CGPoint(x: next() * w, y: next() * h), 0.25 + 0.55 * pow(next(), 3), 0.12 + 0.6 * next()) }
            for _ in 0..<Int(3800 * density) { star(band(h * 0.14), 0.2 + 0.4 * pow(next(), 4), 0.10 + 0.45 * next()) }
            for _ in 0..<Int(140 * density) { star(CGPoint(x: next() * w, y: next() * h), 0.8 + 1.0 * next(), 0.65 + 0.35 * next()) }
            // Quelques étoiles proches, avec halo et aigrettes de diffraction.
            ctx.setBlendMode(.screen)
            for _ in 0..<Int(9 * density) {
                let p = CGPoint(x: next() * w, y: next() * h)
                let c = starColor(r.next())
                let size = 1.2 + 1.1 * next()
                cloud(p, size * 9, c, 0.30)
                for (dx, dy) in [(CGFloat(1), CGFloat(0)), (0, 1)] {
                    let reach = size * (6 + 5 * next())
                    Materials.linearSpike(ctx, center: p, dx: dx * reach, dy: dy * reach, color: c)
                }
                ctx.setFillColor(Materials.gray(1, 0.95))
                ctx.fillEllipse(in: CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2))
            }
            ctx.setBlendMode(.normal)
        }
    }
}

extension Materials {
    /// Aigrette : un trait qui s'éteint des deux côtés de l'étoile.
    static func linearSpike(_ ctx: CGContext, center p: CGPoint, dx: CGFloat, dy: CGFloat, color c: (CGFloat, CGFloat, CGFloat)) {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: p.x - max(abs(dx), 0.5), y: p.y - max(abs(dy), 0.5),
                            width: max(abs(dx) * 2, 1), height: max(abs(dy) * 2, 1)))
        linear(ctx, [rgb(c.0, c.1, c.2, 0), rgb(c.0, c.1, c.2, 0.85), rgb(c.0, c.1, c.2, 0)], [0, 0.5, 1],
               from: CGPoint(x: p.x - dx, y: p.y - dy), to: CGPoint(x: p.x + dx, y: p.y + dy))
        ctx.restoreGState()
    }
}

/// Le ciel qui dérive très lentement, avec quelques étoiles qui scintillent.
struct DeepSkyView: View {
    var animated: Bool

    var body: some View {
        GeometryReader { geo in
            if animated && !Motion.reduced {
                TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                    layers(geo.size, t: context.date.timeIntervalSinceReferenceDate)
                }
            } else {
                layers(geo.size, t: 0)
            }
        }
    }

    private func layers(_ size: CGSize, t: Double) -> some View {
        let slack = (DeepSky.overscan - 1) / 2
        return ZStack {
            if let image = DeepSky.image(for: size) {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: size.width * DeepSky.overscan, height: size.height * DeepSky.overscan)
                    .offset(x: CGFloat(sin(t / 41)) * size.width * slack * 0.9,
                            y: CGFloat(cos(t / 53)) * size.height * slack * 0.9)
            }
            Canvas { ctx, canvas in
                var r = SeededRandom(seed: 77)
                for i in 0..<70 {
                    let p = CGPoint(x: r.next() * canvas.width, y: r.next() * canvas.height)
                    let speed = 0.6 + r.next() * 1.8
                    let twinkle = max(0, sin(t * speed + Double(i)))
                    let c = DeepSky.starColor(r.next())
                    let s = 0.8 + r.next() * 1.3
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                             with: .color(Color(red: c.0, green: c.1, blue: c.2).opacity(0.25 + 0.75 * twinkle * twinkle)))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// Réglage « Réduire les animations » de macOS.
enum Motion {
    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

/// Dessin commun des étoiles-mots (Scène et bureau) : point dur, halo, aigrettes, trait lumineux.
enum StarArt {
    static func link(_ ctx: GraphicsContext, from a: CGPoint, to b: CGPoint, drawn: CGFloat, accent: Color, strength: Double) {
        // Le trait s'arrête avant les étoiles, comme sur une carte du ciel.
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 24 else { return }
        let gap = 11 / length
        let t = gap + (1 - 2 * gap) * min(max(drawn, 0), 1)
        var path = Path()
        path.move(to: CGPoint(x: a.x + (b.x - a.x) * gap, y: a.y + (b.y - a.y) * gap))
        path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        ctx.stroke(path, with: .color(accent.opacity(0.22 * strength)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        ctx.stroke(path, with: .color(.white.opacity(0.62 * strength)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
    }

    /// `glow` de 0 (pas encore chantée) à 1 (allumée) ; `flare` renforce les aigrettes de l'étoile du moment.
    static func star(_ ctx: GraphicsContext, at p: CGPoint, radius r: CGFloat, glow: Double, flare: Double,
                     accent: Color, strength: Double) {
        func circle(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
        }
        guard glow > 0 else {
            ctx.fill(circle(r * 0.55), with: .color(.white.opacity(0.42 * strength)))
            return
        }
        ctx.fill(circle(r * 7), with: .radialGradient(
            Gradient(stops: [.init(color: accent.opacity(0.5 * glow * strength), location: 0),
                             .init(color: accent.opacity(0.13 * glow * strength), location: 0.35),
                             .init(color: .clear, location: 1)]),
            center: p, startRadius: 0, endRadius: r * 7))
        let reach = r * (5 + 6 * flare)
        for (dx, dy) in [(CGFloat(1), CGFloat(0)), (0, 1)] {
            var spike = Path()
            spike.move(to: CGPoint(x: p.x - dx * reach, y: p.y - dy * reach))
            spike.addLine(to: CGPoint(x: p.x + dx * reach, y: p.y + dy * reach))
            ctx.stroke(spike, with: .linearGradient(
                Gradient(colors: [.clear, .white.opacity(0.8 * glow * strength), .clear]),
                startPoint: CGPoint(x: p.x - dx * reach, y: p.y - dy * reach),
                endPoint: CGPoint(x: p.x + dx * reach, y: p.y + dy * reach)), lineWidth: 0.9)
        }
        ctx.fill(circle(r * 1.9), with: .radialGradient(Gradient(colors: [.white.opacity(0.95 * strength), .clear]),
                                                         center: p, startRadius: r * 0.3, endRadius: r * 1.9))
        ctx.fill(circle(r * (0.55 + 0.45 * glow)), with: .color(.white.opacity(strength)))
    }
}
