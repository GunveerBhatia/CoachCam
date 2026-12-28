import XCTest
@testable import CoachCam

/// Hands-free capture rules. The first group reproduces each cause found in
/// docs/team/autocapture-diagnosis.md (build 25 never fired); these fail on that logic.
final class CaptureDeciderTests: XCTestCase {
    /// A steady, sharp subject at 8 frames per second.
    private func steady(_ t: Double, shot: String? = "1", focus: CGRect = CGRect(x: 0.25, y: 0.12, width: 0.5, height: 0.88),
                        rotation: Double = 0.02, speed: Double = 0.05, sharpness: Double = 50,
                        eyesClosed: Bool = false, headCut: Bool = false, fingerprint: UInt64 = 0xF0F0) -> CaptureDecider.Inputs {
        var i = CaptureDecider.Inputs(time: t, shotID: shot)
        i.subjectID = 1
        i.focus = focus
        i.rotationRate = rotation
        i.speed = speed
        i.sharpness = sharpness
        i.eyesClosed = eyesClosed
        i.headCut = headCut
        i.fingerprint = fingerprint
        return i
    }

    /// Feeds frames from `start` for `seconds`; returns the times it fired.
    @discardableResult
    private func run(_ d: inout CaptureDecider, from start: Double, seconds: Double,
                     _ make: (Double, Int) -> CaptureDecider.Inputs) -> [Double] {
        var fired: [Double] = []
        let n = Int((seconds / 0.125).rounded())
        for k in 0..<n {
            let t = start + Double(k) * 0.125
            if d.evaluate(make(t, k)).decision == .capture { fired.append(t) }
        }
        return fired
    }

    // MARK: Diagnosis causes

    /// Cause 1: a waist-up portrait touching the bottom edge must fire (old: composition 0.3).
    func testSubjectTouchingTheFrameEdgeFires() {
        var d = CaptureDecider()
        let fired = run(&d, from: 0, seconds: 1.5) { t, _ in steady(t) }
        XCTAssertEqual(fired.count, 1)
        XCTAssertLessThanOrEqual(fired.first ?? 9, 0.75, "steady subject should fire in well under a second")
    }

    /// Cause 2: the same scene isn't blocked forever: again after 4 s, once more 15 s later, then stop.
    func testSameSceneRepeatsAfterFourThenFifteenSecondsThenStops() {
        var d = CaptureDecider()
        let fired = run(&d, from: 0, seconds: 40) { t, _ in steady(t) }
        XCTAssertEqual(fired.count, 3, "fired at \(fired)")
        guard fired.count == 3 else { return }
        XCTAssertGreaterThanOrEqual(fired[1] - fired[0], 4)
        XCTAssertLessThan(fired[1] - fired[0], 5)
        XCTAssertGreaterThanOrEqual(fired[2] - fired[1], 15)
        XCTAssertLessThan(fired[2] - fired[1], 16)
    }

    /// Cause 2 (other half): a real change (new pose/framing) re-arms right away.
    func testARealChangeRearmsAtOnce() {
        var d = CaptureDecider()
        let first = run(&d, from: 0, seconds: 1.5) { t, _ in steady(t) }
        XCTAssertEqual(first.count, 1)
        // Subject steps to the side: centre moves 0.2.
        let moved = CGRect(x: 0.45, y: 0.12, width: 0.5, height: 0.88)
        let second = run(&d, from: 1.5, seconds: 2) { t, _ in steady(t, focus: moved, fingerprint: 0x0F0F_0F0F) }
        XCTAssertEqual(second.count, 1)
        XCTAssertLessThan((second.first ?? 99) - first[0], 2.5)
    }

    /// Cause 3: one bad frame doesn't restart the wait.
    func testBriefMissDoesNotResetTheMeter() {
        var d = CaptureDecider()
        let fired = run(&d, from: 0, seconds: 2) { t, k in steady(t, rotation: k == 3 ? 0.3 : 0.02) }
        XCTAssertEqual(fired.count, 1)
        XCTAssertLessThanOrEqual(fired.first ?? 9, 1.0)
    }

    /// Cause 4: sharpness is compared like with like. A big, very sharp area seen earlier (other
    /// size) must not hold back the subject.
    func testSharpnessComparedWithSameSizeArea() {
        var d = CaptureDecider()
        let big = CGRect(x: 0, y: 0, width: 1, height: 1)
        // Phone moving a bit: no photo yet, but the big area's sharpness is recorded.
        _ = run(&d, from: 0, seconds: 0.5) { t, _ in steady(t, focus: big, rotation: 0.3, sharpness: 400) }
        let small = CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.3)
        let fired = run(&d, from: 0.5, seconds: 1.5) { t, _ in steady(t, focus: small, sharpness: 40) }
        XCTAssertEqual(fired.count, 1)
    }

    /// Cause 5: a combined score — middling values everywhere still fire.
    func testMiddlingValuesStillFire() {
        var d = CaptureDecider()
        let fired = run(&d, from: 0, seconds: 2) { t, k in
            steady(t, rotation: 0.09, speed: 0.22, sharpness: k % 2 == 0 ? 50 : 42)
        }
        XCTAssertEqual(fired.count, 1, "old logic needed every check to pass at once")
    }

    // MARK: Things that must NOT fire

    func testHeavyBlurNeverFires() {
        var d = CaptureDecider()
        _ = run(&d, from: 0, seconds: 0.25) { t, _ in steady(t, sharpness: 100) }
        let fired = run(&d, from: 0.25, seconds: 1.75) { t, _ in steady(t, sharpness: 20) }
        XCTAssertTrue(fired.isEmpty)
    }

    func testFastPhoneNeverFires() {
        var d = CaptureDecider()
        XCTAssertTrue(run(&d, from: 0, seconds: 3) { t, _ in steady(t, rotation: 0.7) }.isEmpty)
    }

    func testMovingSubjectDoesNotFire() {
        var d = CaptureDecider()
        XCTAssertTrue(run(&d, from: 0, seconds: 3) { t, _ in steady(t, rotation: 0.15, speed: 0.8) }.isEmpty)
    }

    func testCutHeadDoesNotFire() {
        var d = CaptureDecider()
        XCTAssertTrue(run(&d, from: 0, seconds: 4) { t, _ in steady(t, headCut: true) }.isEmpty)
    }

    /// Closed eyes slow the shot instead of blocking it: no photo in the first 2 s, then it fires.
    func testClosedEyesSlowButDoNotBlock() {
        var d = CaptureDecider()
        let fired = run(&d, from: 0, seconds: 4) { t, _ in steady(t, eyesClosed: true) }
        XCTAssertEqual(fired.count, 1)
        XCTAssertGreaterThanOrEqual(fired.first ?? 0, 2.0)
        XCTAssertLessThan(fired.first ?? 99, 3.2)
    }

    func testNothingFiresWithoutAShotOrWhenPaused() {
        var d = CaptureDecider()
        XCTAssertTrue(run(&d, from: 0, seconds: 2) { t, _ in steady(t, shot: nil) }.isEmpty)
        XCTAssertTrue(run(&d, from: 2, seconds: 2) { t, _ in
            var i = steady(t); i.paused = true; return i
        }.isEmpty)
    }

    /// A manual photo counts: hands-free doesn't take the same picture right after you did.
    func testManualShotCountsForRepeats() {
        var d = CaptureDecider()
        let focus = CGRect(x: 0.25, y: 0.12, width: 0.5, height: 0.88)
        d.recordCapture(time: 0, shotID: "1", focus: focus, fingerprint: 0xF0F0)
        let fired = run(&d, from: 0.125, seconds: 3.5) { t, _ in steady(t, focus: focus) }
        XCTAssertTrue(fired.isEmpty, "same scene as your manual photo, within 4 s")
    }

    func testMeterShowsProgress() {
        var d = CaptureDecider()
        let a = d.evaluate(steady(0))
        let b = d.evaluate(steady(0.125))
        XCTAssertGreaterThan(b.meter, a.meter)
        XCTAssertLessThan(b.meter, 1)
    }
}
