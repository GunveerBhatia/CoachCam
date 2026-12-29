import CoreGraphics
import XCTest
@testable import CoachCam

final class AutoSweepTests: XCTestCase {
    private func o(_ id: Int, _ kind: ShotOption.Kind, score: Double, lens: CGFloat = 2) -> ShotOption {
        ShotOption(id: id, kind: kind, rect: CGRect(x: 0.1 * CGFloat(id), y: 0.3, width: 0.25, height: 0.25),
                   lens: lens, score: score, subjectKind: kind == .subject ? .person : nil)
    }

    func testPlansWideSubjectDetailLightInOrder() {
        let plan = AutoSweep.plan([o(1, .light, score: 0.5), o(2, .subject, score: 0.9), o(3, .wide, score: 0.6),
                                   o(4, .detail, score: 0.55), o(5, .subject, score: 0.7)])
        XCTAssertEqual(plan.map(\.kind), [.wide, .subject, .detail, .light])
        XCTAssertEqual(plan[1].id, 2, "the best subject")
    }

    func testABoringSceneGivesFewerShots() {
        XCTAssertEqual(AutoSweep.plan([o(1, .wide, score: 0.5)]).count, 1)
        XCTAssertTrue(AutoSweep.plan([]).isEmpty)
    }

    func testTwoSubjectsFillASmallSet() {
        let plan = AutoSweep.plan([o(1, .subject, score: 0.9), o(2, .subject, score: 0.7), o(3, .wide, score: 0.5)])
        XCTAssertEqual(plan.map(\.id), [3, 1, 2])
    }

    func testWords() {
        let plan = [o(1, .wide, score: 1), o(2, .subject, score: 1), o(3, .light, score: 1)]
        XCTAssertEqual(AutoSweep.words(for: plan[0], index: 0, count: 3), "First, the whole place")
        XCTAssertEqual(AutoSweep.words(for: plan[1], index: 1, count: 3), "Now the person")
        XCTAssertEqual(AutoSweep.words(for: plan[2], index: 2, count: 3), "Last, the best light")
    }

    func testShootsOnlyWhenReadyAndSteady() {
        var t = AutoSweep.Trigger()
        XCTAssertFalse(t.update(ready: false, rotationRate: 0, time: 0))
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.05, time: 1))
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.5, time: 1.2), "moving")
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.05, time: 1.3))
        XCTAssertTrue(t.update(ready: true, rotationRate: 0.05, time: 1.65))
    }

    func testASetKeepsAllOrOnlyTheBest() {
        var set = AutoSet(saveBestOnly: true)
        set.shot(tap: 1, score: 0.6)
        set.shot(tap: 2, score: 0.9)
        set.shot(tap: 3, score: 0.7)
        XCTAssertTrue(set.arrived(tap: 1, id: "a"))
        XCTAssertTrue(set.arrived(tap: 2, id: "b"))
        XCTAssertFalse(set.arrived(tap: 9, id: "x"), "your own photo isn't part of the set")
        set.end()
        XCTAssertFalse(set.complete, "waits for every photo")
        set.arrived(tap: 3, id: "c")
        XCTAssertTrue(set.complete)
        XCTAssertEqual(set.best, "b")
        XCTAssertEqual(Set(set.discard), ["a", "c"])

        var all = AutoSet(saveBestOnly: false)
        all.shot(tap: 1, score: 0.5)
        all.arrived(tap: 1, id: "a")
        all.end()
        XCTAssertTrue(all.discard.isEmpty)
    }

    func testAFailedCaptureDoesntHoldUpTheSet() {
        var set = AutoSet(saveBestOnly: true)
        set.shot(tap: 1, score: 0.5)
        set.shot(tap: 2, score: 0.8)
        set.arrived(tap: 1, id: "a")
        set.end()
        set.failed(tap: 2)
        XCTAssertTrue(set.complete)
        XCTAssertEqual(set.best, "a")
        XCTAssertTrue(set.discard.isEmpty, "never throw away the only photo")
    }

    func testWaitsBrieflyForEyesAndStillness() {
        var t = AutoSweep.Trigger()
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.05, subjectOK: false, time: 0))
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.05, subjectOK: false, time: 0.4), "eyes closed: waits")
        XCTAssertTrue(t.update(ready: true, rotationRate: 0.05, subjectOK: true, time: 0.5), "eyes open: shoots")
        var u = AutoSweep.Trigger()
        _ = u.update(ready: true, rotationRate: 0.05, subjectOK: false, time: 0)
        XCTAssertTrue(u.update(ready: true, rotationRate: 0.05, subjectOK: false, time: 1.05), "never hangs")
    }

    func testABlurredPhotoDoesntWin() {
        var set = AutoSet(saveBestOnly: true)
        set.shot(tap: 1, score: 0.9)
        set.shot(tap: 2, score: 0.7)
        set.arrived(tap: 1, id: "blurred", sharpness: 2)
        set.arrived(tap: 2, id: "sharp", sharpness: 10)
        set.end()
        XCTAssertEqual(set.best, "sharp")
    }
}
