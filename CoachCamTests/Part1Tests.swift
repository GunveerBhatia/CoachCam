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

    /// "Step left" without tilting: the picture changes clearly, the gyro barely does. That
    /// counts as a move; hand shake (a few bits) doesn't. No move gives up after 6 s.
    func testAClearPictureChangeCountsAsAMove() {
        var stepped = SetPlanner.AngleTrigger()
        XCTAssertFalse(stepped.update(time: 0, turnX: 0, turnY: 0, rotationRate: 0.05, imageChange: 0))
        XCTAssertFalse(stepped.update(time: 1, turnX: 0.02, turnY: 0, rotationRate: 0.3, imageChange: 22), "still moving")
        XCTAssertTrue(stepped.moved)
        XCTAssertFalse(stepped.update(time: 1.2, turnX: 0.02, turnY: 0, rotationRate: 0.05, imageChange: 22))
        XCTAssertTrue(stepped.update(time: 1.8, turnX: 0.02, turnY: 0, rotationRate: 0.05, imageChange: 22), "moved, then held")
        var shake = SetPlanner.AngleTrigger()
        var fired = false
        for k in 0...70 {
            if shake.update(time: Double(k) * 0.1, turnX: 0.01, turnY: 0, rotationRate: 0.05, imageChange: 6) { fired = true }
        }
        XCTAssertFalse(fired, "a few bits of hand shake are not a move")
        XCTAssertFalse(shake.expired(time: 5.9))
        XCTAssertTrue(shake.expired(time: 6), "skipped after 6 s")
    }

    /// The set's photo count follows its skips: the slots and the shutter's arcs show `count`.
    func testSkipsSetTheCount() {
        var p = SetPlanner.Progress()
        XCTAssertEqual(p.count, 4)
        XCTAssertEqual(p.step, .scene)
        p.took()                                   // scene
        XCTAssertEqual(p.step, .subject)
        p.skip()                                   // subject would repeat the scene
        XCTAssertEqual(p.count, 3)
        p.took()                                   // detail
        XCTAssertEqual(p.step, .angle)
        p.skip()                                   // no move came
        XCTAssertTrue(p.done)
        XCTAssertEqual(p.taken, 2)
        XCTAssertEqual(p.count, 2, "skip subject + skip angle = 2 slots, 2 arcs")
        p.took()                                   // past the end: nothing changes
        XCTAssertEqual(p.taken, 2)

        // A blank wall and no move: only the scene is new.
        var wall = SetPlanner.Progress()
        wall.took(); wall.skip(); wall.skip(); wall.skip()
        XCTAssertTrue(wall.done)
        XCTAssertEqual(wall.count, 1)

        // Nothing skipped: 4.
        var full = SetPlanner.Progress()
        for _ in 0..<4 { full.took() }
        XCTAssertEqual(full.count, 4)
        XCTAssertTrue(full.done)
    }

    /// A shot remembered as the whole view at its real zoom: a 2× photo from 0.5× covers the
    /// middle quarter; a zoom that stopped short at 1× covers the middle half, so a 2× frame
    /// there is still new (IoU 0.25, twice the lens).
    func testTheRememberedFrameIsWhatThePhotoShows() {
        let at1 = SetPlanner.inWideView(whole, zoom: 1, wideZoom: 0.5)
        XCTAssertEqual(at1, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        let at2 = SetPlanner.inWideView(whole, zoom: 2, wideZoom: 0.5)
        XCTAssertTrue(SetPlanner.clearlyDifferent(at1, at2))
        XCTAssertFalse(SetPlanner.wholeViewTaken([at1]), "a 1× photo doesn't use up the whole view")
        XCTAssertTrue(SetPlanner.wholeViewTaken([SetPlanner.inWideView(whole, zoom: 0.5, wideZoom: 0.5)]))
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

    /// The corner check is geometry only: with no camera image every corner close-up is still
    /// marked "off its middle", and no close-up of the middle is.
    func testTheCornerCheckNeedsNoImage() {
        let box = CGRect(x: 0.05, y: 0.05, width: 0.8, height: 0.8)   // A big thing a little off centre.
        let input = ShotFinder.Input(subjects: [StableSubject(id: 1, kind: .object, box: box, confidence: 1, eyesOpen: nil, speed: 0)],
                                     zoom: 0.5, lenses: [0.5, 1, 2, 4])
        XCTAssertNil(input.image)
        let details = ShotFinder.candidates(input).filter { $0.kind == .detail }
        XCTAssertTrue(details.contains { ShotFinder.isOffMiddle($0) }, "corner close-ups exist here and are marked")
        XCTAssertTrue(details.contains { !ShotFinder.isOffMiddle($0) }, "so are middle ones, unmarked")
        for d in details {
            XCTAssertEqual(ShotFinder.isOffMiddle(d), !ShotFinder.onItsMiddle(d.rect, subject: box), "\(d.rect)")
        }
        XCTAssertFalse(ShotFinder.choose(ShotFinder.candidates(input), input: input).contains { ShotFinder.isOffMiddle($0) })
    }

    /// A detail is never first while an uncut frame with the whole main subject scores ≥ 0.45, unless
    /// the box already covers the view (then the whole view comes first).
    func testADetailIsNeverFirstWhileTheWholeSubjectIsGood() {
        let box = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.5)
        let input = ShotFinder.Input(subjects: [StableSubject(id: 1, kind: .object, box: box, confidence: 1, eyesOpen: nil, speed: 0)],
                                     zoom: 0.5, lenses: [0.5, 1, 2, 4])
        let detail = o(.detail, CGRect(x: 0.4, y: 0.45, width: 0.2, height: 0.2), lens: 2.5, score: 0.95, texture: 30)
        let all = o(.subject, CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), lens: 0.8, score: 0.5)
        XCTAssertEqual(ShotFinder.choose([detail, all], input: input).first?.kind, .subject)

        // A box that fills the view (real detection: a bed, a sofa) is the view: the whole view
        // comes first and the close-up is another option.
        let big = CGRect(x: 0.02, y: 0.02, width: 0.96, height: 0.94)
        let filled = ShotFinder.Input(subjects: [StableSubject(id: 1, kind: .object, box: big, confidence: 1, eyesOpen: nil, speed: 0)],
                                      zoom: 0.5, lenses: [0.5, 1, 2, 4])
        let wide = o(.wide, CGRect(x: 0, y: 0, width: 1, height: 1), lens: 0.5, score: 0.4)
        XCTAssertEqual(ShotFinder.choose([detail, wide], input: filled).first?.kind, .wide)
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

/// Real-detection review (build 71/73): picks that both reviewers rejected.
final class RealDetectionRuleTests: XCTestCase {
    private func o(_ kind: ShotOption.Kind, _ rect: CGRect, lens: CGFloat, subject: Int?, score: Double,
                   notes: String = "") -> ShotOption {
        ShotOption(kind: kind, rect: rect, lens: lens, score: score, subjectID: subject, notes: notes, texture: 0)
    }
    private let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    private func object(_ id: Int, _ box: CGRect, confidence: Double) -> StableSubject {
        StableSubject(id: id, kind: .object, box: box, confidence: confidence, eyesOpen: nil, speed: 0)
    }

    /// A bright patch (a wall, the sky) is never on offer when there's a real photo.
    func testNoLightOption() {
        let wide = o(.wide, whole, lens: 0.5, subject: nil, score: 0.7)
        let light = o(.light, CGRect(x: 0, y: 0, width: 0.25, height: 0.25), lens: 2, subject: nil, score: 0.9)
        let picks = ShotFinder.choose([light, wide])
        XCTAssertEqual(picks.first?.kind, .wide)
        XCTAssertFalse(picks.contains { $0.kind == .light })
    }

    /// A weak "stands out" box (low confidence) never anchors the first pick: the whole view comes first.
    func testWeakBoxNeverFirst() {
        let box = CGRect(x: 0.5, y: 0.05, width: 0.4, height: 0.4)
        let input = ShotFinder.Input(subjects: [object(1, box, confidence: 0.39)], zoom: 0.5, lenses: [0.5, 1, 2])
        let crop = o(.subject, CGRect(x: 0.45, y: 0, width: 0.5, height: 0.5), lens: 1, subject: 1, score: 0.85)
        let wide = o(.wide, whole, lens: 0.5, subject: 1, score: 0.6)
        XCTAssertEqual(ShotFinder.choose([crop, wide], input: input).first?.kind, .wide)
    }

    /// The whole view is always one of the options.
    func testWholeViewAlwaysOffered() {
        let box = CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3)
        let input = ShotFinder.Input(subjects: [object(1, box, confidence: 0.9)], zoom: 0.5, lenses: [0.5, 1, 2])
        let a = o(.subject, CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5), lens: 1, subject: 1, score: 0.9)
        let b = o(.subject, CGRect(x: 0.25, y: 0.3, width: 0.5, height: 0.5), lens: 1, subject: 1, score: 0.88)
        let c = o(.subject, CGRect(x: 0.5, y: 0.5, width: 0.25, height: 0.25), lens: 2, subject: 1, score: 0.85)
        let wide = o(.wide, whole, lens: 0.5, subject: 1, score: 0.4)
        let two = ShotFinder.choose([a, b, c, wide], max: 2, input: input)
        XCTAssertEqual(two.count, 2)
        XCTAssertEqual(two.first, a)
        XCTAssertTrue(two.contains { ShotFinder.isWholeView($0) })
        // With room for one, it stays the best frame.
        XCTAssertEqual(ShotFinder.choose([a, b, c, wide], max: 1, input: input), [a])
    }

    /// A strong close-up isn't lost for a framed shot that's ruled out anyway (it cuts something).
    func testCloseUpKeptWhenTheOthersAreRuledOut() {
        let box = CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3)
        let input = ShotFinder.Input(subjects: [object(1, box, confidence: 0.9)], zoom: 0.5, lenses: [0.5, 1, 2])
        let close = o(.detail, CGRect(x: 0.35, y: 0.35, width: 0.2, height: 0.2), lens: 2, subject: 1, score: 0.6)
        let cutting = o(.subject, CGRect(x: 0.4, y: 0.4, width: 0.5, height: 0.5), lens: 1, subject: 1, score: 0.5, notes: "cuts object")
        let dim = o(.wide, whole, lens: 0.5, subject: 1, score: 0.25)
        XCTAssertFalse(ShotFinder.choose([close, cutting, dim], input: input).isEmpty)
    }

    /// Auto's steps and the scene ideas never see the ultra-wide when a close face fits at 1×.
    func testWayOutOnlyForThePicker() {
        let p = StableSubject(id: 1, kind: .person, box: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.8), confidence: 0.9, eyesOpen: true, speed: 0)
        let face = CGRect(x: 0.42, y: 0.25, width: 0.16, height: 0.15)
        let input = ShotFinder.Input(subjects: [p], zoom: 0.5, lenses: [0.5, 1, 2], faces: [face])
        XCTAssertFalse(ShotFinder.candidates(input).contains { $0.lens < 0.99 })
        // The picker's own pass may keep it, but only as a last way out.
        XCTAssertTrue(ShotFinder.candidates(input, wayOut: true).filter { $0.lens < 0.99 }.allSatisfy { $0.notes.contains("faces fit closer") })
    }

    /// A group crop that cuts someone short loses to a whole view that scores higher.
    func testGroupCutLosesToHigherWholeView() {
        let p1 = StableSubject(id: 1, kind: .person, box: CGRect(x: 0.1, y: 0.45, width: 0.25, height: 0.48), confidence: 0.7, eyesOpen: nil, speed: 0)
        let p2 = StableSubject(id: 2, kind: .person, box: CGRect(x: 0.5, y: 0.42, width: 0.3, height: 0.52), confidence: 0.6, eyesOpen: nil, speed: 0)
        let input = ShotFinder.Input(subjects: [p1, p2], zoom: 0.5, lenses: [0.5, 1, 1.4])
        let crop = o(.subject, CGRect(x: 0.05, y: 0.39, width: 0.36, height: 0.36), lens: 1.4, subject: 1, score: 0.84, notes: "cut 0.63, fill 0.58")
        let wide = o(.wide, whole, lens: 0.5, subject: 1, score: 0.91, notes: "fill 0.16")
        XCTAssertEqual(ShotFinder.choose([crop, wide], input: input).first?.kind, .wide)
    }
}
