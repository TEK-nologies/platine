// Dessine l'icône de Platine (aucune image externe) : swift tools/make-icon.swift <sortie.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
}

// Forme d'icône macOS : carré arrondi de 824 pt dans 1024, ombre portée douce.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
ctx.addPath(tilePath); ctx.setFillColor(color(0x1B1B1F)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
ctx.drawLinearGradient(gradient([color(0x3A3A40), color(0x1A1A1E), color(0x0E0E11)], [0, 0.55, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

// Disque vinyle.
let c = CGPoint(x: 470, y: 470)
let r: CGFloat = 300
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0x000000, 0.6))
ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
ctx.setFillColor(color(0x0B0B0D)); ctx.fillPath()
ctx.restoreGState()
// Sillons.
for i in 0..<34 {
    let rr = r * (0.42 + 0.56 * CGFloat(i) / 33)
    ctx.setStrokeColor(color(0xFFFFFF, i % 7 == 0 ? 0.10 : 0.045))
    ctx.setLineWidth(i % 7 == 0 ? 2.2 : 1.2)
    ctx.strokeEllipse(in: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr))
}
// Reflets en éventail, opposés.
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)); ctx.clip()
for base in [CGFloat.pi * 0.28, CGFloat.pi * 1.28] {
    for k in 0..<18 {
        let spread = CGFloat(k) / 17
        let a0 = base - 0.28 + spread * 0.56
        let alpha = 0.10 * sin(spread * .pi)
        ctx.move(to: c)
        ctx.addArc(center: c, radius: r, startAngle: a0, endAngle: a0 + 0.035, clockwise: false)
        ctx.closePath()
        ctx.setFillColor(color(0xFFFFFF, alpha)); ctx.fillPath()
    }
}
ctx.restoreGState()
// Bord brillant.
ctx.setStrokeColor(color(0xFFFFFF, 0.16)); ctx.setLineWidth(3)
ctx.strokeEllipse(in: CGRect(x: c.x - r + 2, y: c.y - r + 2, width: 2 * r - 4, height: 2 * r - 4))
// Étiquette.
let lr: CGFloat = 108
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - lr, y: c.y - lr, width: 2 * lr, height: 2 * lr)); ctx.clip()
ctx.drawLinearGradient(gradient([color(0xFF9F0A), color(0xFF375F)], [0, 1]),
                       start: CGPoint(x: c.x - lr, y: c.y + lr), end: CGPoint(x: c.x + lr, y: c.y - lr), options: [])
ctx.setStrokeColor(color(0xFFFFFF, 0.25)); ctx.setLineWidth(3)
ctx.strokeEllipse(in: CGRect(x: c.x - lr * 0.72, y: c.y - lr * 0.72, width: lr * 1.44, height: lr * 1.44))
ctx.restoreGState()
ctx.setFillColor(color(0x0B0B0D))
ctx.fillEllipse(in: CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28))

// Bras de lecture : pivot en haut à droite, tube argenté, tête et cellule rouge.
let pivot = CGPoint(x: 790, y: 770)
let tip = CGPoint(x: 640, y: 420)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 6, height: -10), blur: 14, color: color(0x000000, 0.55))
ctx.setLineCap(.round)
ctx.setStrokeColor(color(0xD9DADF)); ctx.setLineWidth(22)
ctx.move(to: pivot); ctx.addLine(to: CGPoint(x: 700, y: 470)); ctx.addLine(to: tip); ctx.strokePath()
// Tête.
ctx.translateBy(x: tip.x, y: tip.y)
ctx.rotate(by: -0.75)
let head = CGRect(x: -34, y: -58, width: 68, height: 76)
ctx.addPath(CGPath(roundedRect: head, cornerWidth: 12, cornerHeight: 12, transform: nil))
ctx.setFillColor(color(0xC7C8CE)); ctx.fillPath()
ctx.setFillColor(color(0xFF3B30))
ctx.fill(CGRect(x: -16, y: -54, width: 32, height: 26))
ctx.restoreGState()
// Pivot et contrepoids.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: color(0x000000, 0.5))
ctx.addEllipse(in: CGRect(x: pivot.x - 54, y: pivot.y - 54, width: 108, height: 108))
ctx.clip()
ctx.drawRadialGradient(gradient([color(0xF2F2F5), color(0x8E8E93)], [0, 1]),
                       startCenter: CGPoint(x: pivot.x - 18, y: pivot.y + 18), startRadius: 0,
                       endCenter: pivot, endRadius: 56, options: [])
ctx.restoreGState()
ctx.setFillColor(color(0x2C2C2E))
ctx.fillEllipse(in: CGRect(x: pivot.x - 16, y: pivot.y - 16, width: 32, height: 32))

// Liseré de lumière en haut de la tuile.
ctx.restoreGState()
ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 185, cornerHeight: 185, transform: nil))
ctx.setStrokeColor(color(0xFFFFFF, 0.10)); ctx.setLineWidth(3); ctx.strokePath()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Icône : \(out)")
