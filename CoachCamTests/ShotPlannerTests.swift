import XCTest
@testable import CoachCam

final class ShotPlannerTests: XCTestCase {
    // Full-body person on the left, a sign to the right.
    private let person = subject(1, .person, x: 0.15, y: 0.35, w: 0.15, h: 0.4)
    private let sign = subject(2, .object, x: 0.6, y: 0.3, w: 0.14, h: 0.14)

    private func thing(_ id: Int, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, contrast: Double,
                       confidence: Double = 0.75) -> StableSubject {
        var s = subject(id, .object, x: x, y: y, w: w, h: h, confidence: confidence)
        s.contrast = contrast
        s.luma = 0.5
        return s
    }

    // MARK: Which options (owner's test scenes)

    /// Person by a sign: both, person only, sign only.
    func testPersonBySignGivesThreeOptions() {
        let shots = ShotPlanner().rawShots([person, sign])
        XCTAssertEqual(shots.map(\.id), ["1+2", "1", "2"])
        XCTAssertTrue(shots[0].subjects.contains { $0.kind == .person }, "the first option includes the person")
    }

    /// Outdoors (the scene detector on), the scene must not push out "sign only".
    func testPersonBySignOutdoorsKeepsSignOnly() {
        let shots = ShotPlanner().rawShots([person, sign, .scene(confidence: 0.9)])
        XCTAssertEqual(shots.map(\.id), ["1+2", "1", "2"])
    }

    func testThreeOptionsAreThreeDifferentPhotos() {
        let all = [person, sign]
        let planner = ShotPlanner()
        let shots = planner.rawShots(all)
        XCTAssertEqual(shots.count, 3)
        for a in 0..<shots.count {
            for b in (a + 1)..<shots.count {
                XCTAssertFalse(planner.samePhoto(shots[a], shots[b], among: all), "options \(a) and \(b) are the same photo")
            }
            XCTAssertTrue(shots[a].shownFrame.insetBy(dx: -0.001, dy: -0.001).contains(shots[a].focus), "frame holds its subject")
        }
        // "Person only" leaves the sign out; "sign only" leaves the person out.
        XCTAssertLessThan(sign.box.fractionInside(shots[1].shownFrame), 0.05)
        XCTAssertLessThan(person.box.fractionInside(shots[2].shownFrame), 0.05)
    }

    /// A stranger next to a sign: the app never guesses who's posing, so the same three, and
    /// "sign only" leaves the stranger out.
    func testStrangerBySignGivesTheSameThreeAndSignOnlyLeavesThemOut() {
        let stranger = subject(5, .person, x: 0.62, y: 0.42, w: 0.1, h: 0.3)
        let shopSign = subject(6, .object, x: 0.3, y: 0.25, w: 0.18, h: 0.1)
        let shots = ShotPlanner().rawShots([stranger, shopSign])
        XCTAssertEqual(shots.count, 3)
        XCTAssertEqual(shots.last?.id, "6")
        XCTAssertLessThan(stranger.box.fractionInside(shots.last!.shownFrame), 0.05)
    }

    /// A road with a distant pole at 0.5×: the pole is an option (the lenses can reach it),
    /// and the wide scene is offered too but doesn't hide it.
    func testRoadWithDistantPoleOffersThePoleBeforeTheScene() {
        let pole = thing(7, x: 0.82, y: 0.32, w: 0.02, h: 0.09, contrast: 0.3, confidence: 0.8)
        let shots = ShotPlanner().rawShots([pole, .scene(confidence: 0.6)], zoomRoom: 10)
        XCTAssertEqual(shots.first?.id, "7", "\(shots.map(\.id))")
        XCTAssertEqual(shots.last?.id, "scene")
        XCTAssertNotNil(shots.first?.frame)
        XCTAssertLessThan(shots.first!.frame!.height, 0.2, "a small frame: the camera zooms to it")
    }

    func testPoleBeyondTheLensesIsNotOffered() {
        let speck = thing(7, x: 0.82, y: 0.32, w: 0.01, h: 0.03, contrast: 0.3, confidence: 0.8)
        XCTAssertTrue(ShotPlanner().rawShots([speck], zoomRoom: 2).isEmpty)
    }

    func testACarIsOneFramedOption() {
        let car = thing(8, x: 0.3, y: 0.5, w: 0.4, h: 0.2, contrast: 0.2, confidence: 0.8)
        let shots = ShotPlanner().rawShots([car])
        XCTAssertEqual(shots.map(\.id), ["8"])
        XCTAssertNotNil(shots.first?.frame, "always a 4:5 frame, never the whole photo")
    }

    /// A cluttered room at 0.5×: at most 3 options, all different, no boring blobs.
    func testClutteredRoomGivesAtMostThreeDifferentOptions() {
        var all: [StableSubject] = []
        let spots: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)] = [
            (0.05, 0.1, 0.12, 0.1, 0.25), (0.3, 0.12, 0.1, 0.12, 0.2), (0.6, 0.1, 0.15, 0.1, 0.01),
            (0.1, 0.5, 0.2, 0.15, 0.15), (0.45, 0.45, 0.12, 0.12, 0.02), (0.7, 0.5, 0.12, 0.2, 0.3),
            (0.2, 0.75, 0.1, 0.1, 0.12), (0.6, 0.8, 0.15, 0.1, 0.18)
        ]
        for (i, s) in spots.enumerated() { all.append(thing(20 + i, x: s.0, y: s.1, w: s.2, h: s.3, contrast: s.4)) }
        let planner = ShotPlanner()
        let shots = planner.rawShots(all)
        XCTAssertLessThanOrEqual(shots.count, 3)
        XCTAssertGreaterThan(shots.count, 0)
        XCTAssertFalse(shots.contains { $0.id == "22" || $0.id == "24" }, "flat, boring things are dropped")
        for a in 0..<shots.count {
            for b in (a + 1)..<shots.count { XCTAssertFalse(planner.samePhoto(shots[a], shots[b], among: all)) }
        }
    }

    func testWideSceneNeverHidesAStrongSubject() {
        let statue = thing(9, x: 0.4, y: 0.3, w: 0.15, h: 0.3, contrast: 0.3, confidence: 0.85)
        let shots = ShotPlanner().rawShots([.scene(confidence: 0.9), statue])
        XCTAssertEqual(shots.first?.id, "9")
        XCTAssertTrue(shots.contains { $0.id == "scene" })
    }

    func testLandscapeAloneIsTheWholeView() {
        let shots = ShotPlanner().rawShots([.scene(confidence: 0.8)])
        XCTAssertEqual(shots.map(\.id), ["scene"])
        XCTAssertNil(shots.first?.frame)
    }

    func testSinglePersonIsOneOption() {
        XCTAssertEqual(ShotPlanner().rawShots([person]).map(\.id), ["1"])
    }

    func testSimilarPeopleGiveGroupThenEach() {
        let other = subject(3, .person, x: 0.55, y: 0.33, w: 0.16, h: 0.42)
        let shots = ShotPlanner().rawShots([person, other])
        XCTAssertEqual(shots.first?.subjects.count, 2)
        XCTAssertEqual(shots.count, 3)
    }

    func testObjectInsideThePersonIsNotInteresting() {
        let bag = subject(4, .object, x: 0.18, y: 0.5, w: 0.1, h: 0.1)
        XCTAssertEqual(ShotPlanner().rawShots([person, bag]).map(\.id), ["1"])
    }

    func testNothingGivesNoOptions() {
        XCTAssertTrue(ShotPlanner().rawShots([]).isEmpty)
    }

    // MARK: Holding still while you decide

    func testOptionsHoldStillThroughBriefMissesAndNewThings() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        let first = p.shots.map(\.id)
        XCTAssertEqual(first.count, 3)
        p.update([person], time: 0.5)                 // Sign missed for a while.
        p.update([person], time: 1.5)
        XCTAssertEqual(p.shots.map(\.id), first, "no reshuffle while it's only briefly missing")
        let bigger = subject(9, .person, x: 0.5, y: 0.2, w: 0.3, h: 0.7)   // Someone new and bigger.
        p.update([person, sign, bigger], time: 1.6)
        p.update([person, sign, bigger], time: 2.0)
        XCTAssertEqual(Array(p.shots.map(\.id).prefix(3)), first, "a new subject never reorders the options")
    }

    /// The tracker gave the same person a new id (they moved fast): the option follows them.
    func testAnOptionFollowsItsSubjectThroughANewTrackID() {
        var p = ShotPlanner()
        p.update([person], time: 0)
        var moved = subject(42, .person, x: 0.17, y: 0.35, w: 0.15, h: 0.4)
        moved.speed = 0.1
        p.update([moved], time: 0.2)
        XCTAssertEqual(p.shots.first?.main.id, 42)
        XCTAssertEqual(p.shots.first?.main.speed, 0.1)
    }

    func testOptionsChangeWhenOneHasBeenGoneTwoSeconds() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        p.update([person], time: 0.5)
        p.update([person], time: 2.6)
        XCTAssertEqual(p.shots.map(\.id), ["1"])
    }

    func testANewOptionJoinsAtTheEndAfterHolding() {
        var p = ShotPlanner()
        p.update([person], time: 0)
        XCTAssertEqual(p.shots.map(\.id), ["1"])
        let pole = thing(7, x: 0.82, y: 0.32, w: 0.03, h: 0.12, contrast: 0.3, confidence: 0.8)
        p.update([person, pole], time: 0.2)
        XCTAssertEqual(p.shots.first?.id, "1")
        p.update([person, pole], time: 2.0)
        XCTAssertEqual(p.shots.first?.id, "1", "the first option stays first")
        XCTAssertGreaterThan(p.shots.count, 1, "the new option joined")
    }

    func testPointingElsewhereGivesFreshOptions() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        let car = thing(8, x: 0.3, y: 0.5, w: 0.4, h: 0.2, contrast: 0.2, confidence: 0.8)
        p.update([car], time: 0.3, pointedElsewhere: true)
        XCTAssertEqual(p.shots.map(\.id), ["8"])
    }

    func testTapPinsTheSubjectYouTapped() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        XCTAssertTrue(p.pin(at: CGPoint(x: 0.65, y: 0.35), among: [person, sign], time: 0))
        XCTAssertEqual(p.shots.map(\.id), ["2"])
        XCTAssertFalse(p.pin(at: CGPoint(x: 0.95, y: 0.95), among: [person, sign], time: 0))
        p.release()
        XCTAssertFalse(p.isPinned)
    }
}

final class FrameComposerTests: XCTestCase {
    private func aspect(_ r: CGRect) -> CGFloat { (r.width * 0.75) / r.height }   // Real width ÷ height.

    func testSmallPersonGetsA4x5FrameWithBreathingRoom() {
        let person = CGRect(x: 0.4, y: 0.3, width: 0.15, height: 0.4)
        let result = FrameComposer.compose(person, isPerson: true)
        guard let r = result.rect else { return XCTFail("expected a frame") }
        XCTAssertEqual(aspect(r), 0.8, accuracy: 0.01)
        XCTAssertTrue(r.contains(person))
        XCTAssertLessThanOrEqual(person.height / r.height, 0.72)
        XCTAssertGreaterThan(person.minY - r.minY, 0.05 * r.height, "headroom above the person")
    }

    /// Build 31 bug: a subject over ~59% of the height gave the whole photo.
    func testLargeSubjectStillGetsA4x5Frame() {
        let person = CGRect(x: 0.2, y: 0.3, width: 0.5, height: 0.62)
        guard let r = FrameComposer.compose(person, isPerson: true).rect else { return XCTFail("whole photo again") }
        XCTAssertEqual(aspect(r), 0.8, accuracy: 0.01)
        XCTAssertTrue(r.insetBy(dx: -0.001, dy: -0.001).contains(person))
    }

    func testWaistUpPortraitGetsTheLargest4x5Frame() {
        let person = CGRect(x: 0.25, y: 0.12, width: 0.5, height: 0.88)
        guard let r = FrameComposer.compose(person, isPerson: true).rect else { return XCTFail("expected a frame") }
        XCTAssertEqual(aspect(r), 0.8, accuracy: 0.01)
        XCTAssertEqual(r.height, 0.9375, accuracy: 0.01)
    }

    func testTinyDistantSignGetsASmallFrameTheZoomFills() {
        let sign = CGRect(x: 0.6, y: 0.3, width: 0.03, height: 0.02)
        guard let r = FrameComposer.compose(sign, isPerson: false).rect else { return XCTFail("expected a frame") }
        XCTAssertLessThan(r.height, 0.1)
        XCTAssertTrue(r.contains(sign))
    }

    func testDoesNotCutAPersonInHalf() {
        let sign = CGRect(x: 0.5, y: 0.3, width: 0.14, height: 0.08)
        let person = CGRect(x: 0.66, y: 0.2, width: 0.15, height: 0.5)
        let result = FrameComposer.compose(sign, isPerson: false, avoid: [.init(box: person, weight: 1)])
        guard let r = result.rect else { return XCTFail("expected a frame") }
        let inside = person.fractionInside(r)
        XCTAssertTrue(inside < 0.05 || inside > 0.95, "person \(Int(inside * 100))% inside: cut in half")
        XCTAssertTrue(r.insetBy(dx: -0.001, dy: -0.001).contains(sign))
    }

    func testOffCentreAndEdgeSubjectsStayInsideTheView() {
        for box in [CGRect(x: 0, y: 0.4, width: 0.1, height: 0.2), CGRect(x: 0.85, y: 0.7, width: 0.15, height: 0.3),
                    CGRect(x: 0.1, y: 0, width: 0.2, height: 0.3)] {
            guard let r = FrameComposer.compose(box, isPerson: false).rect else { return XCTFail("expected a frame") }
            XCTAssertGreaterThanOrEqual(r.minX, -1e-6)
            XCTAssertGreaterThanOrEqual(r.minY, -1e-6)
            XCTAssertLessThanOrEqual(r.maxX, 1 + 1e-6)
            XCTAssertLessThanOrEqual(r.maxY, 1 + 1e-6)
            XCTAssertTrue(r.insetBy(dx: -0.002, dy: -0.002).contains(box), "\(box) not inside \(r)")
        }
    }

    func testLandscapeSubjectGetsA4x5Frame() {
        let wideCar = CGRect(x: 0.1, y: 0.45, width: 0.8, height: 0.2)
        guard let r = FrameComposer.compose(wideCar, isPerson: false).rect else { return XCTFail("expected a frame") }
        XCTAssertEqual(aspect(r), 0.8, accuracy: 0.01)
        XCTAssertTrue(r.insetBy(dx: -0.002, dy: -0.002).contains(wideCar))
    }
}
