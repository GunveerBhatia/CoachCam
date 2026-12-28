import XCTest
@testable import CoachCam

final class SubjectPickerTests: XCTestCase {
    private let picker = SubjectPicker()

    func testSinglePersonIsClear() {
        let p = subject(1, .person, x: 0.35, y: 0.2, w: 0.3, h: 0.6)
        XCTAssertEqual(picker.rawDecision([p]), .clear(p))
    }

    func testPersonBeatsBackgroundObjectOfSimilarSize() {
        let p = subject(1, .person, x: 0.1, y: 0.2, w: 0.2, h: 0.45)
        let sign = subject(2, .object, x: 0.65, y: 0.2, w: 0.25, h: 0.3)
        XCTAssertEqual(picker.rawDecision([p, sign]), .clear(p))
    }

    func testSimilarPeopleAreUnclearWithAtMostThreeChoices() {
        let people = (0..<4).map { subject($0 + 1, .person, x: CGFloat($0) * 0.24, y: 0.3, w: 0.2, h: 0.4) }
        guard case .unclear(let choices) = picker.rawDecision(people) else { return XCTFail("expected unclear") }
        XCTAssertEqual(choices.count, 3)
    }

    func testMountainAloneIsAClearSubject() {
        let scene = StableSubject.scene(confidence: 0.7)
        XCTAssertEqual(picker.rawDecision([scene]), .clear(scene))
    }

    func testTinyBirdDoesNotStealTheLandscape() {
        let scene = StableSubject.scene(confidence: 0.7)
        let bird = subject(1, .animal, x: 0.5, y: 0.3, w: 0.08, h: 0.06)
        XCTAssertEqual(picker.rawDecision([bird, scene]), .clear(scene))
    }

    func testSmallObjectInLandscapeIsAChoice() {
        let scene = StableSubject.scene(confidence: 0.7)
        let rock = subject(1, .object, x: 0.4, y: 0.5, w: 0.3, h: 0.3)
        XCTAssertEqual(picker.rawDecision([rock, scene]), .unclear([rock, scene]))
    }

    func testWeakAndTinyResultsAreDropped() {
        let weak = subject(1, .object, x: 0.3, y: 0.3, w: 0.3, h: 0.3, confidence: 0.3)
        let tiny = subject(2, .object, x: 0.5, y: 0.5, w: 0.05, h: 0.05)
        XCTAssertEqual(picker.rawDecision([weak, tiny]), .none)
    }

    func testObjectInsideAPersonIsADuplicate() {
        let p = subject(1, .person, x: 0.3, y: 0.1, w: 0.4, h: 0.8)
        let blob = subject(2, .object, x: 0.32, y: 0.12, w: 0.36, h: 0.7)
        XCTAssertEqual(picker.rawDecision([p, blob]), .clear(p))
    }

    func testAnswerDoesNotFlipOnABriefChange() {
        var p = SubjectPicker()
        let a = subject(1, .person, x: 0.35, y: 0.2, w: 0.3, h: 0.6)
        let b = subject(2, .animal, x: 0.35, y: 0.2, w: 0.3, h: 0.6)
        for i in 0..<10 { _ = p.update([a], time: Double(i) * 0.125) }
        XCTAssertEqual(p.state.clearSubject?.id, 1)
        // B alone for 0.25 s (shorter than the switch delay), then A again.
        _ = p.update([b], time: 1.25)
        _ = p.update([b], time: 1.5)
        XCTAssertEqual(p.state.clearSubject?.id, 1, "Must not switch on a brief change")
        _ = p.update([a], time: 1.625)
        // B for longer than the delay: now it switches.
        for i in 0..<6 { _ = p.update([b], time: 2.0 + Double(i) * 0.125) }
        XCTAssertEqual(p.state.clearSubject?.id, 2)
    }

    func testChosenSubjectStaysLockedUntilLost() {
        var p = SubjectPicker()
        let a = subject(1, .person, x: 0.1, y: 0.3, w: 0.2, h: 0.4)
        let b = subject(2, .person, x: 0.6, y: 0.3, w: 0.2, h: 0.4)
        for i in 0..<10 { _ = p.update([a, b], time: Double(i) * 0.125) }
        guard case .unclear = p.state else { return XCTFail("two equal people should be unclear") }
        p.choose(b)
        XCTAssertEqual(p.update([a, b], time: 1.5).clearSubject?.id, 2)
        // B briefly hidden: stays locked.
        XCTAssertEqual(p.update([a], time: 2.0).clearSubject?.id, 2)
        // Gone for more than 1.5 s: lock released, A takes over after the switch delay.
        _ = p.update([a], time: 3.6)
        _ = p.update([a], time: 4.2)
        XCTAssertNil(p.lockedID)
        XCTAssertEqual(p.state.clearSubject?.id, 1)
    }
}
