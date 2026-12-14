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

extension DeviceFinish {
    /// Nom de la teinte sur l'appareil choisi : les appareils calculés avec Blender ont leurs propres matières.
    func label(for style: DesktopStyle) -> String {
        let names: [String]   // dans l'ordre : satin, noyer, aluminium, ivoire
        switch style {
        case .cassette: names = [String(localized: "Plastique fumé"), String(localized: "Plastique orange"),
                                 String(localized: "Plastique bleu"), String(localized: "Cristal")]
        case .turntable: names = [String(localized: "Acrylique fumé"), String(localized: "Acrylique ambre"),
                                  String(localized: "Acrylique transparent"), String(localized: "Acrylique givré")]
        case .radio: names = [String(localized: "Bakélite noire"), String(localized: "Bakélite écaille"),
                              String(localized: "Bakélite jade"), String(localized: "Bakélite crème")]
        default: return label
        }
        return names[Self.allCases.firstIndex(of: self) ?? 0]
    }
}
