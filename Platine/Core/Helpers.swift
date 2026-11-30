import AppKit
import SwiftUI

// MARK: - Couleurs hexadécimales

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255,
                  alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}

extension Color {
    init(hex: String, fallback: Color = .accentColor) {
        if let ns = NSColor(hex: hex) { self.init(nsColor: ns) } else { self = fallback }
    }
}

/// Lie un ColorPicker SwiftUI à une chaîne hexadécimale des préférences.
func hexColorBinding(_ binding: Binding<String>) -> Binding<Color> {
    Binding<Color>(
        get: { Color(hex: binding.wrappedValue) },
        set: { binding.wrappedValue = NSColor($0).hexString }
    )
}

// MARK: - Écrans

extension NSScreen {
    /// Taille de l'encoche si l'écran en a une.
    var notchSize: CGSize? {
        guard safeAreaInsets.top > 0,
              let left = auxiliaryTopLeftArea,
              let right = auxiliaryTopRightArea else { return nil }
        return CGSize(width: frame.width - left.width - right.width, height: safeAreaInsets.top)
    }

    var menuBarHeight: CGFloat {
        let h = frame.maxY - visibleFrame.maxY
        return h > 0 ? h : 24
    }

    /// Écran choisi dans les réglages par son nom ("" = écran principal / celui avec l'encoche).
    static func named(_ name: String) -> NSScreen {
        if !name.isEmpty, let s = NSScreen.screens.first(where: { $0.localizedName == name }) { return s }
        if let notched = NSScreen.screens.first(where: { $0.notchSize != nil }) { return notched }
        return NSScreen.screens.first ?? NSScreen.main!
    }
}

// MARK: - Fichiers

enum AppFiles {
    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Platine", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func subdirectory(_ name: String) -> URL {
        let dir = supportDirectory.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

// MARK: - Temps

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds)
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// Fenêtre sans bordure, transparente, utilisée pour l'île, le bureau, le Beat Glow et l'écran verrouillé.
final class OverlayPanel: NSPanel {
    init(contentRect: NSRect, level: NSWindow.Level, clickThrough: Bool) {
        super.init(contentRect: contentRect,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        self.level = level
        ignoresMouseEvents = clickThrough
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
