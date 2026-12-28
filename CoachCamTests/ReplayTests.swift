import XCTest
@testable import CoachCam

/// SPEC §6 scenes, replayed as detector output through the REAL decision chain
/// (stabilizer → shot planner → capture decider, wired exactly as the camera wires them).
///
/// These are recorded-style detections written by hand (box sizes typical of Vision's output
/// for each scene), with detector jitter added. Replaying freely licensed photos through
/// Vision on the simulator comes in the next step (see docs/team/release1-plan.md); only a
/// real iPhone proves the camera, real jitter and real timing.
final class ReplayTests: XCTestCase {
    struct Frame {
        var candidates: [Candidate]
        var landscape = 0.0
        var rotation = 0.02
        var sharpness = 40.0
        var fingerprint: UInt64 = 0xA5A5_5A5A
    }

    struct Outcome {
        var fired: [Double] = []
        var lastShots: [Shot] = []
        /// Why each frame waited (for failure messages).
        var trace: [String] = []
    }

    /// Runs `seconds` of frames at 8 per second. `make(t)` gives the scene at time t.
    private func replay(seconds: Double, jitter: Double = 0.01, seed: UInt64 = 1, _ make: (Double) -> Frame) -> Outcome {
        var rng = SeededRandom(seed: seed)
        var stabilizer = SubjectStabilizer()
        var planner = ShotPlanner()
        var decider = CaptureDecider()
        var out = Outcome()
        let n = Int((seconds / 0.125).rounded())
        for k in 0..<n {
            let t = Double(k) * 0.125
            let f = make(t)
            let noisy = f.candidates.map { c -> Candidate in
                var c = c
                c.box = c.box.offsetBy(dx: CGFloat(rng.gaussian() * jitter), dy: CGFloat(rng.gaussian() * jitter))
                return c
            }
            let stable = stabilizer.update(FrameObservation(time: t, candidates: noisy, landscapeScore: f.landscape))
            planner.update(stable, time: t)
            let shot = planner.shots.first
            let input = CaptureDecider.Inputs.make(shot: shot, time: t, rotationRate: f.rotation,
                                                   sharpness: f.sharpness * (1 + rng.gaussian() * 0.05),
                                                   fingerprint: f.fingerprint, paused: false)
            let result = decider.evaluate(input)
            if result.decision == .capture { out.fired.append(t) }
            let tm = result.terms
            out.trace.append(String(format: "%.2f %@ m%.2f ph%.2f sh%.2f st%.2f fr%.1f sp%.2f f%@", t,
                                    String(describing: result.decision), result.meter, tm.phone, tm.sharp, tm.still,
                                    tm.framing, shot?.main.speed ?? -1, shot?.frame.map { String(format: "%.2f", $0.minY) } ?? "nil"))
            out.lastShots = planner.shots
        }
        return out
    }

    private let waistUp = Candidate(kind: .person, box: CGRect(x: 0.22, y: 0.1, width: 0.56, height: 0.9), confidence: 0.95, eyesOpen: true)
    private let fullBody = Candidate(kind: .person, box: CGRect(x: 0.4, y: 0.25, width: 0.15, height: 0.5), confidence: 0.9, eyesOpen: true)
    private let sign = Candidate(kind: .object, box: CGRect(x: 0.66, y: 0.28, width: 0.16, height: 0.12), confidence: 0.85)

    /// Target: a steady, clear subject is captured in about 1 second.
    func testWaistUpPortraitTouchingTheEdgeFiresInAboutASecond() {
        let r = replay(seconds: 3) { _ in Frame(candidates: [waistUp]) }
        XCTAssertFalse(r.fired.isEmpty, "never fired")
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.25)
    }

    func testFullBodyFiresAndIsFramed() {
        let r = replay(seconds: 3) { _ in Frame(candidates: [fullBody]) }
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.25)
        XCTAssertNotNil(r.lastShots.first?.frame, "a full-body person gets a 4:5 frame with room around them")
    }

    func testPersonWithSignOffersThreeShotsPersonFirst() {
        let r = replay(seconds: 3) { _ in Frame(candidates: [fullBody, sign]) }
        XCTAssertEqual(r.lastShots.count, 3)
        XCTAssertTrue(r.lastShots.first?.subjects.contains { $0.kind == .person } ?? false)
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.25)
    }

    /// A tall building cut by the top edge is a fine photo (old logic scored it 0.3 and waited forever).
    func testBuildingAtTheEdgeFires() {
        let building = Candidate(kind: .object, box: CGRect(x: 0.3, y: 0, width: 0.4, height: 0.85), confidence: 0.8)
        let r = replay(seconds: 3) { _ in Frame(candidates: [building]) }
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.25)
    }

    func testMountainFiresAsTheWholeScene() {
        let r = replay(seconds: 3) { _ in Frame(candidates: [], landscape: 0.8) }
        XCTAssertEqual(r.lastShots.first?.id, "scene")
        XCTAssertNil(r.lastShots.first?.frame)
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.5)
    }

    func testMovingPersonWaitsThenFiresWhenTheyStop() {
        // Walks across for 2 s at a normal pace (0.3 frame widths/s ≈ 0.6 body heights/s), then stops.
        let r = replay(seconds: 5) { t in
            var c = fullBody
            c.box.origin.x = 0.1 + CGFloat(min(t, 2)) * 0.3
            return Frame(candidates: [c], fingerprint: t < 2 ? UInt64(t * 8) : 0xA5A5_5A5A)
        }
        XCTAssertFalse(r.fired.contains { $0 < 2 }, "fired while walking: \(r.fired)")
        XCTAssertFalse(r.fired.isEmpty, "never fired after stopping")
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 3.6, r.trace.filter { ($0.split(separator: " ").first.flatMap { Double($0) } ?? 0) >= 1.9 }.prefix(20).joined(separator: " | "))
    }

    /// Low light: absolute sharpness is low and noisy, but steady. Must still fire.
    func testLowLightStillFires() {
        var rng = SeededRandom(seed: 9)
        let r = replay(seconds: 3, jitter: 0.015) { _ in
            Frame(candidates: [fullBody], sharpness: 6 * (1 + rng.gaussian() * 0.1))
        }
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.6)
    }

    /// Same scene twice: one photo, a repeat after 4 s, one more after 15 s, then none.
    func testSameSceneTwiceFollowsTheRepeatRule() {
        let r = replay(seconds: 30) { _ in Frame(candidates: [fullBody]) }
        XCTAssertEqual(r.fired.count, 3, "fired at \(r.fired)")
    }

    func testShakyPhoneNeverFires() {
        let r = replay(seconds: 3) { _ in Frame(candidates: [fullBody], rotation: 0.8) }
        XCTAssertTrue(r.fired.isEmpty)
    }

    func testEmptyWallNeverFires() {
        let r = replay(seconds: 3) { _ in Frame(candidates: []) }
        XCTAssertTrue(r.fired.isEmpty)
        XCTAssertTrue(r.lastShots.isEmpty)
    }
}
