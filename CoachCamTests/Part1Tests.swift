import CoreGraphics
import XCTest
@testable import CoachCam

/// Spec v5 Part 1: a set never repeats a photo, no corner close-ups, a quicker Auto trigger.
final class Part1SetTests: XCTestCase {
    private let whole = CGRect(x: 0, y: 0, width: 1, height: 1)

    private func o(_ kind: ShotOption.Kind, _ rect: CGRect, lens: CGFloat, subject: Int? = 1, score: Double,
                   notes: String = "", texture: Double = 0) -> ShotOption {
        ShotOption(kind: kind, rect: rect, lens: lens, score: score, subjectID: subject, notes: notes, texture: texture)
    }

    /// Different = overlapping less than half, or a clearly different lens (≥ 1.4× wider).
    func testClearlyDifferent() {
        let a = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        XCTAssertFalse(SetPlanner.clearlyDifferent(a, a), "the same frame")
        XCTAssertFalse(SetPlanner.clearlyDifferent(a, a.offsetBy(dx: 0.05, dy: 0)), "nudged a little")
        XCTAssertTrue(SetPlanner.clearlyDifferent(a, a.offsetBy(dx: 0.4, dy: 0)), "somewhere else")
        XCTAssertTrue(SetPlanner.clearlyDifferent(a, a.insetBy(dx: 0.125, dy: 0.125)), "twice the lens")
        XCTAssertFalse(SetPlanner.clearlyDifferent(a, a.insetBy(dx: 0.02, dy: 0.02)), "barely tighter")
        XCTAssertTrue(SetPlanner.clearlyDifferent(whole, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)))
    }

    /// A step whose only frame repeats a taken one has nothing to offer; the whole view again
    /// counts as taken once the whole view was shot: FindCamera skips that step.
    func testADuplicateStepIsSkippedNotReshot() {
        let subjectFrame = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let c = [o(.wide, whole, lens: 0.5, score: 0.7), o(.subject, subjectFrame, lens: 1, score: 0.8)]
        XCTAssertEqual(SetPlanner.frame(for: .subject, subject: 1, candidates: c)?.rect, subjectFrame)
        // Already taken (nudged by hand shake): nothing new for this step.
        let taken = [whole, subjectFrame.offsetBy(dx: 0.03, dy: 0.02)]
        XCTAssertNil(SetPlanner.frame(for: .subject, subject: 1, candidates: c, avoid: taken))
        XCTAssertTrue(SetPlanner.wholeViewTaken(taken), "the whole view would repeat the first photo: skip")
        XCTAssertFalse(SetPlanner.wholeViewTaken([]))
        XCTAssertFalse(SetPlanner.wholeViewTaken([subjectFrame]))
        // A different detail is still offered.
        let detail = CGRect(x: 0.35, y: 0.35, width: 0.18, height: 0.18)
        let more = c + [o(.detail, detail, lens: 3, score: 0.6)]
        XCTAssertEqual(SetPlanner.frame(for: .detail, subject: 1, candidates: more, avoid: taken)?.rect, detail)
    }

    /// A frame taken zoomed in, as seen from the wide view after zooming back out.
    func testTakenFrameInTheWideView() {
        let r = SetPlanner.inWideView(whole, zoom: 2, wideZoom: 0.5)
        XCTAssertEqual(r.width, 0.25, accuracy: 1e-6)
        XCTAssertEqual(r.midX, 0.5, accuracy: 1e-6)
        XCTAssertEqual(SetPlanner.inWideView(whole, zoom: 0.5, wideZoom: 0.5), whole)
    }

    /// Auto's detail is of the subject's middle, never a corner of it.
    func testTheDetailStepNeverPicksACorner() {
        let corner = o(.detail, CGRect(x: 0, y: 0, width: 0.2, height: 0.2), lens: 3, score: 0.9, notes: "texture 30, off its middle")
        let middle = o(.detail, CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), lens: 3, score: 0.6)
        XCTAssertEqual(SetPlanner.frame(for: .detail, subject: 1, candidates: [corner, middle])?.rect, middle.rect)
    }

    /// The new angle shoots only after a real move; without one it gives up (the step is skipped).
    func testTheAngleNeedsARealMove() {
        var still = SetPlanner.AngleTrigger()
        var fired = false
        for k in 0...150 {
            if still.update(time: Double(k) * 0.1, turnX: 0, turnY: 0, rotationRate: 0.05) { fired = true }
        }
        XCTAssertFalse(fired, "never the same view again")
        XCTAssertTrue(still.expired(time: 15), "never hangs: skipped")
        var moved = SetPlanner.AngleTrigger()
        XCTAssertFalse(moved.update(time: 0, turnX: 0, turnY: 0, rotationRate: 0.05))
        XCTAssertFalse(moved.update(time: 1, turnX: 0.3, turnY: 0, rotationRate: 0.6))
        XCTAssertFalse(moved.update(time: 1.2, turnX: 0.3, turnY: 0, rotationRate: 0.05))
        XCTAssertTrue(moved.update(time: 1.8, turnX: 0.3, turnY: 0, rotationRate: 0.05))
    }

    /// Lined up and steady for 0.15 s (same gyro limit) is enough.
    func testTheAutoTriggerIsQuicker() {
        var t = AutoSweep.Trigger()
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.05, time: 0))
        XCTAssertFalse(t.update(ready: true, rotationRate: 0.05, time: 0.1))
        XCTAssertTrue(t.update(ready: true, rotationRate: 0.05, time: 0.16))
        var shaky = AutoSweep.Trigger()
        _ = shaky.update(ready: true, rotationRate: 0.2, time: 0)
        XCTAssertFalse(shaky.update(ready: true, rotationRate: 0.2, time: 1), "the gyro limit is unchanged")
    }
}

final class Part1MiddleTests: XCTestCase {
    private func o(_ kind: ShotOption.Kind, _ rect: CGRect, lens: CGFloat, score: Double, notes: String = "",
                   texture: Double = 0) -> ShotOption {
        ShotOption(kind: kind, rect: rect, lens: lens, score: score, subjectID: 1, notes: notes, texture: texture)
    }

    /// "On its middle": the subject's centre in the frame's central half.
    func testOnItsMiddle() {
        let box = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)   // centre 0.5, 0.5
        XCTAssertTrue(ShotFinder.onItsMiddle(CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), subject: box))
        XCTAssertTrue(ShotFinder.onItsMiddle(CGRect(x: 0.36, y: 0.36, width: 0.2, height: 0.2), subject: box))
        // The centre is inside the frame, but in its corner: a corner close-up.
        XCTAssertFalse(ShotFinder.onItsMiddle(CGRect(x: 0.46, y: 0.46, width: 0.2, height: 0.2), subject: box))
        XCTAssertFalse(ShotFinder.onItsMiddle(CGRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2), subject: box))
    }

    /// A corner close-up is never first and never on offer, however well it scores.
    func testACornerCloseUpIsNeverFirstOrOffered() {
        let corner = o(.detail, CGRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2), lens: 3, score: 0.95,
                       notes: "texture 30, off its middle", texture: 30)
        let subject = o(.subject, CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), lens: 1, score: 0.6)
        let picks = ShotFinder.choose([corner, subject])
        XCTAssertEqual(picks.first?.kind, .subject)
        XCTAssertFalse(picks.contains { ShotFinder.isOffMiddle($0) }, "never on offer")
    }

    /// A detail is never first while an uncut frame with the whole main subject scores ≥ 0.45, unless
    /// the subject already fills more than 80% of the view.
    func testADetailIsNeverFirstWhileTheWholeSubjectIsGood() {
        let box = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.5)
        let input = ShotFinder.Input(subjects: [StableSubject(id: 1, kind: .object, box: box, confidence: 1, eyesOpen: nil, speed: 0)],
                                     zoom: 0.5, lenses: [0.5, 1, 2, 4])
        let detail = o(.detail, CGRect(x: 0.4, y: 0.45, width: 0.2, height: 0.2), lens: 2.5, score: 0.95, texture: 30)
        let all = o(.subject, CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), lens: 0.8, score: 0.5)
        XCTAssertEqual(ShotFinder.choose([detail, all], input: input).first?.kind, .subject)

        // The cake fills the view: the close-up may come first.
        let big = CGRect(x: 0.02, y: 0.02, width: 0.96, height: 0.94)
        let filled = ShotFinder.Input(subjects: [StableSubject(id: 1, kind: .object, box: big, confidence: 1, eyesOpen: nil, speed: 0)],
                                      zoom: 0.5, lenses: [0.5, 1, 2, 4])
        let wide = o(.wide, CGRect(x: 0, y: 0, width: 1, height: 1), lens: 0.5, score: 0.4)
        XCTAssertEqual(ShotFinder.choose([detail, wide], input: filled).first?.kind, .detail)
    }
}

final class Part1WordsTests: XCTestCase {
    func testAutoHint() {
        XCTAssertEqual(FindCamera.optionsHint(auto: true), "Press once for a full set.")
        XCTAssertEqual(FindCamera.optionsHint(auto: false), "Tap a dot, or just press")
    }

    func testLogTags() {
        XCTAssertEqual(ShotLog.tagged(.see, "x"), "[SEE] x")
        XCTAssertEqual(ShotLog.tagged(.understand, "x"), "[UNDERSTAND] x")
        XCTAssertEqual(ShotLog.tagged(.choose, "x"), "[CHOOSE] x")
        XCTAssertEqual(ShotLog.tagged(.guide, "x"), "[GUIDE] x")
        XCTAssertEqual(ShotLog.tagged(.capture, "x"), "[CAPTURE] x")
    }

    func testPhotoTimingLine() {
        var t = ShotTiming(number: 1, tap: 10)
        t.queued = 10.01
        let line = ShootScreen.timingLine(t, exposureDone: 10.11, savedAt: 10.5)
        XCTAssertTrue(line.contains("tap→capture call 10 ms"), line)
        XCTAssertTrue(line.contains("capture→exposure done 100 ms"), line)
        XCTAssertTrue(line.contains("exposure→file saved 390 ms"), line)
        XCTAssertTrue(ShootScreen.timingLine(t, exposureDone: nil, savedAt: 10.5).contains("exposure done ?"))
    }
}
