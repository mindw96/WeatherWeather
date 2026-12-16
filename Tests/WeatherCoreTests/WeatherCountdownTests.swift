import XCTest
import WeatherCore

final class WeatherCountdownTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 700_000_000)

    func projected(_ seconds: Int, paused: Bool = true, hide: Double? = 1800,
                   manual: Double? = 2400) -> WeatherCountdown? {
        WeatherCountdown(paused: paused, pauseUntil: hide.map(start.addingTimeInterval),
                         manualUntil: manual.map(start.addingTimeInterval), mode: .rain,
                         now: start.addingTimeInterval(TimeInterval(seconds)))
    }

    func testPauseWinsWithoutExtendingManualOverride() {
        XCTAssertEqual(projected(600)?.kind, .hidden)
        XCTAssertEqual(projected(600)?.end, start.addingTimeInterval(1800))
        XCTAssertEqual(projected(1200, paused: false)?.end, start.addingTimeInterval(2400))
        XCTAssertEqual(projected(1800)?.kind, .manual(.rain))
        XCTAssertNil(projected(2400))
    }

    func testIndefinitePauseShowsNoTimer() {
        XCTAssertNil(projected(30, hide: nil))
        XCTAssertEqual(projected(30, paused: false, hide: nil)?.kind, .manual(.rain))
    }

    func testSameDeadlineTransitionsToIdle() {
        XCTAssertNil(projected(1800, manual: 1800))
        XCTAssertNil(projected(1801, manual: 1799))
    }

    func testNoTimerForOrdinaryWeather() {
        XCTAssertNil(projected(0, paused: false, hide: nil, manual: nil))
        XCTAssertNil(projected(0, paused: false, manual: nil))
        XCTAssertEqual(projected(0, manual: nil)?.kind, .hidden)
    }
}
