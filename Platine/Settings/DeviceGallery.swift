import AppKit
import SwiftUI

/// Vignettes des appareils : chaque image est le vrai dessin de l'appareil, rendu hors écran une fois.
@MainActor
enum DeviceThumbnails {
    private static var cache: [String: NSImage] = [:]

    /// Pochette d'exemple, pour que les appareils n'apparaissent pas vides.
    static let sampleArtwork = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
        NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])?.draw(in: r, angle: -55)
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(ovalIn: NSRect(x: 170, y: 160, width: 70, height: 70)).fill()
        return true
    }

    static func image(_ style: DesktopStyle, finish: DeviceFinish) -> NSImage? {
        let key = "\(style.rawValue)-\(finish.rawValue)"
        if let found = cache[key] { return found }
        let view: NSView
        let size: CGSize
        if style == .turntable {
            size = CGSize(width: 460, height: 360)
            let t = TurntableView(frame: NSRect(origin: .zero, size: size))
            t.layoutSubtreeIfNeeded()
            t.update(artwork: sampleArtwork, playing: false, progress: 0.35, trackID: "vignette", rpm: 33.3, finish: finish)
            view = t
        } else if let type = style.deviceClass {
            size = type.design
            let deck = type.init(frame: NSRect(origin: .zero, size: size))
            deck.update(DeckView.State(title: "Nuit claire", artist: "Platine", artwork: sampleArtwork, playing: false,
                                       progress: 0.35, position: 74, duration: 212, finish: finish))
            view = deck
        } else {
            return nil
        }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        cache[key] = image
        return image
    }
}

struct DeviceGallery: View {
    @Binding var selection: DesktopStyle
    let finish: DeviceFinish

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 10)], spacing: 10) {
            ForEach(DesktopStyle.allCases) { style in
                Button { selection = style } label: { tile(style) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(style.label)
                    .accessibilityAddTraits(selection == style ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private func tile(_ style: DesktopStyle) -> some View {
        VStack(spacing: 6) {
            ZStack {
                if let image = DeviceThumbnails.image(style, finish: finish) {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(6)
                } else {
                    Image(systemName: symbol(style)).font(.system(size: 28, weight: .light)).foregroundStyle(.secondary)
                }
            }
            .frame(height: 100)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(selection == style ? Color.accentColor : .clear, lineWidth: 2.5))
            Text(style.label).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(selection == style ? .primary : .secondary)
        }
        .contentShape(Rectangle())
    }

    private func symbol(_ style: DesktopStyle) -> String {
        switch style {
        case .off: return "nosign"
        case .sleeve: return "square.stack"
        case .aura: return "sun.haze"
        case .scene: return "sparkles.tv"
        default: return "music.note"
        }
    }
}
