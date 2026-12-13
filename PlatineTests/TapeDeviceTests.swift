import XCTest
import AppKit
@testable import Platine

@MainActor
final class TapeDeviceTests: XCTestCase {
    func testPackRadiusKeepsTapeSurface() {
        let inner: CGFloat = 23, outer: CGFloat = 62
        for p in [0.0, 0.2, 0.5, 0.9, 1.0] {
            let a = TapeKit.packRadius(share: p, inner: inner, outer: outer)
            let b = TapeKit.packRadius(share: 1 - p, inner: inner, outer: outer)
            XCTAssertEqual(a * a + b * b, inner * inner + outer * outer, accuracy: 0.01)
        }
        XCTAssertEqual(TapeKit.packRadius(share: -1, inner: inner, outer: outer), inner, accuracy: 0.001)
        XCTAssertEqual(TapeKit.packRadius(share: 2, inner: inner, outer: outer), outer, accuracy: 0.001)
    }

    func testVUScale() {
        XCTAssertEqual(TapeKit.vuFraction(dB: 3), 1, accuracy: 0.001)
        XCTAssertEqual(TapeKit.vuFraction(dB: 0), 0.708, accuracy: 0.001)
        XCTAssertLessThan(TapeKit.vuFraction(dB: -20), 0.1)
        XCTAssertEqual(TapeKit.needleFraction(level: 0), 0)
        XCTAssertLessThanOrEqual(TapeKit.needleFraction(level: 5), 1)
        XCTAssertGreaterThan(TapeVUMeter.angle(fraction: 0), TapeVUMeter.angle(fraction: 1))
    }

    func testCounterWraps() {
        XCTAssertEqual(TapeKit.counterDigits(position: 84.9, zero: 0), [0, 8, 4])
        XCTAssertEqual(TapeKit.counterDigits(position: 84, zero: 84), [0, 0, 0])
        XCTAssertEqual(TapeKit.counterDigits(position: 10, zero: 11), [9, 9, 9])
        XCTAssertEqual(TapeKit.counterDigits(position: 1234, zero: 0), [2, 3, 4])
    }

    func testTangentTouchesBothCircles() {
        let c1 = CGPoint(x: 0, y: 100), c2 = CGPoint(x: -20, y: 0)
        let a = TapeKit.tangentNormal(c1, 80, c2, 10, towards: CGVector(dx: -1, dy: 0))
        let n = CGPoint(x: cos(a), y: sin(a))
        XCTAssertLessThan(n.x, 0)
        let p1 = CGPoint(x: c1.x + 80 * n.x, y: c1.y + 80 * n.y)
        let p2 = CGPoint(x: c2.x + 10 * n.x, y: c2.y + 10 * n.y)
        // La tangente est perpendiculaire aux deux rayons.
        XCTAssertEqual((p2.x - p1.x) * n.x + (p2.y - p1.y) * n.y, 0, accuracy: 0.001)
    }

    private func cassette(_ state: DeckView.State) -> (CassetteDeckView, () -> [DeckView.Action]) {
        let view = CassetteDeckView(frame: NSRect(origin: .zero, size: CassetteDeckView.design))
        var actions: [DeckView.Action] = []
        view.onAction = { actions.append($0) }
        view.readVolume = { 0.5 }
        view.writeVolume = { _ in }
        view.update(state)
        return (view, { actions })
    }

    func testCassetteKeys() {
        var state = DeckView.State(title: "A", playing: true, progress: 0.4, position: 40, duration: 100)
        let (view, actions) = cassette(state)
        XCTAssertTrue(view.isDown(.play))
        view.press(.pause)
        state.playing = false
        view.update(state)
        XCTAssertTrue(view.isDown(.play))
        XCTAssertTrue(view.isDown(.pause))
        view.press(.stop)
        view.release()
        XCTAssertFalse(view.isDown(.play))
        XCTAssertFalse(view.isDown(.pause))
        view.press(.eject)
        view.release()
        XCTAssertTrue(view.ejected)
        view.press(.play)
        XCTAssertFalse(view.ejected)
        view.press(.reset)
        XCTAssertEqual(view.counterValue, [0, 0, 0])
        XCTAssertEqual(actions(), [.playPause, .playPause])
    }

    func testCassetteControlsInsideAndApart() {
        let (view, _) = cassette(DeckView.State())
        let all = view.controls.filter { $0.0 != .door }
        for (i, a) in all.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: CassetteDeckView.design).contains(a.1), "\(a.0)")
            for b in all.dropFirst(i + 1) { XCTAssertFalse(a.1.intersects(b.1), "\(a.0) \(b.0)") }
        }
    }

    private func reel(_ state: DeckView.State) -> (ReelRecorderView, () -> [DeckView.Action]) {
        let view = ReelRecorderView(frame: NSRect(origin: .zero, size: ReelRecorderView.design))
        var actions: [DeckView.Action] = []
        view.onAction = { actions.append($0) }
        view.update(state)
        return (view, { actions })
    }

    func testReelTransport() {
        var state = DeckView.State(title: "A", playing: true, progress: 0.4, position: 40, duration: 100)
        let (view, actions) = reel(state)
        XCTAssertTrue(view.pinchEngaged)
        view.press(.stop)
        view.release()
        state.playing = false
        view.update(state)
        XCTAssertFalse(view.pinchEngaged)
        XCTAssertFalse(view.isDown(.play))
        view.press(.play)
        state.playing = true
        view.update(state)
        XCTAssertTrue(view.pinchEngaged)
        XCTAssertEqual(actions(), [.playPause, .playPause])
    }

    func testReelDragWinds() {
        let (view, actions) = reel(DeckView.State(title: "A", playing: false, progress: 0.5, position: 60, duration: 120))
        let c = ReelRecorderView.reelCenters[0]
        XCTAssertTrue(view.beginDrag(at: CGPoint(x: c.x + 80, y: c.y)))
        // Un quart de tour dans le sens direct : on avance.
        view.drag(to: CGPoint(x: c.x, y: c.y + 80))
        XCTAssertEqual(view.scrub ?? 0, 0.5 + 0.25 * ReelRecorderView.secondsPerTurn / 120, accuracy: 0.001)
        view.endDrag(at: CGPoint(x: c.x, y: c.y + 80))
        guard case .seek(let f) = actions().last else { return XCTFail("pas de saut") }
        XCTAssertEqual(f, 0.525, accuracy: 0.001)
    }

    func testReelTapeStaysOnDeck() {
        let deck = CGRect(origin: .zero, size: ReelRecorderView.design)
        for p in [0.0, 0.3, 0.7, 1.0] {
            for tensioned in [true, false] {
                let path = ReelRecorderView.tapePath(
                    leftRadius: TapeKit.packRadius(share: 1 - p, inner: ReelRecorderView.hubRadius, outer: ReelRecorderView.packRadius),
                    rightRadius: TapeKit.packRadius(share: p, inner: ReelRecorderView.hubRadius, outer: ReelRecorderView.packRadius),
                    leftArm: ReelRecorderView.armAngle(side: 0, tensioned: tensioned),
                    rightArm: ReelRecorderView.armAngle(side: 1, tensioned: tensioned))
                XCTAssertTrue(deck.insetBy(dx: 12, dy: 12).contains(path.boundingBoxOfPath), "\(p) \(path.boundingBoxOfPath)")
            }
        }
    }
}
