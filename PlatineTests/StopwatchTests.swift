import XCTest
@testable import Platine

@MainActor
final class StopwatchTests: XCTestCase {
    func testFormat() {
        XCTAssertEqual(StopwatchStore.format(0), "00:00,00")
        XCTAssertEqual(StopwatchStore.format(61.239), "01:01,23")
        XCTAssertEqual(StopwatchStore.format(599.999), "09:59,99")
    }

    func testStartPauseLapReset() {
        let w = StopwatchStore()
        XCTAssertFalse(w.isActive)
        w.toggle()
        XCTAssertTrue(w.isRunning)
        w.lap()
        XCTAssertEqual(w.laps.count, 1)
        w.toggle()
        XCTAssertFalse(w.isRunning)
        XCTAssertTrue(w.isActive, "en pause, le temps reste affiché")
        let frozen = w.elapsed()
        XCTAssertEqual(w.elapsed(at: Date().addingTimeInterval(5)), frozen, accuracy: 0.001)
        w.lap()
        XCTAssertEqual(w.laps.count, 1, "pas de tour en pause")
        w.reset()
        XCTAssertFalse(w.isActive)
        XCTAssertTrue(w.laps.isEmpty)
    }

    func testEveryIslandTabHasALabel() {
        for tab in IslandTab.allCases { XCTAssertFalse(tab.title.isEmpty) }
    }
}
