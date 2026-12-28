import XCTest
@testable import CoachCam

final class AutoCaptureDeciderTests: XCTestCase {
    private let person = subject(1, .person, x: 0.25, y: 0.15, w: 0.2, h: 0.4, eyesOpen: true)   // Centre on a thirds line.

    private func inputs(_ t: Double, state: AutoSubjectState? = nil, rotation: Double = 0.02, sharpness: Double = 50,
                        composition: Double = 0.9, fingerprint: UInt64 = 0, paused: Bool = false) -> AutoCaptureDecider.Inputs {
        .init(time: t, state: state ?? .clear(person), rotationRate: rotation, sharpness: sharpness,
              composition: composition, fingerprint: fingerprint, paused: paused)
    }

    /// Feeds frames every 0.1 s from `start` for `duration`; returns the capture times.
    private func run(_ d: inout AutoCaptureDecider, from start: Double, for duration: Double,
                     make: (Double) -> AutoCaptureDecider.Inputs) -> [Double] {
        var captures: [Double] = []
        var t = start
        while t < start + duration - 1e-9 {
            if d.evaluate(make(t)) == .capture { captures.append(t) }
            t += 0.1
        }
        return captures
    }

    func testCapturesOnlyAfterTheHoldTime() {
        var d = AutoCaptureDecider()
        XCTAssertEqual(d.evaluate(inputs(0)), .wait(.holding))
        XCTAssertEqual(d.evaluate(inputs(0.2)), .wait(.holding))
        XCTAssertEqual(d.evaluate(inputs(0.4)), .capture)
    }

    func testNeverCapturesWhenUnclear() {
        var d = AutoCaptureDecider()
        let other = subject(2, .person, x: 0.6, y: 0.2, w: 0.2, h: 0.4)
        XCTAssertTrue(run(&d, from: 0, for: 5) { self.inputs($0, state: .unclear([self.person, other])) }.isEmpty)
        XCTAssertEqual(d.evaluate(inputs(6, state: AutoSubjectState.none)), .wait(.noClearSubject))
    }

    func testWaitsBetweenCaptures() {
        var d = AutoCaptureDecider()
        // A new view every frame (fingerprints far apart) so only the wait can stop it.
        let captures = run(&d, from: 0, for: 10) { self.inputs($0, fingerprint: UInt64(bitPattern: Int64(($0 * 10).rounded())) &* 0x9E3779B97F4A7C15) }
        XCTAssertGreaterThanOrEqual(captures.count, 2)
        for (a, b) in zip(captures, captures.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b - a, 3.0 - 1e-9, "Captures at \(a) and \(b) are too close")
        }
    }

    func testSkipsNearDuplicates() {
        var d = AutoCaptureDecider()
        let first: UInt64 = 0xF0F0_F0F0_F0F0_F0F0
        XCTAssertEqual(run(&d, from: 0, for: 1) { self.inputs($0, fingerprint: first) }.count, 1)
        // Well after the wait, same view with 3 bits of noise: skipped.
        let nearly = first ^ 0b111
        XCTAssertTrue(run(&d, from: 5, for: 3) { self.inputs($0, fingerprint: nearly) }.isEmpty)
        XCTAssertEqual(d.evaluate(inputs(9, fingerprint: nearly)), .wait(.duplicate))
        // A different view: captured.
        XCTAssertEqual(run(&d, from: 10, for: 1) { self.inputs($0, fingerprint: ~first) }.count, 1)
    }

    func testManualShotCountsForTheWaitAndDuplicates() {
        var d = AutoCaptureDecider()
        d.recordCapture(time: 0, fingerprint: 42)
        XCTAssertEqual(d.evaluate(inputs(1, fingerprint: 0xFFFF_0000)), .wait(.cooldown))
        XCTAssertEqual(d.evaluate(inputs(4, fingerprint: 42)), .wait(.duplicate))
    }

    func testBlockers() {
        var d = AutoCaptureDecider()
        XCTAssertEqual(d.evaluate(inputs(0, paused: true)), .wait(.paused))
        XCTAssertEqual(d.evaluate(inputs(0.1, rotation: 0.5)), .wait(.notSteady))
        XCTAssertEqual(d.evaluate(inputs(0.2, composition: 0.3)), .wait(.composition))
        let closed = subject(1, .person, x: 0.25, y: 0.15, w: 0.2, h: 0.4, eyesOpen: false)
        XCTAssertEqual(d.evaluate(inputs(0.3, state: .clear(closed))), .wait(.eyesClosed))
        let moving = subject(1, .person, x: 0.25, y: 0.15, w: 0.2, h: 0.4, speed: 0.5)
        XCTAssertEqual(d.evaluate(inputs(0.4, state: .clear(moving))), .wait(.subjectMoving))
    }

    func testWaitsForTheSharpestMoment() {
        var d = AutoCaptureDecider()
        _ = d.evaluate(inputs(0, rotation: 0.5, sharpness: 100))       // Sharp moment seen (while moving).
        XCTAssertEqual(d.evaluate(inputs(0.1, sharpness: 40)), .wait(.notSharp))
        XCTAssertEqual(d.evaluate(inputs(0.2, sharpness: 90)), .wait(.holding))
    }

    func testABlockerResetsTheHold() {
        var d = AutoCaptureDecider()
        _ = d.evaluate(inputs(0))
        _ = d.evaluate(inputs(0.2, rotation: 0.5))
        XCTAssertEqual(d.evaluate(inputs(0.4)), .wait(.holding), "Hold restarts after the phone moved")
        XCTAssertEqual(d.evaluate(inputs(0.8)), .capture)
    }
}
