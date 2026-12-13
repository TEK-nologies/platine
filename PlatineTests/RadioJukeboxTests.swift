import XCTest
import AppKit
@testable import Platine

/// Logique du poste de radio et du juke-box, et rendus des cas limites (dans « renders »).
@MainActor
final class RadioJukeboxTests: XCTestCase {
    private let renders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("renders")

    func testNeedlePosition() {
        XCTAssertEqual(RadioSetView.needleX(0), RadioSetView.Layout.scaleStart)
        XCTAssertEqual(RadioSetView.needleX(1), RadioSetView.Layout.scaleEnd)
        XCTAssertEqual(RadioSetView.needleX(-2), RadioSetView.Layout.scaleStart)
        XCTAssertEqual(RadioSetView.fraction(atX: RadioSetView.needleX(0.37)), 0.37, accuracy: 0.0001)
        XCTAssertEqual(RadioSetView.fraction(atX: 1000), 1)
        XCTAssertEqual(RadioSetView.time(221), "3:41")
    }

    func testKnobRotation() {
        let c = CGPoint.zero
        // Du haut vers la droite : un quart de tour dans le sens des aiguilles.
        XCTAssertEqual(RadioSetView.clockwiseDelta(from: CGPoint(x: 0, y: 1), to: CGPoint(x: 1, y: 0), around: c),
                       .pi / 2, accuracy: 0.0001)
        // Pas de saut au passage de ±180°.
        XCTAssertEqual(RadioSetView.clockwiseDelta(from: CGPoint(x: -1, y: -0.01), to: CGPoint(x: -1, y: 0.01), around: c),
                       0.02, accuracy: 0.001)
    }

    func testSelectionCode() {
        XCTAssertTrue(JukeboxView.selection(for: "Nuit claire") == JukeboxView.selection(for: "Nuit claire"))
        for title in ["", "a", "Nuit claire", String(repeating: "é", count: 500), "🎵"] {
            let s = JukeboxView.selection(for: title)
            XCTAssertTrue((0..<8).contains(s.letter) && (0..<8).contains(s.number))
        }
    }

    func testEdgeCaseRenders() {
        guard FileManager.default.fileExists(atPath: renders.path) else { return }
        let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemTeal, .systemPink, .systemIndigo])?.draw(in: r, angle: -55)
            return true
        }
        let cases: [(String, DeckView.State)] = [
            ("vide", DeckView.State(finish: .walnut)),
            ("long", DeckView.State(title: "Une très très longue chanson qui n'en finit pas de raconter la même histoire (version intégrale remasterisée)",
                                    artist: "L'Orchestre symphonique des grands soirs", artwork: art, playing: false,
                                    progress: 1, position: 0, duration: 0, finish: .satin)),
            ("lecture", DeckView.State(title: "Nuit claire", artist: "Les Exemples", artwork: art, playing: true,
                                       progress: 0.72, position: 160, duration: 221, finish: .walnut)),
        ]
        for type: DeckView.Type in [RadioSetView.self, JukeboxView.self] {
            let size = type.design
            for (name, state) in cases {
                // Rendu à 2× pour juger les détails.
                let view = type.init(frame: NSRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2))
                let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width * 2, height: size.height * 2),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                view.update(state)
                view.layoutSubtreeIfNeeded()
                window.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(0.4))
                if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    let kind = type == RadioSetView.self ? "radio" : "jukebox"
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: renders.appendingPathComponent("\(kind)-cas-\(name).png"))
                }
                window.orderOut(nil)
                view.update(DeckView.State())
                window.contentView = nil
            }
        }
    }
}
