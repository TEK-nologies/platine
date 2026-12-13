import XCTest
import AppKit
@testable import Platine

/// Platine vinyle : géométrie du bras et rendus des quatre finitions (bras au repos et en lecture).
/// Comme DeviceRenderTests, les images sont écrites dans « renders » si le dossier existe (ici à 2×).
@MainActor
final class TurntableRenderTests: XCTestCase {
    private let renders = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("renders")

    private static let artwork: NSImage = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
        NSGradient(colors: [.systemOrange, .systemPurple, .systemIndigo])?.draw(in: r, angle: -55)
        ("NUIT CLAIRE" as NSString).draw(at: NSPoint(x: 40, y: 50), withAttributes: [
            .font: NSFont.systemFont(ofSize: 34, weight: .black), .foregroundColor: NSColor.white])
        return true
    }

    func testStylusTravelsFromRimToLabel() {
        let c = TurntableView.platterCenter
        func radius(_ angle: CGFloat) -> CGFloat {
            let p = TurntableView.stylus(angle: angle)
            return hypot(p.x - c.x, p.y - c.y)
        }
        XCTAssertEqual(radius(TurntableView.leadInAngle), TurntableView.recordRadius * 0.955, accuracy: 0.01)
        XCTAssertEqual(radius(TurntableView.endAngle), TurntableView.recordRadius * 0.41, accuracy: 0.01)
        XCTAssertGreaterThan(TurntableView.endAngle, TurntableView.leadInAngle)
        // Au repos, la pointe est hors du plateau et reste sur le socle.
        XCTAssertGreaterThan(radius(0), TurntableView.platterRadius + 20)
        XCTAssertGreaterThanOrEqual(TurntableView.stylus(angle: 0).y, 30)
        XCTAssertEqual(TurntableView.armPath.last, CGPoint(x: 0, y: -TurntableView.armLength))
    }

    func testArmRestIsUnderTheArm() {
        let rest = TurntableView.restPoint
        let local = CGPoint(x: rest.x - TurntableView.armPivot.x, y: rest.y - TurntableView.armPivot.y)
        let path = TurntableView.armPath
        let gap = zip(path, path.dropFirst()).map { a, b -> CGFloat in
            let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
            let t = max(0, min(1, ((local.x - a.x) * ab.x + (local.y - a.y) * ab.y) / (ab.x * ab.x + ab.y * ab.y)))
            return hypot(local.x - a.x - t * ab.x, local.y - a.y - t * ab.y)
        }.min() ?? .infinity
        XCTAssertLessThan(gap, 0.3)
    }

    private func makeView(scale: CGFloat) -> (TurntableView, NSWindow) {
        let size = NSSize(width: 460 * scale, height: 360 * scale)
        let view = TurntableView(frame: NSRect(origin: .zero, size: size))
        let window = NSWindow(contentRect: NSRect(x: -30000, y: -30000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    private func write(_ view: NSView, _ name: String) {
        guard FileManager.default.fileExists(atPath: renders.path),
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: renders.appendingPathComponent(name + ".png"))
    }

    private func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func testRenderEveryFinish() {
        for finish in DeviceFinish.allCases {
            let (view, window) = makeView(scale: 2)
            view.currentPosition = { 84 }
            view.duration = { 221 }
            view.update(artwork: Self.artwork, playing: false, progress: 0.38, trackID: "a", rpm: 33.3, finish: finish)
            view.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.armAngle, 0)
            wait(0.2)
            write(view, "platine-\(finish.rawValue)-repos")
            view.update(artwork: Self.artwork, playing: true, progress: 0.38, trackID: "a", rpm: 33.3, finish: finish)
            wait(3)
            XCTAssertFalse(view.armLifted)
            XCTAssertEqual(view.armAngle, TurntableView.leadInAngle
                           + (TurntableView.endAngle - TurntableView.leadInAngle) * 0.38, accuracy: 0.01)
            write(view, "platine-\(finish.rawValue)-lecture")
            window.contentView = nil
        }
    }

    /// Aucun morceau : couvre-plateau nu ; 45 tours et taille réelle : la touche suit.
    func testRenderWithoutRecordAndAtNativeSize() {
        let (empty, w1) = makeView(scale: 2)
        empty.update(artwork: nil, playing: false, progress: 0, trackID: nil, rpm: 33.3, finish: .walnut)
        wait(0.2)
        write(empty, "platine-walnut-vide")
        w1.contentView = nil

        let (small, w2) = makeView(scale: 1)
        small.update(artwork: nil, playing: true, progress: 0, trackID: "b", rpm: 45, finish: .satin)
        wait(2.5)
        write(small, "platine-satin-45-taille-reelle")
        w2.contentView = nil
    }

    /// Les gestes, avec de vrais événements souris adressés à la vue (fenêtre hors écran).
    func testGestures() throws {
        let (view, window) = makeView(scale: 1)
        var playPause = 0, rpm: [Double] = [], seeks: [Double] = []
        view.onPlayPause = { playPause += 1 }
        view.onSetRPM = { rpm.append($0) }
        view.onSeek = { seeks.append($0) }
        view.currentPosition = { 100 }
        view.duration = { 200 }
        view.update(artwork: nil, playing: false, progress: 0, trackID: "a", rpm: 33.3)

        func send(_ type: NSEvent.EventType, _ p: CGPoint) throws {
            let e = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: 0,
                                                     windowNumber: window.windowNumber, context: nil,
                                                     eventNumber: 0, clickCount: 1, pressure: 1))
            switch type {
            case .leftMouseDown: view.mouseDown(with: e)
            case .leftMouseDragged: view.mouseDragged(with: e)
            default: view.mouseUp(with: e)
            }
        }
        func click(_ p: CGPoint) throws { try send(.leftMouseDown, p); try send(.leftMouseUp, p) }
        func drag(_ path: [CGPoint]) throws {
            try send(.leftMouseDown, path[0])
            for p in path.dropFirst() { try send(.leftMouseDragged, p) }
            try send(.leftMouseUp, path[path.count - 1])
        }

        try click(TurntableView.startCenter)
        try click(TurntableView.cueCenter)
        XCTAssertEqual(playPause, 2)
        try click(TurntableView.speedCenters[0])
        try click(TurntableView.speedCenters[1])
        XCTAssertEqual(rpm, [33.3, 45])

        // Bras posé à mi-disque : aller à la moitié du morceau et lancer la lecture.
        let mid = (TurntableView.leadInAngle + TurntableView.endAngle) / 2
        try drag([TurntableView.stylus(angle: 0), TurntableView.stylus(angle: mid)])
        XCTAssertEqual(try XCTUnwrap(seeks.last), 100, accuracy: 1)
        XCTAssertEqual(playPause, 3)
        XCTAssertEqual(view.armAngle, mid, accuracy: 0.01)

        // Bras reposé sur son support pendant la lecture : pause.
        view.update(artwork: nil, playing: true, progress: 0.5, trackID: "a", rpm: 33.3)
        wait(2)
        try drag([TurntableView.stylus(angle: view.armAngle), TurntableView.stylus(angle: 0)])
        XCTAssertEqual(view.armAngle, 0, accuracy: 0.001)
        XCTAssertEqual(playPause, 4)

        // Un quart de tour à la main dans le sens horaire : on avance d'un quart de la durée d'un tour.
        let c = TurntableView.platterCenter
        let turn = (0...9).map { i -> CGPoint in
            let a = .pi - CGFloat(i) * .pi / 18
            return CGPoint(x: c.x + 90 * cos(a), y: c.y + 90 * sin(a))
        }
        try drag(turn)
        XCTAssertEqual(try XCTUnwrap(seeks.last), 100 + 60 / 33.3 / 4, accuracy: 0.05)
        window.contentView = nil
    }
}
