import CoreGraphics
import XCTest
@testable import CoachCam

/// How a scene reading reaches the camera screen (UnderstandLook, UnderstandWiring). Logic only;
/// the camera, timing on the phone and the look of the screen are checked on the iPhone.
final class UnderstandWiringTests: XCTestCase {
    // MARK: Fixtures

    let menuUp = SceneReading.Idea(name: "Menu up close", distance: .close, height: .low, tip: "Lower the phone to the table")
    let halfBody = SceneReading.Idea(name: "Reading at table", distance: .medium, height: .chest, tip: "Step back a little")
    let wholeCafe = SceneReading.Idea(name: "Whole cafe", distance: .wide, height: .eye, tip: "Back up to the door")

    func reading(caption: String? = "Woman reading menu") -> SceneReading {
        SceneReading(caption: caption, subject: "woman", action: "reading", setting: "cafe", mustKeep: ["her face"],
                     ideas: [menuUp, halfBody, wholeCafe], source: .flashLite, ms: 900)
    }

    func option(_ id: Int, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, kind: ShotOption.Kind = .subject,
                lens: CGFloat = 1, score: Double = 0.6) -> ShotOption {
        ShotOption(id: id, kind: kind, rect: CGRect(x: x, y: y, width: w, height: w), lens: lens, score: score)
    }

    // MARK: Late or stale answers never change anything

    func testOnlyTheFirstFreshAnswerForThisLookCounts() {
        var look = UnderstandLook()
        XCTAssertFalse(look.accepts(token: 1, fresh: true), "nothing asked yet")
        look.begin(token: 3, time: 10)
        XCTAssertFalse(look.accepts(token: 3, fresh: false), "SceneUnderstanding said it's late")
        XCTAssertFalse(look.accepts(token: 2, fresh: true), "an older look's answer")
        XCTAssertTrue(look.accepts(token: 3, fresh: true))
        look.markAnswered()
        XCTAssertFalse(look.accepts(token: 3, fresh: true), "only once per look")
    }

    func testLookAgainDropsWhateverIsOnItsWay() {
        var look = UnderstandLook()
        look.begin(token: 4, time: 0)
        look.cancel()
        XCTAssertFalse(look.accepts(token: 4, fresh: true))
        XCTAssertFalse(look.waiting(now: 5))
        look.begin(token: 5, time: 6)
        XCTAssertTrue(look.accepts(token: 5, fresh: true))
    }

    // MARK: "Finding your shot" only after half a second

    func testFindingOnlyAfterHalfASecondWithoutAnAnswer() {
        var look = UnderstandLook()
        look.begin(token: 1, time: 100)
        XCTAssertFalse(look.waiting(now: 100.2))
        XCTAssertFalse(look.waiting(now: 100.49))
        XCTAssertTrue(look.waiting(now: 100.5))
        XCTAssertTrue(look.waiting(now: 103))
        look.markAnswered()
        XCTAssertFalse(look.waiting(now: 103), "the answer is in")
    }

    func testManualTipWaitsThenShowsTheSelectedIdea() {
        let hint = FindCamera.optionsHint(auto: false)
        XCTAssertEqual(UnderstandWiring.offerTip(auto: false, coaching: true, selectedIdea: nil, waiting: false, pickerTip: nil), hint)
        XCTAssertEqual(UnderstandWiring.offerTip(auto: false, coaching: true, selectedIdea: nil, waiting: true, pickerTip: nil),
                       "Finding your shot…")
        XCTAssertEqual(UnderstandWiring.offerTip(auto: false, coaching: true, selectedIdea: menuUp, waiting: false, pickerTip: "Crouch"),
                       "Menu up close · Lower the phone to the table")
        // No reading: build 63's picker tip.
        XCTAssertEqual(UnderstandWiring.offerTip(auto: false, coaching: true, selectedIdea: nil, waiting: false, pickerTip: "Crouch"),
                       "Crouch")
        // Coaching off: the short hint only.
        XCTAssertEqual(UnderstandWiring.offerTip(auto: false, coaching: false, selectedIdea: menuUp, waiting: true, pickerTip: nil), hint)
    }

    func testAutoAlwaysSaysPressOnce() {
        for waiting in [false, true] {
            for idea in [nil, menuUp] {
                XCTAssertEqual(UnderstandWiring.offerTip(auto: true, coaching: true, selectedIdea: idea, waiting: waiting, pickerTip: "Crouch"),
                               "Press once for a full set.")
            }
        }
    }

    // MARK: The pill: a reading's own caption, or nothing

    func testPillShowsOnlyARealCaption() {
        XCTAssertEqual(UnderstandWiring.pill(reading: reading(), answered: true, holdPicker: false, pickerLabel: "Coffee cup"),
                       "Woman reading menu")
        // A reading without a caption: no pill, never the picker's label instead.
        XCTAssertNil(UnderstandWiring.pill(reading: reading(caption: nil), answered: true, holdPicker: false, pickerLabel: "Coffee cup"))
        // A vague caption that slipped through is still not shown.
        XCTAssertNil(UnderstandWiring.pill(reading: reading(caption: "Person with object"), answered: true, holdPicker: false, pickerLabel: nil))
    }

    func testPickerWordsOnlyWhenNoReadingComes() {
        // Gemini expected and not in yet: nothing, so the pill doesn't change twice.
        XCTAssertNil(UnderstandWiring.pill(reading: nil, answered: false, holdPicker: true, pickerLabel: "Coffee cup"))
        XCTAssertNil(UnderstandWiring.pickerTip(reading: nil, answered: false, holdPicker: true, tip: "Crouch"))
        // Rules only in the end: build 63's words.
        XCTAssertEqual(UnderstandWiring.pill(reading: nil, answered: true, holdPicker: true, pickerLabel: "Coffee cup"), "Coffee cup")
        XCTAssertEqual(UnderstandWiring.pickerTip(reading: nil, answered: true, holdPicker: true, tip: "Crouch"), "Crouch")
        // No Gemini expected: shown as they come (build 63).
        XCTAssertEqual(UnderstandWiring.pill(reading: nil, answered: false, holdPicker: false, pickerLabel: "Coffee cup"), "Coffee cup")
        // A reading is in charge: the picker's tip is not used.
        XCTAssertNil(UnderstandWiring.pickerTip(reading: reading(), answered: true, holdPicker: false, tip: "Crouch"))
    }

    // MARK: Messages

    func testMessageShowsForAFewSecondsThenGoes() {
        let n = (text: "Your Gemini key isn't working. Using Apple's model.", until: 13.0)
        XCTAssertEqual(UnderstandWiring.notice(n, now: 10), n.text)
        XCTAssertEqual(UnderstandWiring.notice(n, now: 12.9), n.text)
        XCTAssertNil(UnderstandWiring.notice(n, now: 13))
        XCTAssertNil(UnderstandWiring.notice(nil, now: 0))
        XCTAssertEqual(UnderstandWiring.noticeSeconds, 3)
    }

    // MARK: Ideas onto the options

    func testFirstPickKeepsItsFrameAndGainsItsIdea() {
        let shown = [option(1, 0.2, 0.2, 0.5), option(2, 0, 0, 1, kind: .wide, lens: 0.5)]
        let plan = IdeaPlan(first: shown[0], firstIdea: halfBody,
                            placed: [PlacedIdea(idea: halfBody, option: shown[0]),
                                     PlacedIdea(idea: wholeCafe, option: option(0, 0, 0, 1, kind: .wide, lens: 0.5))])
        let a = UnderstandWiring.attach(plan, reading: reading(), to: shown, mayReplace: true)
        XCTAssertFalse(a.replaced, "every placed idea is already on screen")
        XCTAssertEqual(a.options, shown)
        XCTAssertEqual(a.ideas[0], halfBody)
        XCTAssertEqual(a.ideas[1], wholeCafe)
        XCTAssertEqual(a.dropped, ["Menu up close"])
    }

    func testNewIdeaFramesReplaceTheOtherDotsOnceWhenUntouched() {
        let first = option(1, 0.2, 0.2, 0.5)
        let oldDot = option(2, 0.6, 0.0, 0.3, kind: .detail, lens: 3)
        let shown = [first, oldDot, option(3, 0, 0, 1, kind: .wide, lens: 0.5)]
        let close = option(0, 0.32, 0.3, 0.2, kind: .detail, lens: 4, score: 0.5)
        let plan = IdeaPlan(first: first, firstIdea: halfBody,
                            placed: [PlacedIdea(idea: halfBody, option: first),
                                     PlacedIdea(idea: menuUp, option: close),
                                     PlacedIdea(idea: wholeCafe, option: option(0, 0, 0, 1, kind: .wide, lens: 0.5))])
        let a = UnderstandWiring.attach(plan, reading: reading(), to: shown, mayReplace: true)
        XCTAssertTrue(a.replaced)
        XCTAssertEqual(a.options.first, first, "the first pick never changes")
        XCTAssertEqual(a.options.map(\.rect), [first.rect, shown[2].rect, close.rect, oldDot.rect],
                       "named dots, then the new idea frame, then the old unnamed dot")
        XCTAssertEqual(a.ideas[0], halfBody)
        XCTAssertEqual(a.ideas[1], wholeCafe)
        XCTAssertEqual(a.ideas[2], menuUp)
        XCTAssertNil(a.ideas[3])
        XCTAssertEqual(a.options[2].id, 0, "new frames get their id from the board")
        XCTAssertTrue(a.dropped.isEmpty)
    }

    func testTouchedOptionsNeverMove() {
        let first = option(1, 0.2, 0.2, 0.5)
        let shown = [first, option(2, 0.6, 0.0, 0.3, kind: .detail, lens: 3)]
        let plan = IdeaPlan(first: first, firstIdea: nil,
                            placed: [PlacedIdea(idea: menuUp, option: option(0, 0.32, 0.3, 0.2, kind: .detail, lens: 4))])
        let a = UnderstandWiring.attach(plan, reading: reading(), to: shown, mayReplace: false)
        XCTAssertFalse(a.replaced)
        XCTAssertEqual(a.options, shown)
        XCTAssertTrue(a.ideas.isEmpty)
        XCTAssertEqual(Set(a.dropped), ["Menu up close", "Reading at table", "Whole cafe"])
    }

    func testNeverMoreThanThreeDots() {
        let first = option(1, 0.3, 0.3, 0.4)
        let shown = [first, option(2, 0.0, 0.0, 0.25), option(3, 0.75, 0.0, 0.25), option(4, 0.0, 0.75, 0.25)]
        let extra = [option(0, 0.75, 0.75, 0.25), option(0, 0.4, 0.0, 0.2), option(0, 0.0, 0.4, 0.2)]
        let plan = IdeaPlan(first: first, firstIdea: nil,
                            placed: zip([menuUp, halfBody, wholeCafe], extra).map { PlacedIdea(idea: $0, option: $1) })
        let a = UnderstandWiring.attach(plan, reading: reading(), to: shown, mayReplace: true)
        XCTAssertTrue(a.replaced)
        XCTAssertEqual(a.options.count, 4)
        XCTAssertEqual(a.options.first, first)
        XCTAssertEqual(a.ideas.count, 3)
    }

    func testNoOptionsMeansNothingAttached() {
        let plan = IdeaPlan(first: nil, firstIdea: nil, placed: [])
        let a = UnderstandWiring.attach(plan, reading: reading(), to: [], mayReplace: true)
        XCTAssertTrue(a.options.isEmpty)
        XCTAssertTrue(a.ideas.isEmpty)
        XCTAssertFalse(a.replaced)
    }

    func testIdeaText() {
        XCTAssertEqual(UnderstandWiring.ideaText(menuUp), "Menu up close · Lower the phone to the table")
    }
}
