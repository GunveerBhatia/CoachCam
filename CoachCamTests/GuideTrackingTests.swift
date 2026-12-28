import XCTest
@testable import CoachCam

/// A simulated phone following a picked shot: the world, a camera that turns and zooms, a
/// tracker that reports boxes, and the REAL TargetLock + SmoothedRect + GuidePlanner wired the
/// way SmartCamera wires them. Proves the rules (lock under 3 s, no wrong switches, survives
/// zoom, shake, someone in front, look-alikes, walking away). Only a real iPhone proves the
/// Vision tracker, the lenses and the timing.
final class GuideTrackingTests: XCTestCase {
    /// World units = view units at the starting zoom (1×). The camera looks at `centre`.
    struct Camera {
        var centre = CGPoint(x: 0.5, y: 0.5)
        var zoom: CGFloat = 1
        func view(_ r: CGRect) -> CGRect {
            CGRect(x: (r.minX - centre.x) * zoom + 0.5, y: (r.minY - centre.y) * zoom + 0.5,
                   width: r.width * zoom, height: r.height * zoom)
        }
    }

    /// SmartCamera's per-frame guide step, without the camera hardware.
    struct Guide {
        var lock: TargetLock
        var planner = GuidePlanner()
        var smoothed = SmoothedRect()
        let relative: CGRect
        var lastZoom: CGFloat
        var frame: CGRect = .zero
        var out: GuidePlanner.Output?

        init(subject: CGRect, frame: CGRect, kind: SubjectKind = .person, zoom: CGFloat = 1) {
            lock = TargetLock(kind: kind, rect: subject, appearance: [Float](repeating: 1, count: 36))
            relative = CGRect(x: (frame.minX - subject.minX) / subject.width, y: (frame.minY - subject.minY) / subject.height,
                              width: frame.width / subject.width, height: frame.height / subject.height)
            lastZoom = zoom
        }

        mutating func step(time: Double, zoom: CGFloat, box: CGRect?, confidence: Double = 0.9,
                           similarity: Double? = 0.9, phoneShift: CGVector, rotationRate: Double,
                           lensSwitches: [CGFloat] = [2], maxZoom: CGFloat = 6) -> GuidePlanner.Output {
            if abs(zoom / lastZoom - 1) > 1e-4 {
                lock.zoomChanged(from: lastZoom, to: zoom)
                smoothed.zoom(by: zoom / lastZoom)
            }
            lastZoom = zoom
            if lock.status != .tracking {
                lock.phoneMoved(dx: phoneShift.dx, dy: phoneShift.dy)
                smoothed.shift(dx: phoneShift.dx, dy: phoneShift.dy)
            }
            lock.trackerStep(box: box, confidence: confidence, similarity: similarity, time: time, phoneShift: phoneShift)
            let b = smoothed.filter(lock.rect, time: time)
            frame = CGRect(x: b.minX + relative.minX * b.width, y: b.minY + relative.minY * b.height,
                           width: relative.width * b.width, height: relative.height * b.height)
            let o = planner.update(GuidePlanner.Input(time: time, frame: frame, zoom: zoom, floorZoom: 1, maxZoom: maxZoom,
                                                      lensSwitches: lensSwitches, rotationRate: rotationRate,
                                                      tracking: lock.status == .tracking, lost: lock.status == .lost))
            out = o
            return o
        }
    }

    struct Run {
        var lockTime: Double?
        var unlocks = 0
        var offScreenAfterZoomIn = 0
        var events: [TargetLock.Event] = []
        var finalRect: CGRect = .zero
        var finalTruth: CGRect = .zero
        var finalStatus: TargetLock.Status = .tracking
    }

    /// Simulates `seconds` at 30 fps. The person turns the phone toward the frame after a
    /// short reaction time, slowing down as they get close (as people do with a guide).
    /// `subjectAt(t)` = where the subject is in the world; `tracker(t, truthInView)` can
    /// override what the tracker reports.
    private func simulate(subject: CGRect, frame: CGRect, seconds: Double = 5, speed: CGFloat = 0.35,
                          shake: CGFloat = 0, seed: UInt64 = 1,
                          subjectAt: ((Double) -> CGRect)? = nil,
                          tracker: ((Double, CGRect) -> (box: CGRect?, confidence: Double, similarity: Double?))? = nil,
                          detections: ((Double, Camera) -> [(box: CGRect, kind: SubjectKind, similarity: Double?)])? = nil)
    -> Run {
        var rng = SeededRandom(seed: seed)
        var cam = Camera()
        var guide = Guide(subject: subject, frame: frame)
        var run = Run()
        var wasLocked = false
        let dt = 1.0 / 30
        var t = 0.0
        var k = 0
        // Once the lock finds the subject again it restarts the tracker on it (as the app does).
        var reseeded = false
        let frameOffset = CGPoint(x: frame.midX - subject.midX, y: frame.midY - subject.midY)
        while t < seconds {
            let truth = subjectAt?(t) ?? subject
            // The person aims the phone at the frame's centre.
            let aim = CGPoint(x: truth.midX + frameOffset.x, y: truth.midY + frameOffset.y)
            let before = cam.centre
            let dx = aim.x - cam.centre.x, dy = aim.y - cam.centre.y
            let d = hypot(dx, dy)
            if t > 0.3, d > 0.001 {
                let move = min(d, speed * CGFloat(dt) * min(1, d / 0.05 + 0.2))
                cam.centre.x += dx / d * move
                cam.centre.y += dy / d * move
            }
            // Hand shake (a few hertz, in the world: bigger on screen when zoomed in).
            let sx = shake * CGFloat(sin(t * 2 * .pi * 6) + rng.gaussian() * 0.3)
            let sy = shake * CGFloat(cos(t * 2 * .pi * 4) + rng.gaussian() * 0.3)
            cam.centre.x += sx * CGFloat(dt) * 10
            cam.centre.y += sy * CGFloat(dt) * 10
            let moved = CGVector(dx: -(cam.centre.x - before.x) * cam.zoom, dy: -(cam.centre.y - before.y) * cam.zoom)
            let rate = Double(hypot(cam.centre.x - before.x, cam.centre.y - before.y) / CGFloat(dt)) * 1.1

            let inView = cam.view(truth)
            let noisy = inView.offsetBy(dx: CGFloat(rng.gaussian()) * 0.003, dy: CGFloat(rng.gaussian()) * 0.003)
            let normal = (box: Optional(noisy), confidence: 0.9, similarity: Optional(0.9))
            let reported = reseeded ? normal : (tracker?(t, inView) ?? normal)
            if let detections, k % 8 == 0 {
                guide.lock.detections(detections(t, cam), time: t)
                if guide.lock.takeReseed() != nil { reseeded = true }
            }
            let wasZoom = cam.zoom
            let out = guide.step(time: t, zoom: cam.zoom, box: reported.box, confidence: reported.confidence,
                                 similarity: reported.similarity, phoneShift: moved, rotationRate: rate)
            if guide.lock.takeReseed() != nil { reseeded = true }
            run.events += guide.lock.takeEvents()
            if out.locked, run.lockTime == nil { run.lockTime = t }
            if wasLocked, !out.locked { run.unlocks += 1 }
            wasLocked = out.locked
            run.finalTruth = inView
            cam.zoom = out.zoom
            // Zooming in must never push the target off screen (if it was fully on before).
            if cam.zoom > wasZoom, GuidePlanner.whole(guide.frame),
               !GuidePlanner.whole(TargetLock.zoomed(guide.frame, by: cam.zoom / wasZoom)) {
                run.offScreenAfterZoomIn += 1
            }
            t += dt
            k += 1
        }
        run.finalRect = guide.lock.rect
        run.finalStatus = guide.lock.status
        return run
    }

    private let targets: [(subject: CGRect, frame: CGRect)] = [
        // Person off to the right.
        (CGRect(x: 0.65, y: 0.28, width: 0.1, height: 0.3), CGRect(x: 0.6, y: 0.25, width: 0.2, height: 0.35)),
        // Sign low on the left.
        (CGRect(x: 0.22, y: 0.63, width: 0.08, height: 0.06), CGRect(x: 0.2, y: 0.6, width: 0.12, height: 0.13)),
        // Something already in the middle.
        (CGRect(x: 0.47, y: 0.44, width: 0.06, height: 0.08), CGRect(x: 0.45, y: 0.4, width: 0.1, height: 0.15)),
        // Near the top-left corner.
        (CGRect(x: 0.08, y: 0.13, width: 0.14, height: 0.2), CGRect(x: 0.05, y: 0.1, width: 0.2, height: 0.25)),
        // A small, distant pole.
        (CGRect(x: 0.715, y: 0.705, width: 0.01, height: 0.04), CGRect(x: 0.7, y: 0.7, width: 0.04, height: 0.05))
    ]

    // MARK: Lock in under 3 seconds

    func testLocksInUnderThreeSecondsOnEveryTarget() {
        for (i, target) in targets.enumerated() {
            let run = simulate(subject: target.subject, frame: target.frame)
            XCTAssertNotNil(run.lockTime, "target \(i) never locked")
            XCTAssertLessThan(run.lockTime ?? 99, 3, "target \(i) locked after \(run.lockTime ?? 99) s")
            XCTAssertEqual(run.offScreenAfterZoomIn, 0, "target \(i): zooming pushed it off screen")
            XCTAssertFalse(run.events.contains { if case .refusedJump = $0 { return true }; return false }, "target \(i): \(run.events)")
        }
    }

    func testSlowerPeopleStillLockInUnderThreeSecondsMostly() {
        let locked = targets.filter { simulate(subject: $0.subject, frame: $0.frame, speed: 0.2).lockTime.map { $0 < 3 } ?? false }
        XCTAssertGreaterThanOrEqual(locked.count, 4, "8 of 10 is the goal on the phone")
    }

    // MARK: Hand shake

    func testHandShakeDoesNotBreakTheLock() {
        for (i, target) in targets.prefix(4).enumerated() {
            let run = simulate(subject: target.subject, frame: target.frame, seconds: 6, shake: 0.004, seed: UInt64(i + 3))
            XCTAssertLessThan(run.lockTime ?? 99, 3, "target \(i)")
            XCTAssertEqual(run.unlocks, 0, "target \(i): shake unlocked it")
            XCTAssertEqual(run.finalStatus, .tracking, "target \(i): \(run.events)")
        }
    }

    // MARK: Zoom and lens changes

    func testZoomKeepsTheLockOnTheSameThing() {
        let target = targets[0]
        let run = simulate(subject: target.subject, frame: target.frame)
        XCTAssertEqual(run.finalStatus, .tracking)
        XCTAssertGreaterThan(run.finalRect.iou(run.finalTruth), 0.7, "lock \(run.finalRect) vs real \(run.finalTruth)")
    }

    func testLockFollowsAZoomWithoutATrackerUpdate() {
        var lock = TargetLock(kind: .object, rect: CGRect(x: 0.6, y: 0.3, width: 0.1, height: 0.1), appearance: nil)
        lock.zoomChanged(from: 1, to: 2)
        XCTAssertEqual(lock.rect.minX, 0.7, accuracy: 1e-6)
        XCTAssertEqual(lock.rect.width, 0.2, accuracy: 1e-6)
        // A tracker box from the zoomed picture is not a jump.
        lock.trackerStep(box: CGRect(x: 0.705, y: 0.105, width: 0.2, height: 0.2), confidence: 0.9, similarity: 0.9, time: 0.1)
        XCTAssertEqual(lock.status, .tracking)
    }

    func testLensChangeWaitsForMotionOrABriefPause() {
        var still = GuidePlanner()
        var zoom: CGFloat = 1.8
        var crossedAt: Double?
        for k in 0..<60 {
            let t = Double(k) / 30
            let frame = CGRect(x: 0.45, y: 0.45, width: 0.1 * zoom / 1.8, height: 0.1 * zoom / 1.8)
            zoom = still.update(.init(time: t, frame: frame, zoom: zoom, floorZoom: 1, maxZoom: 6, lensSwitches: [2], rotationRate: 0)).zoom
            if zoom >= 2, crossedAt == nil { crossedAt = t }
        }
        XCTAssertNotNil(crossedAt)
        XCTAssertGreaterThanOrEqual(crossedAt ?? 0, 0.35, "held still: waits a moment at the lens change")
        XCTAssertLessThanOrEqual(crossedAt ?? 99, 0.6)

        var moving = GuidePlanner()
        zoom = 1.8
        crossedAt = nil
        for k in 0..<60 {
            let t = Double(k) / 30
            let frame = CGRect(x: 0.45, y: 0.45, width: 0.1 * zoom / 1.8, height: 0.1 * zoom / 1.8)
            zoom = moving.update(.init(time: t, frame: frame, zoom: zoom, floorZoom: 1, maxZoom: 6, lensSwitches: [2], rotationRate: 0.6)).zoom
            if zoom >= 2, crossedAt == nil { crossedAt = t }
        }
        XCTAssertLessThan(crossedAt ?? 99, 0.2, "turning: the lens change hides in the motion")
    }

    // MARK: Someone walks in front

    func testSomeoneWalkingInFrontIsRefusedAndYourSubjectIsFoundAgain() {
        let target = targets[0]
        var walkerInView: CGRect?
        let run = simulate(
            subject: target.subject, frame: target.frame, seconds: 6,
            tracker: { t, truth in
                // From 3 s to 3.8 s a stranger crosses in front and the tracker grabs them,
                // then follows them out of the picture.
                if t >= 3 {
                    let walker = truth.offsetBy(dx: CGFloat(t - 3) * 0.5 - 0.05, dy: 0.02)
                    walkerInView = walker
                    if t < 4.5 { return (walker, 0.8, 0.3) }
                    return (nil, 0, nil)
                }
                return (truth, 0.9, 0.9)
            },
            detections: { t, cam in
                var list: [(box: CGRect, kind: SubjectKind, similarity: Double?)] = []
                let truth = cam.view(target.subject)
                if t < 3 || t > 3.8 { list.append((truth, .person, 0.9)) }
                if let w = walkerInView, t >= 3, t < 4.5 { list.append((w, .person, 0.3)) }
                return list
            })
        XCTAssertTrue(run.events.contains(.refusedDifferent), "\(run.events)")
        XCTAssertTrue(run.events.contains { if case .found = $0 { return true }; return false }, "never found again: \(run.events)")
        XCTAssertEqual(run.finalStatus, .tracking)
        XCTAssertGreaterThan(run.finalRect.iou(run.finalTruth), 0.5, "ended on the wrong thing: \(run.finalRect) vs \(run.finalTruth)")
    }

    // MARK: Two similar objects

    func testALookalikeNearbyNeverTakesOverWhileYoursIsHidden() {
        let target = targets[2]
        let twin = target.subject.offsetBy(dx: target.subject.width * 2, dy: 0)
        let run = simulate(
            subject: target.subject, frame: target.frame, seconds: 6,
            tracker: { t, truth in t >= 2 && t < 5 ? (nil, 0, nil) : (truth, 0.9, 0.9) },
            detections: { t, cam in
                // Yours is hidden from 2 s to 5 s; the twin is always visible and looks the same.
                var list: [(box: CGRect, kind: SubjectKind, similarity: Double?)] = [(cam.view(twin), .person, 0.92)]
                if t < 2 || t >= 5 { list.append((cam.view(target.subject), .person, 0.92)) }
                return list
            })
        XCTAssertTrue(run.events.contains(.lost), "\(run.events)")
        XCTAssertEqual(run.finalStatus, .tracking, "\(run.events)")
        XCTAssertGreaterThan(run.finalRect.iou(run.finalTruth), 0.5, "switched to the twin: \(run.finalRect) vs \(run.finalTruth)")
    }

    /// Two people in similar tops side by side; yours steps behind the other one.
    func testALookalikeOneWidthAwayNeverTakesOver() {
        let target = targets[2]
        let twin = target.subject.offsetBy(dx: target.subject.width, dy: 0)
        let run = simulate(
            subject: target.subject, frame: target.frame, seconds: 7,
            tracker: { t, truth in t >= 2 && t < 5.5 ? (nil, 0, nil) : (truth, 0.9, 0.9) },
            detections: { t, cam in
                var list: [(box: CGRect, kind: SubjectKind, similarity: Double?)] = [(cam.view(twin), .person, 0.95)]
                if t < 2 || t >= 5.5 { list.append((cam.view(target.subject), .person, 0.92)) }
                return list
            })
        XCTAssertTrue(run.events.contains(.lookalikeNearby), "\(run.events)")
        XCTAssertTrue(run.events.contains(.lost), "\(run.events)")
        XCTAssertGreaterThan(run.finalRect.iou(run.finalTruth), 0.5, "switched to the twin: \(run.finalRect) vs \(run.finalTruth)")
    }

    func testAfterSeeingALookalikeOnlyAnExactSpotCounts() {
        var lock = TargetLock(kind: .person, rect: CGRect(x: 0.45, y: 0.3, width: 0.1, height: 0.3),
                              appearance: [Float](repeating: 1, count: 36))
        lock.detections([(CGRect(x: 0.56, y: 0.3, width: 0.1, height: 0.3), .person, 0.9)], time: 0)
        XCTAssertTrue(lock.takeEvents().contains(.lookalikeNearby))
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 1)
        // The tracker "recovers" onto the neighbour: refused.
        lock.trackerStep(box: CGRect(x: 0.53, y: 0.3, width: 0.1, height: 0.3), confidence: 0.9, similarity: 0.95, time: 1.1)
        XCTAssertNotEqual(lock.status, .tracking)
        // The detector sees the neighbour alone: refused.
        lock.detections([(CGRect(x: 0.53, y: 0.3, width: 0.1, height: 0.3), .person, 0.95)], time: 1.2)
        XCTAssertNotEqual(lock.status, .tracking)
        // Yours, right where it should be: found.
        lock.detections([(CGRect(x: 0.46, y: 0.3, width: 0.1, height: 0.3), .person, 0.9)], time: 1.3)
        XCTAssertEqual(lock.status, .tracking)
    }

    func testSlidingSidewaysOntoTheNextPersonIsAJump() {
        var lock = TargetLock(kind: .person, rect: CGRect(x: 0.4, y: 0.2, width: 0.1, height: 0.5), appearance: nil)
        // 0.08 sideways = 0.8 of a width (only 0.16 of the height).
        lock.trackerStep(box: CGRect(x: 0.48, y: 0.2, width: 0.1, height: 0.5), confidence: 0.9, similarity: nil, time: 0.03)
        XCTAssertTrue(lock.takeEvents().contains(.refusedJump))
    }

    func testAppearanceLearnsSlowlyAndNeverFromSomethingElse() {
        var rng = SeededRandom(seed: 8)
        let mine = Appearance.signature(cells: (0..<36).map { _ in 60 + rng.next() * 120 })!
        let other = Appearance.signature(cells: (0..<36).map { _ in 60 + rng.next() * 120 })!
        var lock = TargetLock(kind: .object, rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), appearance: mine)
        // An occluder slowly creeping in, reported as "looking alike" by a drifting tracker for 3 s.
        for k in 0..<180 { lock.learnAppearance(other, similarity: 0.8, time: Double(k) / 60) }
        XCTAssertGreaterThan(Appearance.similarity(lock.appearance!, mine) ?? 0, 0.99, "learned the occluder")
        // Its own look, slightly changed (light): learned, but only by about 10% a second.
        var jitter: [Double] = []
        for _ in 0..<36 { jitter.append((rng.next() - 0.5) * 0.6) }
        let lit = Appearance.signature(cells: zip(mine, jitter).map { Double($0) * 40 + 128 + $1 * 40 })!
        for k in 0..<60 { lock.learnAppearance(lit, similarity: 0.9, time: 3 + Double(k) / 60) }
        XCTAssertNotEqual(lock.appearance!, mine)
    }

    func testTwoEquallyLikelyMatchesAreBothRefused() {
        var lock = TargetLock(kind: .object, rect: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1),
                              appearance: [Float](repeating: 1, count: 36))
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 0)
        XCTAssertEqual(lock.status, .unsure)
        let left = CGRect(x: 0.38, y: 0.45, width: 0.1, height: 0.1)
        let right = CGRect(x: 0.52, y: 0.45, width: 0.1, height: 0.1)
        lock.detections([(left, .object, 0.9), (right, .object, 0.9)], time: 0.3)
        XCTAssertNotEqual(lock.status, .tracking, "guessed between two look-alikes")
        XCTAssertTrue(lock.takeEvents().contains(.refusedLookalikes(2)))
        XCTAssertEqual(lock.rect, CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1))
    }

    func testAClearlyBetterMatchIsAccepted() {
        var lock = TargetLock(kind: .object, rect: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1),
                              appearance: [Float](repeating: 1, count: 36))
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 0)
        let mine = CGRect(x: 0.46, y: 0.45, width: 0.1, height: 0.1)
        let other = CGRect(x: 0.53, y: 0.45, width: 0.1, height: 0.1)
        lock.detections([(mine, .object, 0.95), (other, .object, 0.6)], time: 0.3)
        XCTAssertEqual(lock.status, .tracking)
        XCTAssertEqual(lock.rect, mine)
        XCTAssertEqual(lock.takeReseed(), mine, "the tracker restarts on it")
    }

    func testDifferentKindIsNeverAdopted() {
        var lock = TargetLock(kind: .person, rect: CGRect(x: 0.45, y: 0.3, width: 0.1, height: 0.3), appearance: nil)
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 0)
        lock.detections([(CGRect(x: 0.45, y: 0.3, width: 0.1, height: 0.3), .animal, 0.95)], time: 0.2)
        XCTAssertNotEqual(lock.status, .tracking)
    }

    // MARK: Walking away

    func testSubjectWalkingAwayKeepsTheLock() {
        let target = targets[0]
        let run = simulate(subject: target.subject, frame: target.frame, seconds: 6, subjectAt: { t in
            // Walks slowly to the left and away (smaller) after 1 s.
            let k = CGFloat(max(0, t - 1))
            let s = 1 - 0.08 * k
            let r = target.subject
            return CGRect(x: r.midX - 0.03 * k - r.width * s / 2, y: r.midY - r.height * s / 2,
                          width: r.width * s, height: r.height * s)
        })
        XCTAssertFalse(run.events.contains { if case .unsure = $0 { return true }; return false }, "\(run.events)")
        XCTAssertGreaterThan(run.finalRect.iou(run.finalTruth), 0.6)
    }

    func testAJumpBiggerThanThePhoneMovedIsRefused() {
        var lock = TargetLock(kind: .person, rect: CGRect(x: 0.4, y: 0.3, width: 0.1, height: 0.3), appearance: nil)
        lock.trackerStep(box: CGRect(x: 0.6, y: 0.3, width: 0.1, height: 0.3), confidence: 0.9, similarity: nil, time: 0.03)
        XCTAssertEqual(lock.status, .unsure)
        XCTAssertTrue(lock.takeEvents().contains(.refusedJump))
        XCTAssertEqual(lock.rect.minX, 0.4, accuracy: 1e-6, "stayed on yours")
    }

    func testAMoveThePhoneExplainsIsNotAJump() {
        var lock = TargetLock(kind: .person, rect: CGRect(x: 0.4, y: 0.3, width: 0.1, height: 0.3), appearance: nil)
        lock.trackerStep(box: CGRect(x: 0.6, y: 0.3, width: 0.1, height: 0.3), confidence: 0.9, similarity: nil, time: 0.03,
                         phoneShift: CGVector(dx: 0.19, dy: 0))
        XCTAssertEqual(lock.status, .tracking)
    }

    func testLostAfterASecondAndTheGuideZoomsOut() {
        var lock = TargetLock(kind: .object, rect: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1), appearance: nil)
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 0)
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 0.5)
        XCTAssertEqual(lock.status, .unsure)
        lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: 1.05)
        XCTAssertEqual(lock.status, .lost)
        var planner = GuidePlanner()
        _ = planner.update(.init(time: 0, frame: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4), zoom: 3,
                                 floorZoom: 1, maxZoom: 6, tracking: false, lost: true))
        let out = planner.update(.init(time: 0.1, frame: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4), zoom: 3,
                                       floorZoom: 1, maxZoom: 6, tracking: false, lost: true))
        XCTAssertLessThan(out.zoom, 3, "zooms out to look again")
        XCTAssertFalse(out.locked)
    }
}

final class GuidePlannerTests: XCTestCase {
    func testOneCueAtATimeTowardTheFrame() {
        var p = GuidePlanner()
        let right = p.update(.init(time: 0, frame: CGRect(x: 0.7, y: 0.4, width: 0.2, height: 0.2), zoom: 1, floorZoom: 1, maxZoom: 6))
        XCTAssertEqual(right.cue, .right)
        var q = GuidePlanner()
        let up = q.update(.init(time: 0, frame: CGRect(x: 0.45, y: 0.05, width: 0.1, height: 0.1), zoom: 1, floorZoom: 1, maxZoom: 6))
        XCTAssertEqual(up.cue, .up)
    }

    func testWordsOnlyAfterTwoSecondsWithoutProgress() {
        var p = GuidePlanner()
        let frame = CGRect(x: 0.7, y: 0.4, width: 0.2, height: 0.2)
        var shown: Double?
        for k in 0..<90 {
            let t = Double(k) / 30
            let out = p.update(.init(time: t, frame: frame, zoom: 1, floorZoom: 1, maxZoom: 1))
            if out.showWords, shown == nil { shown = t }
        }
        XCTAssertNotNil(shown)
        XCTAssertGreaterThanOrEqual(shown ?? 0, 2)
        XCTAssertLessThan(shown ?? 99, 2.1)
    }

    func testNoWordsWhileMakingProgress() {
        var p = GuidePlanner()
        for k in 0..<120 {
            let t = Double(k) / 30
            let x = 0.75 - 0.0015 * CGFloat(k)
            let out = p.update(.init(time: t, frame: CGRect(x: x, y: 0.4, width: 0.2, height: 0.2), zoom: 1, floorZoom: 1, maxZoom: 1))
            XCTAssertFalse(out.showWords, "words at \(t) s although getting closer")
        }
    }

    func testLocksCentredAndFullAndHoldsThroughSmallDrift() {
        var p = GuidePlanner()
        let out = p.update(.init(time: 0, frame: CGRect(x: 0.12, y: 0.1, width: 0.76, height: 0.8), zoom: 4, floorZoom: 1, maxZoom: 6))
        XCTAssertTrue(out.locked)
        XCTAssertTrue(out.justLocked)
        let drift = p.update(.init(time: 0.1, frame: CGRect(x: 0.2, y: 0.1, width: 0.76, height: 0.8), zoom: 4, floorZoom: 1, maxZoom: 6))
        XCTAssertTrue(drift.locked, "0.08 off-centre is within the unlock margin")
        XCTAssertFalse(drift.justLocked)
        let away = p.update(.init(time: 0.2, frame: CGRect(x: 0.28, y: 0.1, width: 0.7, height: 0.8), zoom: 4, floorZoom: 1, maxZoom: 6))
        XCTAssertFalse(away.locked)
    }

    func testZoomNeverBelowWhereYouPickedOrAboveTheMax() {
        var p = GuidePlanner()
        let big = p.update(.init(time: 0, frame: CGRect(x: -0.2, y: -0.2, width: 1.4, height: 1.4), zoom: 2, floorZoom: 2, maxZoom: 6))
        XCTAssertGreaterThanOrEqual(big.zoom, 2)
        XCTAssertEqual(big.cue, .back)
        var q = GuidePlanner()
        var zoom: CGFloat = 5.9
        for k in 0..<30 {
            zoom = q.update(.init(time: Double(k) / 30, frame: CGRect(x: 0.49, y: 0.49, width: 0.02, height: 0.02),
                                  zoom: zoom, floorZoom: 1, maxZoom: 6)).zoom
        }
        XCTAssertLessThanOrEqual(zoom, 6)
    }

    func testAtTheLongestLensItSaysStepCloser() {
        var p = GuidePlanner()
        let out = p.update(.init(time: 0, frame: CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1), zoom: 6, floorZoom: 1, maxZoom: 6))
        XCTAssertTrue(out.locked, "at the zoom limit, centred is enough")
        var q = GuidePlanner()
        let off = q.update(.init(time: 0, frame: CGRect(x: 0.6, y: 0.45, width: 0.1, height: 0.1), zoom: 6, floorZoom: 1, maxZoom: 6))
        XCTAssertEqual(off.cue, .right)
    }

    /// Hand shake at long zoom pushes the locked frame a hair over the edge: still locked, and
    /// the photo is that framing slid back inside, not the whole view.
    func testShakeOverTheEdgeKeepsTheLockAndTheFraming() {
        var p = GuidePlanner()
        XCTAssertTrue(p.update(.init(time: 0, frame: CGRect(x: 0.03, y: 0.08, width: 0.94, height: 0.84), zoom: 5,
                                     floorZoom: 1, maxZoom: 6)).locked)
        let shaken = CGRect(x: 0.08, y: 0.08, width: 0.94, height: 0.84)   // 0.02 over the right edge.
        XCTAssertTrue(p.update(.init(time: 0.03, frame: shaken, zoom: 5, floorZoom: 1, maxZoom: 6)).locked)
        XCTAssertTrue(GuidePlanner.nearlyWhole(shaken))
        let photo = GuidePlanner.inside(shaken)
        XCTAssertEqual(photo.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(photo.width, shaken.width, accuracy: 1e-9, "same framing, not the whole view")
        XCTAssertFalse(GuidePlanner.nearlyWhole(CGRect(x: 0.3, y: 0.1, width: 0.94, height: 0.8)), "far over: whole view")
    }

    func testWholeTargetInView() {
        XCTAssertTrue(GuidePlanner.whole(CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)))
        XCTAssertFalse(GuidePlanner.whole(CGRect(x: 0.7, y: 0.1, width: 0.5, height: 0.5)))
        XCTAssertTrue(GuidePlanner.whole(CGRect(x: -0.004, y: 0, width: 1.0, height: 1.0)), "a hair over is fine")
    }

    func testFitFactorKeepsTheMargin() {
        let p = GuidePlanner()
        let f = CGRect(x: 0.6, y: 0.4, width: 0.2, height: 0.2)
        let k = p.fitFactor(f)
        let zoomed = TargetLock.zoomed(f, by: k)
        XCTAssertEqual(zoomed.maxX, 0.96, accuracy: 1e-6)
    }
}

final class GuideHelpersTests: XCTestCase {
    func testAppearanceIgnoresBrightnessChanges() {
        var rng = SeededRandom(seed: 5)
        let cells = (0..<36).map { _ in 60 + rng.next() * 120 }
        let a = Appearance.signature(cells: cells)!
        let brighter = Appearance.signature(cells: cells.map { $0 * 1.3 + 20 })!
        XCTAssertEqual(Appearance.similarity(a, brighter) ?? 0, 1, accuracy: 1e-4)
        let inverted = Appearance.signature(cells: cells.map { 255 - $0 })!
        XCTAssertEqual(Appearance.similarity(a, inverted) ?? 1, 0, accuracy: 1e-4)
        let other = Appearance.signature(cells: (0..<36).map { _ in 60 + rng.next() * 120 })!
        XCTAssertLessThan(Appearance.similarity(a, other) ?? 1, 0.8, "a different pattern isn't a match")
    }

    func testFlatPatchCantBeCompared() {
        let flat = Appearance.signature(cells: [Double](repeating: 128, count: 36))!
        XCTAssertNil(Appearance.similarity(flat, flat))
        XCTAssertNil(Appearance.signature(cells: [1, 2, 3]))
    }

    func testGyroLearnsTheDirection() {
        var g = GyroShift(angle: 90)
        XCTAssertEqual(g.gain.x, 1)
        for _ in 0..<20 { g.learn(raw: (dx: 0.01, dy: -0.01), observed: (dx: -0.01, dy: 0.01)) }
        XCTAssertEqual(g.gain.x, -1, accuracy: 1e-6)
        XCTAssertEqual(g.gain.y, -1, accuracy: 1e-6)
        let s = g.shift(raw: (dx: 0.02, dy: 0))
        XCTAssertEqual(Double(s.dx), -0.02, accuracy: 1e-6)
    }

    func testGyroIgnoresTinyTurns() {
        var g = GyroShift(angle: 90)
        for _ in 0..<50 { g.learn(raw: (dx: 0.001, dy: 0.001), observed: (dx: 0.05, dy: 0.05)) }
        XCTAssertEqual(g.gain.x, 1)
        XCTAssertEqual(GyroShift(angle: 0).gain.x, 0, "landscape: learns before it trusts the gyro")
        let r = GyroShift.raw(rx: 0.1, ry: 0.2, fovX: 1, fovY: 1.25, angle: 90)
        XCTAssertEqual(r.dx, 0.2, accuracy: 1e-9)
        XCTAssertEqual(r.dy, 0.08, accuracy: 1e-9)
    }

    func testOneEuroSmoothsJitterButFollowsRealMoves() {
        var f = OneEuroFilter(minCutoff: 1.2, beta: 4)
        var rng = SeededRandom(seed: 2)
        var outputs: [Double] = []
        for k in 0..<60 { outputs.append(f.filter(0.5 + rng.gaussian() * 0.01, time: Double(k) / 30)) }
        let tail = outputs.suffix(30)
        let mean = tail.reduce(0, +) / Double(tail.count)
        let sd = (tail.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(tail.count)).squareRoot()
        XCTAssertLessThan(sd, 0.006, "still jittery (input jitter is 0.01)")
        var last = 0.0
        for k in 60..<70 { last = f.filter(0.8, time: Double(k) / 30) }
        XCTAssertGreaterThan(last, 0.75, "lags behind a real move")
    }

    func testSmoothedRectFollowsAZoomWithoutLag() {
        var s = SmoothedRect()
        let r = CGRect(x: 0.6, y: 0.3, width: 0.1, height: 0.1)
        for k in 0..<30 { _ = s.filter(r, time: Double(k) / 30) }
        s.zoom(by: 2)
        let after = s.filter(TargetLock.zoomed(r, by: 2), time: 1.0)
        XCTAssertEqual(after.minX, 0.7, accuracy: 0.002)
        XCTAssertEqual(after.width, 0.2, accuracy: 0.002)
    }

    func testGuideLineStopsBeforeTheSubject() {
        let subject = CGRect(x: 250, y: 100, width: 60, height: 120)
        let line = GuideLine.segment(from: CGPoint(x: 200, y: 260), toward: CGPoint(x: 280, y: 160), avoiding: subject)
        XCTAssertNotNil(line)
        XCTAssertFalse(subject.insetBy(dx: -9, dy: -9).contains(line!.end), "the arrow covers the subject")
        XCTAssertNil(GuideLine.segment(from: CGPoint(x: 280, y: 160), toward: CGPoint(x: 281, y: 161), avoiding: subject),
                     "no line when you're already on it")
    }

    /// A brief wobble (unsure for half a second) keeps the lock: no "Looking for it…", no second chime.
    func testABriefWobbleKeepsTheLock() {
        var p = GuidePlanner()
        let centred = CGRect(x: 0.12, y: 0.1, width: 0.76, height: 0.8)
        XCTAssertTrue(p.update(.init(time: 0, frame: centred, zoom: 4, floorZoom: 1, maxZoom: 6)).justLocked)
        for k in 1...15 {
            let out = p.update(.init(time: Double(k) / 30, frame: centred, zoom: 4, floorZoom: 1, maxZoom: 6, tracking: false))
            XCTAssertTrue(out.locked, "dropped the lock on a wobble")
            XCTAssertEqual(out.zoom, 4, accuracy: 1e-6, "zoomed during a wobble")
        }
        let back = p.update(.init(time: 0.6, frame: centred, zoom: 4, floorZoom: 1, maxZoom: 6))
        XCTAssertTrue(back.locked)
        XCTAssertFalse(back.justLocked, "would play the lock again")
        let lost = p.update(.init(time: 1.7, frame: centred, zoom: 4, floorZoom: 1, maxZoom: 6, tracking: false, lost: true))
        XCTAssertFalse(lost.locked)
    }
}
