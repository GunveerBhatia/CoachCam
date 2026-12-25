import XCTest
@testable import CoachCam

final class ShotTimingTests: XCTestCase {
    func testShutterDelayUsesPhotoTimestamp() {
        var t = ShotTiming(number: 1, tap: 100.0)
        t.shutterFired = 100.040
        t.frameTime = 100.012
        XCTAssertEqual(t.shutterDelayMs, 12)
        XCTAssertTrue(t.shutterDelayIsReal)
    }

    func testZeroShutterLagCanBeNegative() {
        var t = ShotTiming(number: 1, tap: 100.0)
        t.frameTime = 99.98
        XCTAssertEqual(t.shutterDelayMs, -20)
    }

    func testFallsBackToShutterCallbackWhenTimestampIsUnusable() {
        var t = ShotTiming(number: 1, tap: 100.0)
        t.shutterFired = 100.050
        t.frameTime = 5_000          // Different clock: ignored.
        XCTAssertEqual(t.shutterDelayMs, 50)
        XCTAssertFalse(t.shutterDelayIsReal)
    }

    func testSummaryMentionsEveryStep() {
        var t = ShotTiming(number: 3, tap: 10)
        t.shutterFired = 10.035; t.frameTime = 10.010; t.photoReady = 10.29; t.fileWritten = 10.305; t.savedToPhotos = 10.52
        t.zeroShutterLag = true; t.lens = "Main"
        let s = t.summary
        XCTAssertTrue(s.contains("Shot 3"))
        XCTAssertTrue(s.contains("shutter delay 10 ms"))
        XCTAssertTrue(s.contains("Photos 520"))
        XCTAssertTrue(s.contains("ZSL on"))
    }

    func testMedian() {
        XCTAssertNil(TimingStats.median([]))
        XCTAssertEqual(TimingStats.median([5]), 5)
        XCTAssertEqual(TimingStats.median([30, 10, 500]), 30)
        XCTAssertEqual(TimingStats.median([10, 20, 30, 40]), 25)
    }
}
