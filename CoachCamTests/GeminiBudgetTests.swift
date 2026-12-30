import XCTest
@testable import CoachCam

/// How often Gemini may be asked (SPEC v5 Part 2): one at a time, ≥ 6 s apart, ≤ 10 a minute,
/// ≤ 300 a day, same scene within 60 s reuses the last reading.
final class GeminiBudgetTests: XCTestCase {
    let today = "2026-12-30"

    func reading(_ caption: String = "Woman reading menu") -> SceneReading {
        SceneReading(caption: caption, subject: "", action: "", setting: "", mustKeep: [],
                     ideas: [.init(name: "Menu up close", distance: .close, height: .low, tip: "Lower the phone"),
                             SceneReading.Idea(name: "Reading at table", distance: .medium, height: .chest, tip: "Step back"),
                             SceneReading.Idea(name: "Whole cafe", distance: .wide, height: .eye, tip: "Back up")],
                     source: .flashLite, ms: 800)
    }

    /// A look every `every` seconds for `seconds`; each call answers after `answerAfter` s.
    /// Returns how many calls were made.
    func simulate(every: Double, seconds: Double, answerAfter: Double = 0.9,
                  fingerprint: (Int) -> UInt64, budget: inout GeminiBudget) -> Int {
        var calls = 0
        var answerAt: Double?
        var callFingerprint: UInt64 = 0
        var i = 0
        var t = 0.0
        while t < seconds {
            if let at = answerAt, at <= t {
                budget.finished(reading: reading(), fingerprint: callFingerprint, now: at)
                answerAt = nil
            }
            let fp = fingerprint(i)
            if budget.decide(fingerprint: fp, now: t, today: today) == .call {
                budget.started(now: t, today: today)
                calls += 1
                callFingerprint = fp
                answerAt = t + answerAfter
            }
            i += 1
            t += every
        }
        return calls
    }

    func testLooksEverySecondForAMinuteMakeAtMostTenCalls() {
        var b = GeminiBudget()
        // A different scene every look (wandering): only the 6 s gap holds it back.
        let calls = simulate(every: 1, seconds: 60, fingerprint: { UInt64($0) &* 0x9E37_79B9_7F4A_7C15 }, budget: &b)
        XCTAssertLessThanOrEqual(calls, 10)
        XCTAssertEqual(calls, 10)
    }

    func testHandJitterEveryTenthOfASecondStillAtMostTen() {
        var b = GeminiBudget()
        let calls = simulate(every: 0.1, seconds: 60, fingerprint: { UInt64($0) &* 0x9E37_79B9_7F4A_7C15 }, budget: &b)
        XCTAssertLessThanOrEqual(calls, 10)
    }

    func testSameSceneRepeatedIsOneCall() {
        var b = GeminiBudget()
        let calls = simulate(every: 1, seconds: 60, fingerprint: { _ in 0xABCD_EF01_2345_6789 }, budget: &b)
        XCTAssertEqual(calls, 1)
    }

    func testSameSceneAfterAMinuteIsAskedAgain() {
        var b = GeminiBudget()
        let fp: UInt64 = 0xABCD_EF01_2345_6789
        b.started(now: 0, today: today)
        b.finished(reading: reading(), fingerprint: fp, now: 1)
        XCTAssertEqual(b.decide(fingerprint: fp, now: 30, today: today), .reuse(reading()))
        XCTAssertEqual(b.decide(fingerprint: fp ^ 0b111, now: 30, today: today), .reuse(reading()), "a few bits of jitter")
        XCTAssertEqual(b.decide(fingerprint: ~fp, now: 30, today: today), .call, "another scene")
        XCTAssertEqual(b.decide(fingerprint: fp, now: 61.5, today: today), .call, "over 60 s: ask again")
        XCTAssertEqual(b.decide(fingerprint: nil, now: 30, today: today), .call, "unknown scene is never reused")
    }

    func testOneCallInFlight() {
        var b = GeminiBudget(minGap: 0)
        b.started(now: 0, today: today)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 10, today: today), .busy)
        b.finished(reading: nil, fingerprint: 1, now: 10)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 10, today: today), .call, "a failed call leaves nothing to reuse")
    }

    func testSixSecondsBetweenCalls() {
        var b = GeminiBudget()
        b.started(now: 100, today: today)
        b.finished(reading: nil, fingerprint: nil, now: 100.5)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 105.9, today: today), .tooSoon)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 106, today: today), .call)
    }

    func testMinuteCap() {
        var b = GeminiBudget(minGap: 0)
        for i in 0..<10 {
            b.started(now: Double(i), today: today)
            b.finished(reading: nil, fingerprint: nil, now: Double(i) + 0.5)
        }
        XCTAssertEqual(b.decide(fingerprint: 1, now: 30, today: today), .minuteCap)
        XCTAssertTrue(GeminiBudget.Decision.minuteCap.isCap)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 60.1, today: today), .call, "the first call is over a minute old")
        XCTAssertEqual(b.callsLastMinute(now: 60.1), 9)
    }

    func testDayCapAndNewDay() {
        var b = GeminiBudget(day: today, dayCount: 299)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 0, today: today), .call)
        b.started(now: 0, today: today)
        b.finished(reading: nil, fingerprint: nil, now: 1)
        XCTAssertEqual(b.dayCount, 300)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 100, today: today), .dayCap)
        XCTAssertEqual(b.decide(fingerprint: 1, now: 100, today: "2026-12-31"), .call, "a new day starts at 0")
        b.started(now: 100, today: "2026-12-31")
        XCTAssertEqual(b.day, "2026-12-31")
        XCTAssertEqual(b.dayCount, 1)
    }

    func testDayString() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let d = Date(timeIntervalSince1970: 1_798_588_800)   // 2026-12-30 00:00 UTC
        XCTAssertEqual(GeminiBudget.dayString(d, calendar: c), "2026-12-30")
    }
}
