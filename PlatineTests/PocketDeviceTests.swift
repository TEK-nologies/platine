import XCTest
import AppKit
@testable import Platine

/// Appareils de poche (molette, MiniDisc, clé) : calculs, gestes et rendus agrandis.
@MainActor
final class PocketDeviceTests: XCTestCase {
    private let renders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("renders")

    private func artwork() -> NSImage {
        NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemOrange, .systemPurple, .systemIndigo])?.draw(in: r, angle: -55)
            ("NUIT CLAIRE" as NSString).draw(at: NSPoint(x: 40, y: 50), withAttributes: [
                .font: NSFont.systemFont(ofSize: 34, weight: .black), .foregroundColor: NSColor.white])
            return true
        }
    }

    private func state(_ finish: DeviceFinish = .satin, title: String = "Nuit claire", playing: Bool = false,
                       duration: Double = 221, art: Bool = true) -> DeckView.State {
        DeckView.State(title: title, artist: title.isEmpty ? "" : "Les Exemples", artwork: art ? artwork() : nil,
                       playing: playing, progress: duration > 0 ? 84 / duration : 0, position: duration > 0 ? 84 : 0,
                       duration: duration, finish: finish)
    }

    private func make(_ type: DeckView.Type, _ s: DeckView.State, zoom: CGFloat = 1) -> (DeckView, NSWindow) {
        let size = CGSize(width: type.design.width * zoom, height: type.design.height * zoom)
        let view = type.init(frame: NSRect(origin: .zero, size: size))
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -30000, y: -30000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.update(s)
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    private func snap(_ view: DeckView, _ name: String) {
        guard FileManager.default.fileExists(atPath: renders.path) else { return }
        view.window?.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: renders.appendingPathComponent("\(name).png"))
        }
        view.window?.orderOut(nil)
    }

    func testAngleDeltaWraps() {
        XCTAssertEqual(PocketKit.angleDelta(from: 3.0, to: -3.0), 2 * .pi - 6, accuracy: 1e-9)
        XCTAssertEqual(PocketKit.angleDelta(from: -3.0, to: 3.0), 6 - 2 * .pi, accuracy: 1e-9)
        XCTAssertEqual(PocketKit.angleDelta(from: 0.2, to: 0.5), 0.3, accuracy: 1e-9)
        XCTAssertEqual(PocketKit.position(10, adding: -30, duration: 200), 0)
        XCTAssertEqual(PocketKit.position(190, adding: 30, duration: 200), 200)
        XCTAssertEqual(PocketKit.position(10, adding: 30, duration: 0), 0)
        XCTAssertEqual(PocketKit.time(84), "1:24")
        XCTAssertEqual(PocketKit.time(3725), "1:02:05")
    }

    private func wheelPoint(_ degrees: CGFloat, _ radius: CGFloat = 50) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: WheelPlayerView.wheelCenter.x + cos(a) * radius, y: WheelPlayerView.wheelCenter.y + sin(a) * radius)
    }

    func testWheelGestures() {
        let (v, _) = make(WheelPlayerView.self, state())
        let wheel = v as! WheelPlayerView
        var actions: [DeckView.Action] = []
        wheel.onAction = { actions.append($0) }
        func click(_ p: CGPoint) { wheel.press(at: p); wheel.release(at: p) }

        // Quart de tour horaire : 15 secondes de plus, envoyé au lâcher seulement.
        wheel.press(at: wheelPoint(90))
        for d in stride(from: CGFloat(90), through: 0, by: -5) { wheel.turn(to: wheelPoint(d)) }
        XCTAssertTrue(actions.isEmpty)
        XCTAssertEqual(wheel.scrubPosition ?? 0, 99, accuracy: 0.2)
        wheel.release(at: wheelPoint(0))
        XCTAssertEqual(actions.count, 1)
        if case .seek(let f) = actions.first { XCTAssertEqual(f, 99 / 221, accuracy: 0.002) } else { XCTFail("seek attendu") }

        actions = []
        click(wheelPoint(0)); click(wheelPoint(180)); click(wheelPoint(270))
        XCTAssertEqual(actions, [.next, .previous, .playPause])

        click(WheelPlayerView.wheelCenter)
        XCTAssertEqual(wheel.screen, .cover)
        click(wheelPoint(90))
        XCTAssertTrue(wheel.menuOpen)
        _ = wheel.scroll(by: -1, at: WheelPlayerView.wheelCenter)
        XCTAssertEqual(wheel.menuIndex, 2)
        click(WheelPlayerView.wheelCenter)
        XCTAssertEqual(wheel.screen, .details)

        // Verrou : plus rien ne répond.
        actions = []
        click(CGPoint(x: 183, y: 424))
        XCTAssertTrue(wheel.locked)
        click(wheelPoint(0)); click(WheelPlayerView.wheelCenter)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertEqual(wheel.screen, .details)
    }

    func testStickAndMiniDisc() {
        let (s, _) = make(StickPlayerView.self, state())
        let stick = s as! StickPlayerView
        var actions: [DeckView.Action] = []
        stick.onAction = { actions.append($0) }
        let c = StickPlayerView.padCentre
        for p in [c, CGPoint(x: c.x - 34, y: c.y), CGPoint(x: c.x + 34, y: c.y), CGPoint(x: c.x, y: c.y - 34)] { stick.push(at: p) }
        XCTAssertEqual(actions, [.playPause, .previous, .next, .seek(0)])
        stick.push(at: CGPoint(x: c.x, y: c.y + 34))
        XCTAssertEqual(stick.page, .spectrum)

        let (m, _) = make(MiniDiscView.self, state())
        let md = m as! MiniDiscView
        actions = []
        md.onAction = { actions.append($0) }
        // Molette poussée de 50 points vers le haut : 30 secondes de plus, envoyées au lâcher.
        let jog = CGPoint(x: MiniDiscView.jogRect.midX, y: 150)
        md.push(at: jog)
        md.slide(to: CGPoint(x: jog.x, y: 200))
        XCTAssertTrue(actions.isEmpty)
        md.release()
        if case .seek(let f) = actions.first { XCTAssertEqual(f, 114 / 221, accuracy: 0.002) } else { XCTFail("seek attendu") }
        actions = []
        md.push(at: jog); md.release()
        XCTAssertEqual(actions, [.playPause])
        for (_, rect) in md.buttons {
            XCTAssertNotNil(md.key(at: CGPoint(x: rect.midX, y: rect.midY)))
        }
    }

    func testDotDisplay() {
        XCTAssertEqual(PocketDots.width("AB"), 11)
        XCTAssertEqual(PocketDots.columns("é"), PocketDots.columns("E"))
        XCTAssertEqual(PocketDots.columns("\u{1F3B5}"), PocketDots.columns("?"))
        XCTAssertEqual(PocketDots.scrollOffset(step: 500, textWidth: 40, viewWidth: 96), 0)
        XCTAssertEqual(PocketDots.scrollOffset(step: 10, textWidth: 200, viewWidth: 96), 0)
        XCTAssertEqual(PocketDots.scrollOffset(step: 40, textWidth: 200, viewWidth: 96), 10)
        XCTAssertEqual(PocketDots.scrollOffset(step: 248 + 5, textWidth: 200, viewWidth: 96), 0)
    }

    func testPocketRenders() {
        let types: [(DeckView.Type, String)] = [(WheelPlayerView.self, "wheel"), (MiniDiscView.self, "minidisc"),
                                                (StickPlayerView.self, "stick")]
        let long = "La très longue chanson des matins qui n'en finissent jamais (version remasterisée 2011)"
        for (type, name) in types {
            for finish in DeviceFinish.allCases {
                let (v, _) = make(type, state(finish), zoom: 2)
                snap(v, "zoom-\(name)-\(finish.rawValue)")
            }
            let (empty, _) = make(type, state(.satin, title: "", duration: 0, art: false), zoom: 2)
            snap(empty, "zoom-\(name)-vide")
            let (l, _) = make(type, state(.walnut, title: long, art: false), zoom: 2)
            snap(l, "zoom-\(name)-long")
        }
        for (type, name) in types {
            let (v, _) = make(type, state(.satin, title: long, playing: true), zoom: 2)
            RunLoop.main.run(until: Date().addingTimeInterval(3.2))
            snap(v, "zoom-\(name)-lecture")
        }
        for (finish, presses) in [(DeviceFinish.satin, 1), (.aluminium, 2)] {
            let (p, _) = make(StickPlayerView.self, state(finish, playing: true), zoom: 2)
            for _ in 0..<presses { (p as! StickPlayerView).push(at: CGPoint(x: StickPlayerView.padCentre.x, y: 141)) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            snap(p, "zoom-stick-vue\(presses)")
        }
        let (md, _) = make(MiniDiscView.self, state(.aluminium), zoom: 2)
        (md as! MiniDiscView).push(at: CGPoint(x: 272, y: 54))
        XCTAssertTrue((md as! MiniDiscView).ejected)
        snap(md, "zoom-minidisc-ouvert")
        let (key, _) = make(StickPlayerView.self, state(.ivory), zoom: 2)
        (key as! StickPlayerView).push(at: CGPoint(x: 40, y: 107))
        XCTAssertTrue((key as! StickPlayerView).capOff)
        snap(key, "zoom-stick-ouvert")
        for (finish, clicks) in [(DeviceFinish.ivory, 1), (.satin, 2)] {
            let (v, _) = make(WheelPlayerView.self, state(finish), zoom: 2)
            let w = v as! WheelPlayerView
            for _ in 0..<clicks { w.press(at: WheelPlayerView.wheelCenter); w.release(at: WheelPlayerView.wheelCenter) }
            snap(w, "zoom-wheel-vue\(clicks)")
        }
        let (v, _) = make(WheelPlayerView.self, state(.aluminium), zoom: 2)
        let w = v as! WheelPlayerView
        w.press(at: wheelPoint(90)); w.release(at: wheelPoint(90))
        snap(w, "zoom-wheel-menu")
    }
}
