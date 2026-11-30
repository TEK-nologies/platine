// Image d'aperçu GitHub (1280×640) : swift tools/make-social.swift
import AppKit

let W: CGFloat = 1280, H: CGFloat = 640
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Fond sombre et halo orangé, comme l'étiquette du disque.
NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.055, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: W, height: H).fill()
let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [NSColor(calibratedRed: 0.95, green: 0.45, blue: 0.15, alpha: 0.30).cgColor,
                               NSColor(calibratedRed: 0.95, green: 0.45, blue: 0.15, alpha: 0).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 300, y: 250), startRadius: 0,
                       endCenter: CGPoint(x: 300, y: 250), endRadius: 520, options: [])

// L'île qui descend du haut, comme dans l'encoche.
let island = NSImage(contentsOfFile: "docs/ile-minuteur.png")!
let iw: CGFloat = 620, ih = iw * island.size.height / island.size.width
island.draw(in: NSRect(x: (W - iw) / 2, y: H - ih, width: iw, height: ih))

// Icône.
let icon = NSImage(contentsOfFile: "docs/icon.png")!
icon.draw(in: NSRect(x: 150, y: 110, width: 300, height: 300))

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, at p: CGPoint) {
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                .foregroundColor: color]
    NSAttributedString(string: s, attributes: attrs).draw(at: p)
}
text("Platine", size: 112, weight: .bold, color: .white, at: CGPoint(x: 500, y: 270))
text("Your music in the notch, on the desktop", size: 34, weight: .medium,
     color: NSColor(white: 0.85, alpha: 1), at: CGPoint(x: 506, y: 222))
text("and on the lock screen of your Mac.", size: 34, weight: .medium,
     color: NSColor(white: 0.85, alpha: 1), at: CGPoint(x: 506, y: 180))
text("Synced lyrics · Belt-drive turntable · Free & open source", size: 24, weight: .regular,
     color: NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.32, alpha: 1), at: CGPoint(x: 506, y: 126))

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "docs/social-preview.png"))
print("docs/social-preview.png")
