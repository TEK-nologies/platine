import XCTest
import AppKit
@testable import Platine

/// Lecteurs de disques : compteur de pistes, défilement du LCD, arrêt, couvercle, verrou HOLD.
/// Écrit aussi des images de contrôle dans « renders » si le dossier existe.
@MainActor
final class CDDeviceTests: XCTestCase {
    func testTrackCounter() {
        var c = DiscTrackCounter()
        XCTAssertEqual(c.observe(title: "", artist: "", now: 0), 0)
        XCTAssertEqual(c.observe(title: "A", artist: "x", now: 0), 1)
        XCTAssertEqual(c.observe(title: "A", artist: "x", now: 1), 1)
        XCTAssertEqual(c.observe(title: "B", artist: "x", now: 2), 2)
        c.pressedPrevious(now: 3)
        XCTAssertEqual(c.observe(title: "A", artist: "x", now: 4), 1)
        // « Précédent » qui relance seulement le morceau : l'effet expire.
        c.pressedPrevious(now: 5)
        XCTAssertEqual(c.observe(title: "C", artist: "x", now: 60), 2)
    }

    func testMarqueeAndTime() {
        XCTAssertEqual(DiscKit.marquee("COURT", width: 10, step: 40), "COURT")
        XCTAssertEqual(DiscKit.marquee("ABCDEFGH", width: 4, step: 0), "ABCD")
        XCTAssertEqual(DiscKit.marquee("ABCDEFGH", width: 4, step: 8), "CDEF")
        XCTAssertEqual(DiscKit.timeString(84), " 1:24")
        XCTAssertEqual(DiscKit.timeString(.infinity), " 0:00")
        XCTAssertEqual(DiscKit.timeString(100_000), "99:59")
    }

    private func make<T: DeckView>(_ type: T.Type, finish: DeviceFinish = .walnut, title: String = "Nuit claire",
                                   artist: String = "Les Exemples", art: Bool = true, playing: Bool = false,
                                   duration: Double = 221, zoom: CGFloat = 2) -> (T, NSWindow) {
        let size = CGSize(width: type.design.width * zoom, height: type.design.height * zoom)
        let view = type.init(frame: NSRect(origin: .zero, size: size))
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        let artwork = art ? NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemOrange, .systemPurple, .systemIndigo])?.draw(in: r, angle: -55)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: 180, y: 180, width: 60, height: 60)).fill()
            ("NUIT CLAIRE" as NSString).draw(at: NSPoint(x: 62, y: 62), withAttributes: [
                .font: NSFont.systemFont(ofSize: 28, weight: .black), .foregroundColor: NSColor.white])
            return true
        } : nil
        view.update(DeckView.State(title: title, artist: artist, artwork: artwork, playing: playing,
                                   progress: duration > 0 ? 0.38 : 0, position: title.isEmpty ? 0 : 84,
                                   duration: duration, finish: finish))
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    private func save(_ view: NSView, _ window: NSWindow, _ name: String) {
        let renders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("renders")
        guard FileManager.default.fileExists(atPath: renders.path) else { return }
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: renders.appendingPathComponent(name + ".png"))
        }
        window.orderOut(nil)
    }

    func testStopAndOpenPauseThePlayback() {
        let (view, window) = make(CDPlayerView.self, playing: true, zoom: 1)
        var actions: [DeckView.Action] = []
        view.onAction = { actions.append($0) }
        view.pressStop()
        XCTAssertEqual(actions, [.playPause, .seek(0)])
        actions = []
        view.pressOpen()
        XCTAssertTrue(view.lidOpen)
        XCTAssertEqual(actions, [.playPause])
        view.flipDisc(animated: false)
        XCTAssertTrue(view.discFlipped)
        view.pressOpen()
        XCTAssertFalse(view.lidOpen)
        XCTAssertFalse(view.discFlipped, "le disque est remis à l'endroit quand on referme")
        window.contentView = nil
    }

    func testHoldBlocksTheLever() {
        let (view, window) = make(PortableCDView.self, zoom: 1)
        var actions: [DeckView.Action] = []
        view.onAction = { actions.append($0) }
        view.toggleHold()
        for a in [DeckView.Action.previous, .playPause, .next] { view.pressLever(a) }
        XCTAssertEqual(actions, [])
        view.toggleHold()
        view.pressLever(.next)
        XCTAssertEqual(actions, [.next])
        window.contentView = nil
    }

    func testControlStates() {
        for finish in DeviceFinish.allCases {
            let (cd, w1) = make(CDPlayerView.self, finish: finish)
            cd.setLid(open: true, animated: false)
            save(cd, w1, "etat-cd-ouvert-\(finish.rawValue)")
            let (p, w2) = make(PortableCDView.self, finish: finish)
            p.setLid(open: true, animated: false)
            save(p, w2, "etat-portableCD-ouvert-\(finish.rawValue)")
        }
        let (flip, w3) = make(CDPlayerView.self, finish: .satin)
        flip.setLid(open: true, animated: false)
        flip.flipDisc(animated: false)
        save(flip, w3, "etat-cd-retourne")
        let (held, w4) = make(PortableCDView.self, finish: .ivory)
        held.toggleHold()
        save(held, w4, "etat-portableCD-hold")
        let long = "Une très longue chanson au titre interminable qui ne tient sur aucun afficheur"
        for (name, title, art, duration) in [("vide", "", false, 0.0), ("long", long, false, 0.0)] {
            let (a, wa) = make(CDPlayerView.self, finish: .aluminium, title: title, artist: title.isEmpty ? "" : "Les Exemples",
                               art: art, duration: duration)
            save(a, wa, "etat-cd-\(name)")
            let (b, wb) = make(PortableCDView.self, finish: .aluminium, title: title,
                               artist: title.isEmpty ? "" : "Les Exemples", art: art, duration: duration)
            save(b, wb, "etat-portableCD-\(name)")
        }
        for finish in DeviceFinish.allCases {
            let (cd, w) = make(CDPlayerView.self, finish: finish, playing: false)
            save(cd, w, "grand-cd-\(finish.rawValue)")
            let (p, w2) = make(PortableCDView.self, finish: finish)
            save(p, w2, "grand-portableCD-\(finish.rawValue)")
        }
    }
}
