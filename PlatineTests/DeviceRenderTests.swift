import XCTest
import AppKit
@testable import Platine

/// Construit chaque appareil hors écran et vérifie sa géométrie.
/// Si un dossier « renders » existe à la racine du projet, les images y sont écrites (contrôle visuel).
@MainActor
final class DeviceRenderTests: XCTestCase {
    private let renders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("renders")

    private static let artwork: NSImage = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
        NSGradient(colors: [.systemOrange, .systemPurple, .systemIndigo])?.draw(in: r, angle: -55)
        ("NUIT CLAIRE" as NSString).draw(at: NSPoint(x: 40, y: 50), withAttributes: [
            .font: NSFont.systemFont(ofSize: 34, weight: .black), .foregroundColor: NSColor.white])
        return true
    }

    func testEveryDevice() {
        let write = FileManager.default.fileExists(atPath: renders.path)
        for style in DesktopStyle.allCases {
            guard let type = style.deviceClass else { continue }
            for finish in write ? DeviceFinish.allCases : [.walnut] {
                let size = type.design
                let view = type.init(frame: NSRect(origin: .zero, size: size))
                let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                view.update(DeckView.State(title: "Nuit claire", artist: "Les Exemples", artwork: Self.artwork,
                                           playing: false, progress: 0.38, position: 84, duration: 221, finish: finish))
                view.layoutSubtreeIfNeeded()
                for (_, rect) in view.buttons {
                    XCTAssertTrue(CGRect(origin: .zero, size: size).contains(rect), "\(style) : bouton hors de l'appareil")
                }
                if write {
                    window.orderFrontRegardless()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                    if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?
                            .write(to: renders.appendingPathComponent("\(style.rawValue)-\(finish.rawValue).png"))
                    }
                    window.orderOut(nil)
                }
                window.contentView = nil
            }
        }
    }
}
