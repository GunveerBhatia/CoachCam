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

    func testSteadyDetectionBecomesStableAfterThreeFrames() {
        var s = SubjectStabilizer()
        for i in 0..<2 { XCTAssertTrue(s.update(frame(Double(i) * 0.125, [person])).isEmpty) }
        let result = s.update(frame(0.25, [person]))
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
            // Seen 1 frame in 3: still well within the 0.8 s it takes to forget a subject.
            let result = s.update(frame(t, i % 3 == 0 ? [person] : []))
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

    /// Diagnosis cause 6: a perfectly still person whose detector box jitters by ±1–2% of
    /// the frame must not read as "moving" (limit 0.15 subject heights per second).
    func testDetectorJitterIsNotMotion() {
        var s = SubjectStabilizer()
        var rng = SeededRandom(seed: 42)
        var speeds: [Double] = []
        for i in 0..<64 {
            let jx = CGFloat(rng.gaussian() * 0.015), jy = CGFloat(rng.gaussian() * 0.015)
            let c = candidate(.person, x: 0.35 + jx, y: 0.2 + jy, w: 0.3, h: 0.6)
            if let out = s.update(frame(Double(i) * 0.125, [c])).first, i > 8 { speeds.append(out.speed) }
        }
        XCTAssertFalse(speeds.isEmpty)
        let moving = speeds.filter { $0 > 0.15 }.count
        XCTAssertLessThan(Double(moving) / Double(speeds.count), 0.15, "still person read as moving too often")
    }

    func testRealMovementIsMotion() {
        var s = SubjectStabilizer()
        var last = 0.0
        for i in 0..<24 {
            // Walking across: 0.32 frame widths per second ≈ 0.53 subject heights per second.
            let c = candidate(.person, x: 0.05 + CGFloat(i) * 0.04, y: 0.2, w: 0.2, h: 0.6)
            if let out = s.update(frame(Double(i) * 0.125, [c])).first { last = out.speed }
        }
        XCTAssertGreaterThan(last, 0.4)
    }
}
