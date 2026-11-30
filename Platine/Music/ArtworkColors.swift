import AppKit

/// Extrait quelques couleurs vives d'une pochette pour teinter l'île, le Beat Glow et l'aura.
enum ArtworkColors {
    static let defaults: [NSColor] = [
        NSColor(srgbRed: 0.36, green: 0.56, blue: 0.78, alpha: 1),
        NSColor(srgbRed: 0.62, green: 0.38, blue: 0.85, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.42, blue: 0.62, alpha: 1),
    ]

    static func palette(from image: NSImage) -> [NSColor] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return defaults }
        let w = 12, h = 12
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drew: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return defaults }

        struct Candidate { let color: NSColor; let score: CGFloat; let hue: CGFloat }
        var candidates: [Candidate] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let c = NSColor(srgbRed: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255,
                            blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
            var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
            c.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
            candidates.append(Candidate(color: c, score: sat * 0.7 + bri * 0.3, hue: hue))
        }
        candidates.sort { $0.score > $1.score }

        var picked: [Candidate] = []
        for c in candidates where picked.count < 3 {
            let distinct = picked.allSatisfy { p in
                let d = abs(p.hue - c.hue)
                return min(d, 1 - d) > 0.08
            }
            if distinct { picked.append(c) }
        }
        while picked.count < 3, let c = candidates.first { picked.append(c) }

        return picked.map { vivid($0.color) }
    }

    /// Évite les couleurs ternes ou trop sombres qui disparaissent sur fond noir.
    static func vivid(_ c: NSColor) -> NSColor {
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, a: CGFloat = 0
        (c.usingColorSpace(.sRGB) ?? c).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &a)
        return NSColor(hue: hue, saturation: max(sat, 0.45), brightness: max(bri, 0.85), alpha: 1)
    }
}
