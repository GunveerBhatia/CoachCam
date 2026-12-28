import XCTest
@testable import CoachCam

final class SubjectStabilizerTests: XCTestCase {
    private let person = candidate(.person, x: 0.35, y: 0.2, w: 0.3, h: 0.6)

    func testOneFrameFlukeNeverBecomesASubject() {
        var s = SubjectStabilizer()
        XCTAssertTrue(s.update(frame(0, [person])).isEmpty)
        for i in 1...10 {
            XCTAssertTrue(s.update(frame(Double(i) * 0.125, [])).isEmpty, "frame \(i)")
        }
    }

    func testSteadyDetectionBecomesStableAfterFiveFrames() {
        var s = SubjectStabilizer()
        for i in 0..<4 { XCTAssertTrue(s.update(frame(Double(i) * 0.125, [person])).isEmpty) }
        let result = s.update(frame(0.5, [person]))
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.kind, .person)
    }

    func testFlickeringDetectionDoesNotFlipTheResult() {
        var s = SubjectStabilizer()
        for i in 0..<8 { _ = s.update(frame(Double(i) * 0.125, [person])) }
        let id = s.update(frame(1.0, [person])).first?.id
        XCTAssertNotNil(id)
        // Detector misses every other frame: the subject must stay, with the same id.
        for i in 0..<16 {
            let t = 1.125 + Double(i) * 0.125
            let result = s.update(frame(t, i % 2 == 0 ? [] : [person]))
            XCTAssertEqual(result.map(\.id), [id!], "frame \(i)")
        }
    }

    func testJitteryBoxIsSmoothed() {
        var s = SubjectStabilizer()
        var xs: [CGFloat] = []
        for i in 0..<20 {
            let x: CGFloat = i % 2 == 0 ? 0.30 : 0.40          // Raw box jumps by 0.1 every frame.
            if let out = s.update(frame(Double(i) * 0.125, [candidate(.person, x: x, y: 0.2, w: 0.3, h: 0.6)])).first {
                xs.append(out.box.minX)
            }
        }
        let jumps = zip(xs, xs.dropFirst()).map { abs($0 - $1) }
        XCTAssertLessThan(jumps.max() ?? 1, 0.05, "Smoothed box should move far less than the raw 0.1 jumps")
    }

    func testSubjectGoneForASecondIsDropped() {
        var s = SubjectStabilizer()
        for i in 0..<8 { _ = s.update(frame(Double(i) * 0.125, [person])) }
        XCTAssertEqual(s.update(frame(1.0, [])).count, 1)
        XCTAssertTrue(s.update(frame(2.0, [])).isEmpty)
    }

    func testDifferentKindsAreNotMerged() {
        var s = SubjectStabilizer()
        let sign = candidate(.object, x: 0.36, y: 0.22, w: 0.28, h: 0.55)
        var result: [StableSubject] = []
        for i in 0..<6 { result = s.update(frame(Double(i) * 0.125, [person, sign])) }
        XCTAssertEqual(Set(result.map(\.kind)), [.person, .object])
    }

    func testLandscapeTurnsOnAndOffWithHysteresis() {
        var s = SubjectStabilizer()
        var t = 0.0
        func feed(_ score: Double, _ n: Int) -> Bool {
            var on = false
            for _ in 0..<n { t += 0.125; on = s.update(frame(t, [], landscape: score)).contains(where: \.isScene) }
            return on
        }
        XCTAssertTrue(feed(0.8, 10), "Clear landscape turns on")
        XCTAssertTrue(feed(0.28, 20), "Between the thresholds it stays on")
        XCTAssertFalse(feed(0.0, 20), "Well below, it turns off")
        XCTAssertFalse(feed(0.28, 20), "Between the thresholds it stays off")
    }
}
