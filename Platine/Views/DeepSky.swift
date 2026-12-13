import SwiftUI
import AppKit

/// Ciel profond des constellations : Voie lactée structurée (nuages d'étoiles, bandes de poussière,
/// amas, nébuleuses) et milliers d'étoiles de magnitudes et de températures différentes.
/// Calculé une seule fois par taille d'écran (hors du fil principal), puis simplement déplacé.
enum DeepSky {
    private static let lock = NSLock()
    private static var cache: (size: CGSize, image: CGImage)?

    /// Marge autour de l'écran : la place de dériver sans montrer le bord.
    static let overscan: CGFloat = 1.18

    static func cached(for size: CGSize) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        return cache?.size == size ? cache?.image : nil
    }

    /// Calcul long (quelques dixièmes de seconde) : à appeler de préférence hors du fil principal.
    static func image(for size: CGSize, scale: CGFloat = 1) -> CGImage? {
        if let image = cached(for: size) { return image }
        let full = CGSize(width: (size.width * overscan).rounded(), height: (size.height * overscan).rounded())
        guard full.width >= 2, full.height >= 2 else { return nil }
        // Net sur écran Retina, mais jamais plus de 8 millions de pixels en mémoire.
        let s = min(scale, max(1, (8_000_000 / (full.width * full.height)).squareRoot()))
        guard let image = render(full, scale: s) else { return nil }
        lock.lock(); cache = (size, image); lock.unlock()
        return image
    }

    /// Couleur d'une étoile selon sa « température » : bleutée, blanche, jaune ou orangée.
    static func starColor(_ t: Double) -> (CGFloat, CGFloat, CGFloat) {
        switch t {
        case ..<0.18: return (0.66, 0.77, 1.0)
        case ..<0.62: return (0.96, 0.97, 1.0)
        case ..<0.86: return (1.0, 0.91, 0.72)
        default: return (1.0, 0.74, 0.52)
        }
    }

    // MARK: - Bruit (grille de valeurs, plusieurs octaves)

    private static func lattice(_ x: Int, _ y: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263)
        h = (h ^ (h >> 13)) &* 1274126177
        return Float((h ^ (h >> 16)) & 0xffff) / 65535
    }

    private static func noise(_ x: Float, _ y: Float) -> Float {
        let xf = x.rounded(.down), yf = y.rounded(.down)
        let xi = Int(xf), yi = Int(yf)
        var u = x - xf, v = y - yf
        u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
        let a = lattice(xi, yi), b = lattice(xi + 1, yi), c = lattice(xi, yi + 1), d = lattice(xi + 1, yi + 1)
        return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
    }

    private static func fbm(_ x: Float, _ y: Float, _ octaves: Int) -> Float {
        var sum: Float = 0, amp: Float = 0.5, fx = x, fy = y, norm: Float = 0
        for _ in 0..<octaves {
            sum += amp * noise(fx, fy)
            norm += amp
            amp *= 0.55
            // Rotation entre octaves : pas de quadrillage visible.
            (fx, fy) = (fx * 1.62 - fy * 1.18 + 17.3, fx * 1.18 + fy * 1.62 + 5.1)
        }
        return sum / norm
    }

    private static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    // MARK: - Champ diffus

    /// Lumière et poussière calculées à résolution réduite, puis agrandies sous les étoiles.
    private struct Field {
        let width: Int, height: Int
        var pixels: [UInt8]
        var light: [Float]
        var dust: [Float]

        func sample(_ x: CGFloat, _ y: CGFloat) -> (light: Float, dust: Float) {
            let i = min(width - 1, max(0, Int(x * CGFloat(width))))
            let j = min(height - 1, max(0, Int(y * CGFloat(height))))
            return (light[j * width + i], dust[j * width + i])
        }
    }

    /// Géométrie de la bande, en unités de hauteur d'écran, origine en haut à gauche.
    private struct Band {
        let start: SIMD2<Float>, dir: SIMD2<Float>, normal: SIMD2<Float>
        let length: Float

        init(aspect: Float) {
            let a = SIMD2<Float>(-0.05 * aspect, 0.90), b = SIMD2<Float>(1.05 * aspect, 0.12)
            let d = b - a
            length = (d.x * d.x + d.y * d.y).squareRoot()
            start = a
            dir = d / length
            normal = SIMD2<Float>(-dir.y, dir.x)
        }

        func coordinates(_ p: SIMD2<Float>) -> (t: Float, v: Float) {
            let q = p - start
            let t = q.x * dir.x + q.y * dir.y
            return (t, q.x * normal.x + q.y * normal.y - 0.045 * sin(t * 2.3 + 0.8))
        }

        func point(t: Float, v: Float) -> SIMD2<Float> {
            start + dir * t + normal * (v + 0.045 * sin(t * 2.3 + 0.8))
        }

        /// Renflement du cœur galactique, vers les deux tiers.
        func bulge(_ t: Float) -> Float {
            let d = (t / length - 0.64) / 0.17
            return exp(-d * d)
        }
    }

    private static func field(width fw: Int, height fh: Int) -> Field {
        let aspect = Float(fw) / Float(fh)
        let band = Band(aspect: aspect)
        var out = Field(width: fw, height: fh, pixels: [UInt8](repeating: 255, count: fw * fh * 4),
                        light: [Float](repeating: 0, count: fw * fh), dust: [Float](repeating: 0, count: fw * fh))
        // Nébuleuses d'émission : petites taches rosées le long de la bande.
        let knots: [(SIMD2<Float>, Float)] = [(band.point(t: band.length * 0.30, v: -0.03), 0.035),
                                              (band.point(t: band.length * 0.52, v: 0.07), 0.022),
                                              (band.point(t: band.length * 0.83, v: -0.06), 0.028)]
        out.pixels.withUnsafeMutableBufferPointer { px in
        out.light.withUnsafeMutableBufferPointer { lightOut in
        out.dust.withUnsafeMutableBufferPointer { dustOut in
            DispatchQueue.concurrentPerform(iterations: fh) { j in
                let y = (Float(j) + 0.5) / Float(fh)
                for i in 0..<fw {
                    let p = SIMD2<Float>((Float(i) + 0.5) / Float(fh), y)
                    // Fond : bleu nuit, un peu plus clair vers l'horizon.
                    var r: Float = 0.010 + 0.014 * y, g: Float = 0.014 + 0.014 * y, b: Float = 0.036 + 0.026 * y
                    let (t, v) = band.coordinates(p)
                    let bulge = band.bulge(t)
                    let w = 0.105 + 0.07 * noise(t * 2.1, 3.7) + 0.075 * bulge
                    var light: Float = 0, dust: Float = 0
                    if abs(v) < w * 4.5 {
                        let wx = fbm(t * 3.1 + 11, v * 3.1, 3) - 0.5, wy = fbm(t * 3.1, v * 3.1 + 23, 3) - 0.5
                        let core = v / w
                        let glow = exp(-core * core)
                        // Nuages d'étoiles, à deux échelles.
                        let clouds = fbm(t * 5.5 + wx * 2.2, v * 7 + wy * 2.2, 5)
                        let grain = fbm(t * 19 + wy * 3, v * 19 + wx * 3, 4)
                        let patch = smooth(0.34, 0.74, clouds)
                        let halo = exp(-core * core / 6)
                        light = glow * (0.10 + 0.82 * patch + 0.55 * smooth(0.48, 0.80, grain) * patch)
                            * (0.72 + 0.60 * bulge) + halo * 0.085

                        // Grande fissure sombre, étirée le long de la bande, au bord déchiqueté.
                        let qx = t + wx * 0.10, qy = v + wy * 0.085
                        let rift = 0.030 * sin(t * 3.4) + (fbm(t * 2.6 + 40, 1.3, 3) - 0.5) * 0.13
                        let torn = fbm(qx * 34 + 5, qy * 46, 4) - 0.5
                        let d = (qy - rift + torn * 0.05) / (w * 0.46)
                        let lane = fbm(qx * 6, qy * 21, 5) + torn * 0.35
                        dust = exp(-d * d) * smooth(0.36, 0.62, lane)
                        // Filaments fins et globules.
                        let ridge = 1 - abs(2 * fbm(qx * 7 + 7, qy * 24 + 3, 5) - 1)
                        dust += smooth(0.84, 0.99, ridge + torn * 0.2) * exp(-core * core / 1.4) * 0.55
                        dust += smooth(0.60, 0.76, fbm(qx * 17 + 61, qy * 34, 5) + torn * 0.2) * exp(-core * core / 1.2) * 0.50
                        dust = min(1, dust)

                        // Bleu froid sur les bords, ivoire chaud vers le cœur.
                        let warm = min(1, bulge * 0.9 + 0.35 * glow * patch)
                        let cold = SIMD3<Float>(0.25, 0.31, 0.53), hot = SIMD3<Float>(0.60, 0.50, 0.41)
                        let tint = cold + (hot - cold) * warm
                        r += tint.x * light * 0.78; g += tint.y * light * 0.78; b += tint.z * light * 0.78
                        // La poussière éteint surtout le bleu et laisse un liseré brun.
                        r *= 1 - 0.74 * dust; g *= 1 - 0.80 * dust; b *= 1 - 0.84 * dust
                        let rim = dust * (1 - dust) * glow
                        r += 0.085 * rim; g += 0.042 * rim; b += 0.020 * rim
                    }
                    for (c, radius) in knots {
                        let d = p - c
                        let q = (d.x * d.x + d.y * d.y) / (radius * radius)
                        if q < 6 {
                            let k = exp(-q) * (0.25 + 0.75 * smooth(0.35, 0.7, fbm(p.x * 45, p.y * 45, 4))) * (1 - 0.7 * dust)
                            r += 0.34 * k; g += 0.09 * k; b += 0.17 * k
                        }
                    }
                    // Tramage : pas de paliers dans les dégradés sombres.
                    let n = (lattice(i &* 3 &+ 1, j &* 5 &+ 2) - 0.5) / 255
                    let o = (j * fw + i) * 4
                    px[o] = UInt8(min(255, max(0, (r + n) * 255)))
                    px[o + 1] = UInt8(min(255, max(0, (g + n) * 255)))
                    px[o + 2] = UInt8(min(255, max(0, (b + n) * 255)))
                    lightOut[j * fw + i] = light
                    dustOut[j * fw + i] = dust
                }
            }
        }}}
        return out
    }

    // MARK: - Image complète

    static func render(_ size: CGSize, scale: CGFloat = 1) -> CGImage? {
        let w = size.width, h = size.height
        let fw = Int(min(1100, w)), fh = max(1, Int(CGFloat(fw) * h / w))
        let sky = field(width: fw, height: fh)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(sky.pixels) as CFData),
              let base = CGImage(width: fw, height: fh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: fw * 4,
                                 space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }

        return Materials.image(size, scale: scale) { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(base, in: CGRect(origin: .zero, size: size))

            var r = SeededRandom(seed: 90125)
            func next() -> CGFloat { CGFloat(r.next()) }
            func bell() -> CGFloat { (next() + next() + next()) / 1.5 - 1 }
            /// `p` compté depuis le haut, comme le champ diffus.
            func dot(_ p: CGPoint, _ radius: CGFloat, _ c: (CGFloat, CGFloat, CGFloat), _ alpha: CGFloat) {
                ctx.setFillColor(Materials.rgb(c.0, c.1, c.2, alpha))
                ctx.fillEllipse(in: CGRect(x: p.x - radius, y: h - p.y - radius, width: radius * 2, height: radius * 2))
            }
            func anywhere() -> CGPoint { CGPoint(x: next() * w, y: next() * h) }
            let density = w * h / 1_000_000

            // Fond d'étoiles : beaucoup de très faibles, peu de vives.
            for _ in 0..<Int(3000 * density) {
                let m = pow(next(), 5)
                dot(anywhere(), 0.28 + 0.75 * m, starColor(r.next()), 0.10 + 0.30 * next() + 0.55 * m)
            }
            // Grain serré de la Voie lactée : suit les nuages et disparaît derrière les poussières.
            var placed = 0, tries = 0
            let wanted = Int(14000 * density)
            while placed < wanted && tries < wanted * 12 {
                tries += 1
                let p = anywhere()
                let s = sky.sample(p.x / w, p.y / h)
                guard r.next() < Double(s.light * s.light * (1 - 0.93 * s.dust)) * 1.7 else { continue }
                placed += 1
                let m = pow(next(), 6)
                dot(p, 0.26 + 0.55 * m, starColor(0.2 + 0.75 * r.next()), 0.16 + 0.36 * next() + 0.4 * m)
            }

            let band = Band(aspect: Float(w / h))
            func onBand(_ t: Float, _ v: Float) -> CGPoint {
                let p = band.point(t: band.length * t, v: v)
                return CGPoint(x: CGFloat(p.x) * h, y: CGFloat(p.y) * h)
            }
            // Amas ouverts (jeunes, bleutés, épars) et amas globulaires (vieux, dorés, serrés).
            for (center, spread, count) in [(onBand(0.20, -0.17), h * 0.030, 70), (onBand(0.47, 0.19), h * 0.022, 46),
                                            (onBand(0.91, 0.12), h * 0.026, 55)] {
                for _ in 0..<count {
                    let m = pow(next(), 3)
                    dot(CGPoint(x: center.x + bell() * spread * 1.6, y: center.y + bell() * spread * 1.3),
                        0.4 + 1.1 * m, starColor(next() < 0.8 ? 0.1 : 0.5), 0.35 + 0.6 * m)
                }
            }
            for (center, radius) in [(onBand(0.72, -0.24), h * 0.013), (CGPoint(x: w * 0.17, y: h * 0.26), h * 0.009)] {
                Materials.radial(ctx, [Materials.rgb(1, 0.88, 0.66, 0.34), Materials.rgb(1, 0.85, 0.62, 0)], [0, 1],
                                 center: CGPoint(x: center.x, y: h - center.y), radius: radius * 1.6)
                for _ in 0..<260 {
                    let d = pow(next(), 2.4) * radius * 1.9, a = next() * 2 * .pi
                    dot(CGPoint(x: center.x + cos(a) * d, y: center.y + sin(a) * d), 0.3 + 0.45 * next(),
                        starColor(0.66 + 0.25 * r.next()), 0.25 + 0.55 * next())
                }
            }

            // Étoiles moyennes : un léger halo coloré.
            for _ in 0..<Int(150 * density) {
                let p = anywhere(), c = starColor(r.next()), m = pow(next(), 2)
                dot(p, 2.2 + 2.4 * m, c, 0.07 + 0.05 * m)
                dot(p, 0.75 + 0.85 * m, c, 0.65 + 0.35 * next())
            }
            // Quelques étoiles proches, toutes différentes : halo seul, 4 ou 6 aigrettes, inclinées ou non.
            ctx.setBlendMode(.screen)
            for k in 0..<max(3, Int(8 * density)) {
                let top = anywhere()
                let p = CGPoint(x: top.x, y: h - top.y)
                let c = starColor(r.next())
                let m = pow(next(), 1.6)
                let radius = 1.0 + 1.6 * m
                Materials.radial(ctx, [Materials.rgb(c.0, c.1, c.2, 0.34), Materials.rgb(c.0, c.1, c.2, 0.07),
                                       Materials.rgb(c.0, c.1, c.2, 0)], [0, 0.35, 1], center: p, radius: radius * (6 + 6 * m))
                let branches = [0, 4, 6, 4][k % 4]
                if branches > 0 {
                    let tilt = branches == 6 ? 0.26 : next() * 0.5
                    for n in 0..<(branches / 2) {
                        let a = tilt + CGFloat(n) * .pi / CGFloat(branches / 2)
                        let reach = radius * (5 + 9 * m) * (branches == 6 ? 0.7 : 1)
                        Materials.spike(ctx, center: p, angle: a, reach: reach, width: 0.5 + 0.35 * m, color: c)
                    }
                }
                ctx.setFillColor(Materials.rgb(min(1, c.0 + 0.3), min(1, c.1 + 0.3), min(1, c.2 + 0.3), 0.96))
                ctx.fillEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            }
            ctx.setBlendMode(.normal)
        }
    }
}

extension Materials {
    /// Aigrette : un trait effilé qui s'éteint des deux côtés de l'étoile.
    static func spike(_ ctx: CGContext, center p: CGPoint, angle: CGFloat, reach: CGFloat, width: CGFloat,
                      color c: (CGFloat, CGFloat, CGFloat)) {
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: angle)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: -reach, y: 0))
        ctx.addLine(to: CGPoint(x: 0, y: width))
        ctx.addLine(to: CGPoint(x: reach, y: 0))
        ctx.addLine(to: CGPoint(x: 0, y: -width))
        ctx.closePath()
        ctx.clip()
        linear(ctx, [rgb(c.0, c.1, c.2, 0), rgb(c.0, c.1, c.2, 0.8), rgb(c.0, c.1, c.2, 0)], [0, 0.5, 1],
               from: CGPoint(x: -reach, y: 0), to: CGPoint(x: reach, y: 0))
        ctx.restoreGState()
    }
}

/// Le ciel qui dérive très lentement, avec quelques étoiles qui scintillent.
struct DeepSkyView: View {
    var animated: Bool
    /// Rendu hors écran (captures, tests) : le ciel est calculé tout de suite.
    var synchronous = false
    @State private var loaded: CGImage?

    var body: some View {
        GeometryReader { geo in
            let image = DeepSky.cached(for: geo.size)
                ?? (synchronous ? DeepSky.image(for: geo.size) : loaded)
            Group {
                if animated && !Motion.reduced {
                    TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                        layers(geo.size, image: image, t: context.date.timeIntervalSinceReferenceDate)
                    }
                } else {
                    layers(geo.size, image: image, t: 0)
                }
            }
            .task(id: "\(Int(geo.size.width))x\(Int(geo.size.height))") {
                let size = geo.size, scale = NSScreen.main?.backingScaleFactor ?? 2
                let result = await Task.detached(priority: .userInitiated) {
                    DeepSky.image(for: size, scale: scale)
                }.value
                withAnimation(.easeIn(duration: 0.6)) { loaded = result }
            }
        }
    }

    private func layers(_ size: CGSize, image: CGImage?, t: Double) -> some View {
        let slack = (DeepSky.overscan - 1) / 2
        return ZStack {
            Color(red: 0.012, green: 0.016, blue: 0.042)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .frame(width: size.width * DeepSky.overscan, height: size.height * DeepSky.overscan)
                    .offset(x: CGFloat(sin(t / 41)) * size.width * slack * 0.9,
                            y: CGFloat(cos(t / 53)) * size.height * slack * 0.9)
            }
            Canvas { ctx, canvas in
                var r = SeededRandom(seed: 77)
                for i in 0..<64 {
                    let p = CGPoint(x: r.next() * canvas.width, y: r.next() * canvas.height)
                    let speed = 0.5 + r.next() * 2.4
                    let c = DeepSky.starColor(r.next())
                    let m = pow(r.next(), 2.5)
                    // Deux fréquences superposées : un scintillement irrégulier, pas un clignotant.
                    let wave = 0.5 + 0.32 * sin(t * speed + Double(i)) + 0.18 * sin(t * speed * 2.7 + Double(i) * 3)
                    let light = max(0, wave)
                    let color = Color(red: c.0, green: c.1, blue: c.2)
                    let s = 0.9 + 2.0 * m
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)),
                             with: .color(color.opacity(0.20 + 0.80 * light * light)))
                    if m > 0.55 && light > 0.6 {
                        let reach = s * 3.5 * (light - 0.6) / 0.4
                        var cross = Path()
                        cross.move(to: CGPoint(x: p.x - reach, y: p.y)); cross.addLine(to: CGPoint(x: p.x + reach, y: p.y))
                        cross.move(to: CGPoint(x: p.x, y: p.y - reach)); cross.addLine(to: CGPoint(x: p.x, y: p.y + reach))
                        ctx.stroke(cross, with: .color(color.opacity(0.45)), lineWidth: 0.6)
                    }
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

/// Allure d'une étoile-mot : magnitude, température, aigrettes, scintillement. Fixée pour un mot donné.
struct StarLook {
    var magnitude: CGFloat
    var rgb: (CGFloat, CGFloat, CGFloat)
    /// 0, 4 ou 6 aigrettes.
    var spikes: Int
    var tilt: CGFloat
    var speed: Double
    var phase: Double

    init(_ r: inout SeededRandom, boost: CGFloat = 0) {
        magnitude = 0.62 + 0.68 * CGFloat(pow(r.next(), 1.4)) + boost
        rgb = DeepSky.starColor(r.next())
        let pick = r.next()
        spikes = magnitude < 1.02 ? 0 : (pick < 0.65 ? 4 : 6)
        tilt = spikes == 6 ? 0.26 : CGFloat(r.next() - 0.5) * 0.5
        speed = 1.1 + 2.6 * r.next()
        phase = 6.28 * r.next()
    }

    var color: Color { Color(red: rgb.0, green: rgb.1, blue: rgb.2) }
}

/// Dessin commun des étoiles-mots (Scène et bureau) : point dur, halo, aigrettes, trait lumineux.
enum StarArt {
    static func link(_ ctx: GraphicsContext, from a: CGPoint, to b: CGPoint, gapA: CGFloat, gapB: CGFloat,
                     drawn: CGFloat, accent: Color, strength: Double, width: CGFloat = 1) {
        // Le trait s'arrête avant les étoiles, comme sur une carte du ciel.
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > gapA + gapB + 2 else { return }
        let from = gapA / length, to = 1 - gapB / length
        let t = from + (to - from) * min(max(drawn, 0), 1)
        var path = Path()
        path.move(to: CGPoint(x: a.x + (b.x - a.x) * from, y: a.y + (b.y - a.y) * from))
        path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        ctx.stroke(path, with: .color(accent.opacity(0.15 * strength)),
                   style: StrokeStyle(lineWidth: 4 * width, lineCap: .round))
        ctx.stroke(path, with: .color(.white.opacity(0.58 * strength)),
                   style: StrokeStyle(lineWidth: 0.9 * width, lineCap: .round))
    }

    private static func disc(_ p: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }

    /// `glow` de 0 (pas encore chantée) à 1 (allumée) ; `flare` (0…1) marque l'étoile du mot chanté.
    static func star(_ ctx: GraphicsContext, at p: CGPoint, radius: CGFloat, look: StarLook, glow: Double,
                     flare: Double, accent: Color, strength: Double, time: Double) {
        let twinkle = 1 + 0.16 * sin(time * look.speed + look.phase) + 0.08 * sin(time * look.speed * 2.3)
        let r = radius * look.magnitude * (1 + 0.35 * CGFloat(flare))
        guard glow > 0 else {
            ctx.fill(disc(p, r * 1.5), with: .color(look.color.opacity(0.10 * strength)))
            ctx.fill(disc(p, r * 0.55), with: .color(look.color.opacity(min(1, 0.62 * twinkle) * strength)))
            return
        }
        let halo = r * (4.6 + 1.4 * look.magnitude + 2 * CGFloat(flare))
        let inner = flare > 0 ? accent : look.color
        ctx.fill(disc(p, halo), with: .radialGradient(
            Gradient(stops: [.init(color: inner.opacity((0.34 + 0.2 * flare) * glow * strength * twinkle), location: 0),
                             .init(color: accent.opacity(0.11 * glow * strength), location: 0.36),
                             .init(color: .clear, location: 1)]),
            center: p, startRadius: 0, endRadius: halo))
        let branches = flare > 0.3 ? max(4, look.spikes) : look.spikes
        if branches > 0 {
            let reach = r * (3.6 + 2.4 * look.magnitude + 4.5 * CGFloat(flare)) * CGFloat(twinkle)
            for n in 0..<(branches / 2) {
                let a = look.tilt + CGFloat(n) * .pi / CGFloat(branches / 2)
                let long = reach * (n == 0 ? 1 : 0.72)
                let dx = cos(a) * long, dy = sin(a) * long
                let half = max(0.45, r * 0.17)
                let nx = -sin(a) * half, ny = cos(a) * half
                var spike = Path()
                spike.move(to: CGPoint(x: p.x - dx, y: p.y - dy))
                spike.addLine(to: CGPoint(x: p.x + nx, y: p.y + ny))
                spike.addLine(to: CGPoint(x: p.x + dx, y: p.y + dy))
                spike.addLine(to: CGPoint(x: p.x - nx, y: p.y - ny))
                spike.closeSubpath()
                ctx.fill(spike, with: .linearGradient(
                    Gradient(colors: [.clear, look.color.opacity(0.85 * glow * strength), .clear]),
                    startPoint: CGPoint(x: p.x - dx, y: p.y - dy), endPoint: CGPoint(x: p.x + dx, y: p.y + dy)))
            }
        }
        ctx.fill(disc(p, r * 1.8), with: .radialGradient(
            Gradient(colors: [look.color.opacity(0.95 * strength), look.color.opacity(0)]),
            center: p, startRadius: r * 0.4, endRadius: r * 1.8))
        ctx.fill(disc(p, r * (0.55 + 0.35 * CGFloat(glow))), with: .color(.white.opacity(strength)))
    }
}
