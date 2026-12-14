import AppKit
import ImageIO

/// Décors calculés avec Blender (scripts dans `tools/plates`), livrés avec l'app : vraies matières,
/// reflets et ombres que le dessin par code ne sait pas rendre.
enum Plates {
    private static var cache: [String: CGImage] = [:]

    static func image(_ name: String) -> CGImage? {
        if let c = cache[name] { return c }
        guard let url = Bundle.main.url(forResource: name, withExtension: "heic"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        cache[name] = image
        return image
    }
}
