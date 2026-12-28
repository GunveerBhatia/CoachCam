import XCTest
@testable import CoachCam

final class ShotPlannerTests: XCTestCase {
    // Full-body person on the left, a sign to the right.
    private let person = subject(1, .person, x: 0.15, y: 0.35, w: 0.15, h: 0.4)
    private let sign = subject(2, .object, x: 0.6, y: 0.3, w: 0.14, h: 0.14)   // 2% of the picture.

    // MARK: Which shots

    func testPersonAndSignGiveBothThenPersonThenSign() {
        let shots = ShotPlanner().rawShots([person, sign])
        XCTAssertEqual(shots.map(\.id), ["1+2", "1", "2"])
        XCTAssertTrue(shots[0].subjects.contains { $0.kind == .person }, "the first shot always includes the person")
    }

    /// Owner's test: the three options give three different framed photos.
    func testThreeOptionsAreThreeDifferentPhotos() {
        let shots = ShotPlanner().rawShots([person, sign])
        XCTAssertEqual(shots.count, 3)
        for a in 0..<shots.count {
            for b in (a + 1)..<shots.count {
                XCTAssertLessThan(shots[a].shownFrame.iou(shots[b].shownFrame), 0.9, "shots \(a) and \(b) are the same photo")
            }
        }
        for shot in shots {
            XCTAssertTrue(shot.shownFrame.contains(shot.focus.insetBy(dx: 0.001, dy: 0.001))
                          || shot.frame == nil, "frame must contain its subject")
        }
    }

    func testSinglePersonIsOneShot() {
        let shots = ShotPlanner().rawShots([person])
        XCTAssertEqual(shots.map(\.id), ["1"])
    }

    func testSimilarPeopleGiveGroupThenEach() {
        let other = subject(3, .person, x: 0.55, y: 0.33, w: 0.16, h: 0.42)   // Similar size.
        let shots = ShotPlanner().rawShots([person, other])
        XCTAssertEqual(shots.first?.subjects.count, 2)
        XCTAssertEqual(shots.count, 3)
    }

    func testObjectInsideThePersonIsNotInteresting() {
        let bag = subject(4, .object, x: 0.18, y: 0.5, w: 0.1, h: 0.1)
        XCTAssertEqual(ShotPlanner().rawShots([person, bag]).map(\.id), ["1"])
    }

    func testHugeOrTinyThingsAreNotInteresting() {
        let wall = subject(5, .object, x: 0.5, y: 0, w: 0.5, h: 0.9)
        let speck = subject(6, .object, x: 0.8, y: 0.1, w: 0.05, h: 0.05)
        XCTAssertEqual(ShotPlanner().rawShots([person, wall, speck]).map(\.id), ["1"])
    }

    func testLandscapeIsTheFullPhoto() {
        let shots = ShotPlanner().rawShots([.scene(confidence: 0.8)])
        XCTAssertEqual(shots.map(\.id), ["scene"])
        XCTAssertNil(shots.first?.frame)
    }

    func testNothingClearGivesNoShot() {
        let speck = subject(6, .object, x: 0.8, y: 0.1, w: 0.1, h: 0.1)
        XCTAssertTrue(ShotPlanner().rawShots([speck]).isEmpty)
        XCTAssertTrue(ShotPlanner().rawShots([]).isEmpty)
    }

    // MARK: Stability, choosing, selecting

    func testShotsDoNotFlipOnABriefChange() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        XCTAssertEqual(p.shots.count, 3)
        p.update([person], time: 0.125)         // Sign missed for a moment.
        XCTAssertEqual(p.shots.count, 3)
        p.update([person, sign], time: 0.25)
        XCTAssertEqual(p.shots.count, 3)
        p.update([person], time: 0.375)
        p.update([person], time: 0.875)         // Gone for 0.5 s: now it changes.
        XCTAssertEqual(p.shots.map(\.id), ["1"])
    }

    func testYourChoiceStaysAsYouMove() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        p.choose(index: 2)
        XCTAssertEqual(p.current?.id, "2")
        var moved = person, movedSign = sign
        moved.box.origin.x += 0.05
        movedSign.box.origin.x += 0.05
        p.update([moved, movedSign], time: 0.125)
        XCTAssertEqual(p.current?.id, "2")
    }

    func testTapSelectsAndKeepsTheSubjectUntilGone() {
        var p = ShotPlanner()
        p.update([person, sign], time: 0)
        XCTAssertTrue(p.pin(at: CGPoint(x: 0.65, y: 0.35), among: [person, sign], time: 0))
        XCTAssertEqual(p.shots.map(\.id), ["2"])
        p.update([person, sign], time: 0.5)
        XCTAssertEqual(p.current?.id, "2")
        p.update([person], time: 1.0)            // Sign briefly gone: still selected.
        XCTAssertEqual(p.current?.id, "2")
        p.update([person], time: 2.1)            // Gone over 1 s: released.
        XCTAssertFalse(p.isPinned)
    }

    func testTapOnEmptySpaceDoesNotSelect() {
        var p = ShotPlanner()
        p.update([person], time: 0)
        XCTAssertFalse(p.pin(at: CGPoint(x: 0.9, y: 0.9), among: [person], time: 0))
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
        XCTAssertFalse(result.tooSmall)
    }

    func testWaistUpPortraitIsTheFullPhoto() {
        let person = CGRect(x: 0.25, y: 0.12, width: 0.5, height: 0.88)
        XCTAssertNil(FrameComposer.compose(person, isPerson: true).rect)
    }

    func testTinySubjectIsNotCroppedTooFar() {
        let bird = CGRect(x: 0.5, y: 0.5, width: 0.04, height: 0.04)
        let result = FrameComposer.compose(bird, isPerson: false)
        XCTAssertTrue(result.tooSmall, "asks you to move closer")
        XCTAssertGreaterThanOrEqual(result.rect?.height ?? 0, 0.55 - 1e-6, "never smaller than 55% of the photo")
    }

    func testFrameStaysInsideThePhoto() {
        for box in [CGRect(x: 0, y: 0, width: 0.2, height: 0.3), CGRect(x: 0.85, y: 0.7, width: 0.15, height: 0.3)] {
            if let r = FrameComposer.compose(box, isPerson: false).rect {
                XCTAssertGreaterThanOrEqual(r.minX, -1e-6)
                XCTAssertGreaterThanOrEqual(r.minY, -1e-6)
                XCTAssertLessThanOrEqual(r.maxX, 1 + 1e-6)
                XCTAssertLessThanOrEqual(r.maxY, 1 + 1e-6)
            }
        }
    }
}
