import XCTest
@testable import CoachCam

/// The words and choices behind the "Shot ideas" list, Compare and the Gemini key section.
/// Logic only; the screens themselves are checked in the simulator screenshots.
final class UnderstandUITests: XCTestCase {
    func testOptionsRowNamesTheModel() {
        XCTAssertEqual(UnderstandText.optionsRow(.flashLite), "Shot ideas: Gemini 3.5 Flash-Lite")
        XCTAssertEqual(UnderstandText.optionsRow(.apple), "Shot ideas: Apple")
    }

    func testEveryModelHasItsOwnTitleAndOneShortLine() {
        let titles = SceneModel.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
        for m in SceneModel.allCases {
            XCTAssertFalse(m.detail.isEmpty, m.rawValue)
            XCTAssertLessThanOrEqual(m.detail.count, 45, "one plain line: \(m.rawValue)")
        }
        XCTAssertEqual(SceneModel.apple.detail, "On this phone. Private, works offline.")
    }

    func testGeminiWithoutKeySaysAddAKey() {
        XCTAssertEqual(UnderstandText.modelLine(.flashLite, hasKey: false), "Add a key in Settings first")
        XCTAssertEqual(UnderstandText.modelLine(.helium, hasKey: false), "Add a key in Settings first")
        XCTAssertEqual(UnderstandText.modelLine(.flash, hasKey: true), SceneModel.flash.detail)
        // Apple never needs a key.
        XCTAssertEqual(UnderstandText.modelLine(.apple, hasKey: false), SceneModel.apple.detail)
    }

    func testNoticeOnlyForGeminiWithAKeyBeforeTheQuestionIsAnswered() {
        XCTAssertTrue(UnderstandText.needsNotice(.flashLite, consent: nil, hasKey: true))
        XCTAssertFalse(UnderstandText.needsNotice(.flashLite, consent: nil, hasKey: false), "no key: Gemini is skipped, no notice")
        XCTAssertFalse(UnderstandText.needsNotice(.flashLite, consent: true, hasKey: true))
        XCTAssertFalse(UnderstandText.needsNotice(.flashLite, consent: false, hasKey: true))
        XCTAssertFalse(UnderstandText.needsNotice(.apple, consent: nil, hasKey: true))
        // Settings asks right after a key is saved unless sending is already allowed.
        XCTAssertTrue(UnderstandText.noticeAfterKeySave(consent: nil))
        XCTAssertTrue(UnderstandText.noticeAfterKeySave(consent: false))
        XCTAssertFalse(UnderstandText.noticeAfterKeySave(consent: true))
        XCTAssertEqual(UnderstandText.modelAfterNotice(.flash, allowed: true), .flash)
        XCTAssertEqual(UnderstandText.modelAfterNotice(.flash, allowed: false), .apple)
    }

    func testKeyResultWords() {
        XCTAssertEqual(UnderstandText.keyResult(nil), "Key works")
        let bad = "This key isn't working. Klarity will keep using Apple's model."
        XCTAssertEqual(UnderstandText.keyResult(.badKey), bad)
        XCTAssertEqual(UnderstandText.keyResult(.keyBlocked), bad)
        // Not the key's fault: say it's saved, don't call it broken.
        for f: GeminiClient.Failure in [.offline, .timeout, .serverBusy, .quota, .garbled] {
            let s = UnderstandText.keyResult(f)
            XCTAssertNotEqual(s, bad, "\(f)")
            XCTAssertTrue(s.contains("saved"), "\(f): \(s)")
        }
    }

    func testTimeAndNoAnswer() {
        XCTAssertEqual(UnderstandText.time(1234), "1.2 s")
        XCTAssertEqual(UnderstandText.time(0), "0.1 s")
        XCTAssertEqual(UnderstandText.time(8000), "8.0 s")
        XCTAssertEqual(UnderstandText.noAnswer("Took too long"), "No answer — took too long")
        XCTAssertEqual(UnderstandText.noAnswer(""), "No answer")
    }

    @MainActor
    func testCompareSummaryIsOneLineWithEveryModel() {
        let rows = [
            SceneUnderstanding.CompareRow(model: .flashLite, caption: "Woman reading menu",
                                          ideaNames: ["Menu close-up", "Table wide"], ms: 812, error: nil),
            SceneUnderstanding.CompareRow(model: .flash, caption: nil, ideaNames: [], ms: 30, error: "No key"),
            SceneUnderstanding.CompareRow(model: .apple, caption: nil, ideaNames: ["Cup close", "Room wide", "Hands"],
                                          ms: 1500, error: nil),
        ]
        let s = UnderstandText.compareSummary(rows)
        XCTAssertTrue(s.hasPrefix("[UNDERSTAND] COMPARE "))
        XCTAssertFalse(s.contains("\n"))
        XCTAssertTrue(s.contains("gemini-3.5-flash-lite 812 ms \"Woman reading menu\" [Menu close-up, Table wide]"))
        XCTAssertTrue(s.contains("gemini-3.8-flash 30 ms no answer (No key)"))
        XCTAssertTrue(s.contains("apple-on-device 1500 ms \"no caption\""))
        XCTAssertEqual(UnderstandText.compareSummary([]), "[UNDERSTAND] COMPARE no rows")
    }

    func testMaskIsSpokenWithoutBullets() {
        XCTAssertEqual(UnderstandText.spokenMask("••••1a2B"), "Key saved, ending in 1a2B")
        XCTAssertEqual(UnderstandText.spokenMask("••••"), "Key saved")
        XCTAssertEqual(KeyStore.masked("short"), "••••")
    }
}
