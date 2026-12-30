import CoreGraphics
import XCTest
@testable import CoachCam

/// Build A: find once, freeze, look again only when asked or clearly pointed elsewhere; Auto's
/// set; the in-app library list.
final class LookSessionTests: XCTestCase {
    /// Hold still → finding → one result (within about a second) → frozen.
    func testFindsOnceThenFreezes() {
        var look = LookSession()
        var finds = 0, shows = 0
        var t = 0.0
        while t < 5 {
            switch look.update(time: t, steady: true) {
            case .find: finds += 1
            case .show: shows += 1
            default: break
            }
            t += 0.125
        }
        XCTAssertEqual(finds, 1)
        XCTAssertEqual(shows, 1)
        XCTAssertTrue(look.isShown)
    }

    /// The model answering first shows it at once; the rules wait at most `modelWait`.
    func testTheModelCanOnlyImproveItBeforeItIsShown() {
        var look = LookSession()
        _ = look.update(time: 0, steady: true)
        guard case .find(let token) = look.update(time: 0.4, steady: true) else { return XCTFail("should find") }
        XCTAssertEqual(look.ready(token: token), .show(token: token))
        XCTAssertEqual(look.ready(token: token), .none, "a late answer changes nothing")
        var other = LookSession()
        _ = other.update(time: 0, steady: true)
        _ = other.update(time: 0.4, steady: true)
        XCTAssertEqual(other.update(time: 1.3, steady: true), .none)
        if case .show = other.update(time: 1.45, steady: true) {} else { XCTFail("rules shown after about a second") }
    }

    /// 10 seconds of normal hand shake after the result is shown: zero changes.
    func testTenSecondsOfHandShakeChangeNothing() {
        for seed in 1...20 {
            var rng = SeededRandom(seed: UInt64(seed))
            var look = LookSession()
            var t = 0.0, x = 0.0, y = 0.0
            var shownAt: Double?
            var changes = 0
            // Shaking from the start: the phone wobbles a degree or two around where it points
            // (it drifts back), and the rate reads "not steady" about a third of the time.
            while t < 13 {
                x = x * 0.85 + rng.gaussian() * 0.012
                y = y * 0.85 + rng.gaussian() * 0.012
                let steady = abs(rng.gaussian()) < 1
                let turn = shownAt == nil ? 0 : abs(x) + abs(y)
                let action = look.update(time: t, steady: steady, turnSinceShown: turn)
                if shownAt != nil, action != .none { changes += 1 }
                if shownAt == nil, case .show = action { shownAt = t }
                t += 0.125
            }
            XCTAssertNotNil(shownAt, "seed \(seed): found a shot while held by hand")
            XCTAssertLessThan(shownAt ?? 99, 4, "seed \(seed): found within 4 s")
            XCTAssertEqual(changes, 0, "seed \(seed): nothing changed after it was shown")
        }
    }

    /// Clearly pointing somewhere else for over a second looks again; a quick glance doesn't.
    func testPointingElsewhereLooksAgain() {
        var look = LookSession()
        var t = 0.0
        while !look.isShown { _ = look.update(time: t, steady: true); t += 0.125 }
        for k in 0..<6 { XCTAssertEqual(look.update(time: t + Double(k) * 0.125, steady: false, turnSinceShown: 0.6), .none) }
        t += 0.75
        _ = look.update(time: t, steady: true, turnSinceShown: 0.05)   // came back: glance over
        t += 0.125
        var again = false
        for k in 0..<12 {
            if case .lookAgain = look.update(time: t + Double(k) * 0.125, steady: false, turnSinceShown: 0.6) { again = true }
        }
        XCTAssertTrue(again)
        XCTAssertFalse(look.isShown)
    }

    func testFrameLeavingTheScreenLooksAgain() {
        var look = LookSession()
        var t = 0.0
        while !look.isShown { _ = look.update(time: t, steady: true); t += 0.125 }
        var again = false
        for k in 0..<12 {
            if case .lookAgain = look.update(time: t + Double(k) * 0.125, steady: true, bestOnScreen: false) { again = true }
        }
        XCTAssertTrue(again)
    }

    func testMovingWhileFindingStartsOver() {
        var look = LookSession()
        _ = look.update(time: 0, steady: true)
        _ = look.update(time: 0.4, steady: true)
        XCTAssertNotNil(look.findingToken)
        _ = look.update(time: 0.5, steady: false)
        XCTAssertNotNil(look.findingToken, "one shaky frame doesn't cancel it")
        _ = look.update(time: 0.6, steady: true)
        _ = look.update(time: 0.7, steady: false)
        _ = look.update(time: 0.85, steady: false)
        _ = look.update(time: 1.05, steady: false)
        XCTAssertNil(look.findingToken, "really moving does")
        XCTAssertFalse(look.isShown)
    }

    /// The model's answer after the 1 s window changes nothing: the rules' result shows.
    func testLateModelAnswerIsTooLate() {
        var look = LookSession()
        _ = look.update(time: 0, steady: true)
        guard case .find(let t) = look.update(time: 0.4, steady: true) else { return XCTFail("should find") }
        XCTAssertTrue(look.inTime(token: t, time: 1.3))
        XCTAssertFalse(look.inTime(token: t, time: 1.6))
        XCTAssertEqual(look.ready(token: t, time: 1.6), .show(token: t))
    }

    /// The frames glide toward where the tracker puts them instead of jumping.
    func testFramesGlide() {
        var board = OptionBoard()
        board.offer([ShotOption(kind: .subject, rect: CGRect(x: 0.2, y: 0.2, width: 0.25, height: 0.25), lens: 2, score: 1)])
        let id = board.options[0].id
        board.move([id: CGRect(x: 0.3, y: 0.2, width: 0.25, height: 0.25)], smoothing: 0.35)
        XCTAssertEqual(board.options[0].rect.minX, 0.235, accuracy: 1e-6)
    }
}

final class SetPlannerTests: XCTestCase {
    private func o(_ kind: ShotOption.Kind, lens: CGFloat, side: CGFloat, subject: Int?, score: Double) -> ShotOption {
        ShotOption(kind: kind, rect: CGRect(x: 0, y: 0, width: side, height: side), lens: lens, score: score, subjectID: subject)
    }

    /// Four steps, always: even one object gets the scene, all of it, a detail and an angle.
    func testOneObjectStillGetsFourShots() {
        let c = [o(.wide, lens: 0.5, side: 1, subject: 1, score: 0.7),
                 o(.subject, lens: 1.4, side: 0.36, subject: 1, score: 0.8),
                 o(.detail, lens: 3, side: 0.17, subject: 1, score: 0.5)]
        XCTAssertEqual(SetPlanner.steps.count, 4)
        XCTAssertEqual(SetPlanner.frame(for: .scene, subject: 1, candidates: c)?.kind, .wide)
        XCTAssertEqual(SetPlanner.frame(for: .subject, subject: 1, candidates: c)?.lens, 1.4)
        XCTAssertEqual(SetPlanner.frame(for: .detail, subject: 1, candidates: c)?.kind, .detail)
        XCTAssertNil(SetPlanner.frame(for: .angle, subject: 1, candidates: c), "the angle is the whole view after you move")
    }

    /// The subject you tapped is the subject of the whole set.
    func testTheChosenSubjectIsUsed() {
        let c = [o(.subject, lens: 2, side: 0.25, subject: 1, score: 0.9), o(.subject, lens: 2, side: 0.25, subject: 2, score: 0.6)]
        XCTAssertEqual(SetPlanner.frame(for: .subject, subject: 2, candidates: c)?.subjectID, 2)
    }

    /// A shot that can't be lined up becomes an easier one; in the end, the whole view.
    func testEasierShotsNeverEndTheSet() {
        let c = [o(.detail, lens: 4, side: 0.125, subject: 1, score: 0.6), o(.subject, lens: 1, side: 0.5, subject: 1, score: 0.7)]
        XCTAssertEqual(SetPlanner.frame(for: .detail, subject: 1, candidates: c, easier: 0)?.kind, .detail)
        XCTAssertEqual(SetPlanner.frame(for: .detail, subject: 1, candidates: c, easier: 1)?.kind, .subject)
        XCTAssertNil(SetPlanner.frame(for: .detail, subject: 1, candidates: c, easier: 2), "whole view: always possible")
        XCTAssertNil(SetPlanner.frame(for: .detail, subject: 1, candidates: [], easier: 0) ?? nil)
    }

    func testAngleCueAndTrigger() {
        XCTAssertEqual(SetPlanner.angleCue(subjectBox: CGRect(x: 0.4, y: 0.6, width: 0.2, height: 0.2)), "Lower the phone")
        XCTAssertEqual(SetPlanner.angleCue(subjectBox: CGRect(x: 0.6, y: 0.2, width: 0.3, height: 0.6)), "Step left")
        var trig = SetPlanner.AngleTrigger()
        XCTAssertFalse(trig.update(time: 0, turnX: 0, turnY: 0, rotationRate: 0.05))
        XCTAssertFalse(trig.update(time: 0.6, turnX: 0, turnY: 0, rotationRate: 0.05), "hasn't moved yet")
        XCTAssertFalse(trig.update(time: 1.0, turnX: 0.3, turnY: 0, rotationRate: 0.6))
        XCTAssertFalse(trig.update(time: 1.2, turnX: 0.3, turnY: 0, rotationRate: 0.05))
        XCTAssertTrue(trig.update(time: 1.8, turnX: 0.3, turnY: 0, rotationRate: 0.05), "moved, then held")
        // Spec v5: no real move, no photo (it would repeat the first one); the step is skipped.
        var lazy = SetPlanner.AngleTrigger()
        var fired = false
        for k in 0...120 { if lazy.update(time: Double(k) * 0.1, turnX: 0, turnY: 0, rotationRate: 0.05) { fired = true } }
        XCTAssertFalse(fired, "never shoots the same view again")
        XCTAssertTrue(lazy.expired(time: 12), "never hangs: the angle is skipped")
        var shaky = SetPlanner.AngleTrigger()
        var firedShaky = false
        for k in 0...120 { if shaky.update(time: Double(k) * 0.1, turnX: 0, turnY: 0, rotationRate: 0.8) { firedShaky = true } }
        XCTAssertFalse(firedShaky)
        XCTAssertTrue(shaky.expired(time: 12), "a phone that never stops moving still ends the set")
    }
}

final class LibraryIndexTests: XCTestCase {
    func testNewestFirstSetsTogetherAndSaved() throws {
        var index = LibraryIndex()
        let t = Date(timeIntervalSince1970: 1_000)
        index.add("a.heic", date: t)
        index.add("b.heic", date: t.addingTimeInterval(1), group: "set1")
        index.add("c.heic", date: t.addingTimeInterval(2), group: "set1")
        index.add("d.heic", date: t.addingTimeInterval(3))
        index.setAsset("PH-1", for: "a.heic")
        XCTAssertEqual(index.entries.map(\.id), ["d.heic", "c.heic", "b.heic", "a.heic"])
        let sections = index.sections
        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections[1].isSet, true)
        XCTAssertEqual(sections[1].entries.count, 2)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lib-\(UUID().uuidString).json")
        try index.save(to: url)
        let back = LibraryIndex.load(from: url)
        XCTAssertEqual(back, index, "survives closing and reopening the app")
        index.remove("c.heic")
        XCTAssertEqual(index.entries.count, 3)
        index.prune { $0.assetID != nil || $0.id == "d.heic" }
        XCTAssertEqual(index.entries.map(\.id), ["d.heic", "a.heic"])
    }

    @MainActor
    func testStoreRecordsEveryKeptPhoto() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("lib-store-\(UUID().uuidString)/Unsaved Photos")
        let store = PhotoStore(directory: dir, library: FakePhotoLibrary(access: .allowed))
        let kept = await store.keep(Data([0xFF, 0xD8, 1, 2, 3]), fileExtension: "jpg")
        let id = try XCTUnwrap(kept?.id)
        XCTAssertEqual(store.catalog.entries.first?.id, id)
        store.group(id, into: "set-x")
        XCTAssertEqual(store.catalog.entries.first?.group, "set-x")
        let again = PhotoStore(directory: dir, library: FakePhotoLibrary(access: .allowed))
        XCTAssertEqual(again.catalog.entries.first?.id, id, "the list is still there after a restart")
        again.deleteFromApp(id)
        XCTAssertTrue(again.catalog.entries.isEmpty)
        XCTAssertNil(again.fileURL(for: id))
    }
}
