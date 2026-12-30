import CoreGraphics
import ImageIO
import XCTest
@testable import CoachCam

// MARK: - Fake Gemini server

/// Answers every request with the reply set by the test (status + body, a delay, or a network
/// error) and records what was sent. Statics are guarded by a lock.
final class StubURLProtocol: URLProtocol {
    struct Reply {
        var status = 200
        var body = Data()
        var delay: Double = 0
        var error: URLError?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _reply: Reply?
    nonisolated(unsafe) private static var _sent: [(request: URLRequest, body: Data)] = []
    nonisolated(unsafe) private static var _stoppedBeforeReply = 0

    static var reply: Reply? {
        get { lock.lock(); defer { lock.unlock() }; return _reply }
        set { lock.lock(); _reply = newValue; lock.unlock() }
    }

    static var sent: [(request: URLRequest, body: Data)] {
        lock.lock(); defer { lock.unlock() }; return _sent
    }

    /// Requests whose loading was stopped (the URLSession task cancelled) before the reply.
    static var stoppedBeforeReply: Int {
        lock.lock(); defer { lock.unlock() }; return _stoppedBeforeReply
    }

    static func reset() {
        lock.lock(); _reply = nil; _sent = []; _stoppedBeforeReply = 0; lock.unlock()
    }

    private let stopLock = NSLock()
    private var stopped = false
    private var isStopped: Bool { stopLock.lock(); defer { stopLock.unlock() }; return stopped }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.body(of: request)
        Self.lock.lock(); Self._sent.append((request, body)); Self.lock.unlock()
        guard let r = Self.reply else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        let url = request.url!
        // Strong on purpose: after a cancel URLSession lets go of the protocol, and a weak
        // reference would hide that the request was stopped before the reply.
        let deliver = { [self] in
            guard !self.isStopped else {
                Self.lock.lock(); Self._stoppedBeforeReply += 1; Self.lock.unlock()
                return
            }
            if let e = r.error {
                self.client?.urlProtocol(self, didFailWithError: e)
                return
            }
            let response = HTTPURLResponse(url: url, statusCode: r.status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: r.body)
            self.client?.urlProtocolDidFinishLoading(self)
        }
        if r.delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + r.delay, execute: deliver)
        } else {
            deliver()
        }
    }

    override func stopLoading() {
        stopLock.lock(); stopped = true; stopLock.unlock()
    }

    /// URLProtocol sees the body as a stream, not `httpBody`.
    private static func body(of request: URLRequest) -> Data {
        if let b = request.httpBody { return b }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}

/// Stands in for Apple's model.
struct StubSceneReader: SceneReader {
    var isAvailable = true
    var reading: SceneReading?
    var delay: Double = 0
    func read(still: CGImage) async -> SceneReading? {
        if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        return reading
    }
}

// MARK: - Tests

final class UnderstandTests: XCTestCase {
    let key = "test-key-not-real-0000"

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
    }

    override func tearDown() {
        StubURLProtocol.reset()
        super.tearDown()
    }

    // Helpers

    func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: StubURLProtocol.self).url(forResource: name, withExtension: "json"),
                                "\(name).json missing from the test bundle")
        return try Data(contentsOf: url)
    }

    func client(timeout: Double = 2.5) -> GeminiClient {
        GeminiClient(session: GeminiClient.makeSession(protocolClasses: [StubURLProtocol.self]), timeout: timeout)
    }

    func reply(_ name: String, status: Int = 200, delay: Double = 0) throws {
        StubURLProtocol.reply = .init(status: status, body: try fixture(name), delay: delay)
    }

    func still(width: Int = 1200, height: Int = 1600) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(red: 0.8, green: 0.5, blue: 0.3, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(red: 0.1, green: 0.2, blue: 0.6, alpha: 1)
        ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 3))
        return ctx.makeImage()!
    }

    var jpeg: Data { Data([0xFF, 0xD8, 0xFF, 0xD9]) }

    func appleReading(_ caption: String = "Apple says hello") -> SceneReading {
        SceneReading(caption: caption, subject: "", action: "", setting: "", mustKeep: [],
                     ideas: [.init(name: "Close look", distance: .close, height: .chest, tip: "Step in"),
                             SceneReading.Idea(name: "Half body", distance: .medium, height: .eye, tip: "Step back"),
                             SceneReading.Idea(name: "Whole street", distance: .wide, height: .chest, tip: "Back up")],
                     source: .apple, ms: 5)
    }

    func failure(_ r: Result<SceneReading, GeminiClient.Failure>) -> GeminiClient.Failure? {
        if case .failure(let f) = r { return f }
        return nil
    }

    // MARK: Gemini client

    func testOkReplyIsParsedAndThoughtsSkipped() async throws {
        try reply("gemini-ok")
        let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
        guard case .success(let reading) = r else { return XCTFail("expected a reading, got \(r)") }
        XCTAssertEqual(reading.caption, "Woman reading menu")
        XCTAssertEqual(reading.source, .flashLite)
        XCTAssertEqual(reading.ideas.count, 3)
        XCTAssertEqual(Set(reading.ideas.map(\.distance)), [.close, .medium, .wide])
        XCTAssertEqual(reading.mustKeep, ["her face", "the menu", "hands"])
    }

    func testRequestKeepsKeyOutOfURLAndSetsModelAndThinking() async throws {
        try reply("gemini-ok")
        _ = await client().read(jpeg: jpeg, model: .flash, key: key)
        let sent = try XCTUnwrap(StubURLProtocol.sent.first)
        let url = try XCTUnwrap(sent.request.url?.absoluteString)
        XCTAssertEqual(url, "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:generateContent")
        XCTAssertFalse(url.contains("key="))
        XCTAssertFalse(url.contains(key))
        XCTAssertEqual(sent.request.value(forHTTPHeaderField: "x-goog-api-key"), key)
        XCTAssertEqual(sent.request.httpMethod, "POST")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: sent.body) as? [String: Any])
        let config = try XCTUnwrap(body["generationConfig"] as? [String: Any])
        XCTAssertEqual((config["thinkingConfig"] as? [String: Any])?["thinkingLevel"] as? String, "LOW")
    }

    func testRequestShapeForEveryGeminiModel() throws {
        for model in SceneModel.allCases where model.isOnline {
            let r = GeminiClient.makeRequest(jpeg: jpeg, model: model, key: key)
            XCTAssertEqual(r.url?.absoluteString,
                           "https://generativelanguage.googleapis.com/v1beta/models/\(model.rawValue):generateContent")
            XCTAssertFalse(r.url!.absoluteString.contains("key="))
            XCTAssertEqual(r.value(forHTTPHeaderField: "x-goog-api-key"), key)
            XCTAssertEqual(r.timeoutInterval, 2.5, accuracy: 0.01)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: r.httpBody ?? Data()) as? [String: Any])
            let config = try XCTUnwrap(body["generationConfig"] as? [String: Any])
            let level = (config["thinkingConfig"] as? [String: Any])?["thinkingLevel"] as? String
            XCTAssertEqual(level, model == .flash ? "LOW" : "MINIMAL", model.rawValue)
            XCTAssertEqual(config["responseMimeType"] as? String, "application/json")
            XCTAssertEqual(config["mediaResolution"] as? String, "MEDIA_RESOLUTION_MEDIUM")
            XCTAssertEqual(config["maxOutputTokens"] as? Int, 600)
            XCTAssertEqual(config["temperature"] as? Double ?? 0, 0.4, accuracy: 0.001)
            let schema = try XCTUnwrap(config["responseJsonSchema"] as? [String: Any])
            XCTAssertEqual(Set(schema["required"] as? [String] ?? []),
                           ["caption", "subject", "action", "setting", "mustKeep", "ideas"])
            let contents = try XCTUnwrap(body["contents"] as? [[String: Any]])
            let parts = try XCTUnwrap(contents.first?["parts"] as? [[String: Any]])
            let inline = try XCTUnwrap(parts.first?["inline_data"] as? [String: Any])
            XCTAssertEqual(inline["mime_type"] as? String, "image/jpeg")
            XCTAssertEqual(inline["data"] as? String, jpeg.base64EncodedString())
            XCTAssertEqual(parts.last?["text"] as? String, GeminiClient.prompt)
        }
        XCTAssertNil(SceneModel.apple.thinkingLevel)
        XCTAssertEqual(SceneModel.default, .flashLite)
    }

    func testSlowReplyTimesOut() async throws {
        try reply("gemini-ok", delay: 3)
        let start = Date()
        let r = await client(timeout: 0.3).read(jpeg: jpeg, model: .flashLite, key: key)
        XCTAssertEqual(failure(r), .timeout)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }

    func testHTTPErrorsMapToPlainFailures() async throws {
        let cases: [(String?, Int, GeminiClient.Failure)] = [
            ("gemini-error-badkey", 400, .badKey),
            (nil, 401, .badKey),
            (nil, 403, .keyBlocked),
            ("gemini-error-precondition", 400, .unavailableHere),
            ("gemini-error-quota", 429, .quota),
            (nil, 503, .serverBusy),
            (nil, 500, .serverBusy),
        ]
        for (name, status, expected) in cases {
            StubURLProtocol.reply = .init(status: status, body: try name.map(fixture) ?? Data("{}".utf8))
            let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
            XCTAssertEqual(failure(r), expected, "\(status) \(name ?? "")")
        }
        XCTAssertEqual(GeminiClient.Failure.badKey.userMessage, "Your Gemini key isn't working. Using Apple's model.")
        XCTAssertEqual(GeminiClient.Failure.noKey.userMessage, "Add a Gemini key in Settings to use it. Using Apple's model.")
        XCTAssertEqual(GeminiClient.Failure.quota.userMessage, "Gemini limit reached. Using Apple's model for now.")
    }

    func testOfflineErrors() async throws {
        for code in [URLError.Code.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dataNotAllowed] {
            StubURLProtocol.reply = .init(error: URLError(code))
            let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
            XCTAssertEqual(failure(r), .offline, "\(code)")
        }
    }

    func testGarbledTruncatedAndMaxTokensAreRejected() async throws {
        for name in ["gemini-garbled", "gemini-max-tokens"] {
            try reply(name)
            let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
            XCTAssertEqual(failure(r), .garbled, name)
        }
        StubURLProtocol.reply = .init(status: 200, body: Data("not json at all".utf8))
        let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
        XCTAssertEqual(failure(r), .garbled)
    }

    func testNoKeySendsNothing() async {
        let r = await client().read(jpeg: jpeg, model: .flashLite, key: "   ")
        XCTAssertEqual(failure(r), .noKey)
        XCTAssertTrue(StubURLProtocol.sent.isEmpty)
    }

    func testTestKey() async throws {
        StubURLProtocol.reply = .init(status: 200, body: Data("{}".utf8))
        let ok = await client().testKey(key)
        XCTAssertNil(ok)
        let sent = try XCTUnwrap(StubURLProtocol.sent.last)
        XCTAssertFalse(sent.request.url!.absoluteString.contains("key="))
        XCTAssertFalse(String(decoding: sent.body, as: UTF8.self).contains("inline_data"))
        try reply("gemini-error-badkey", status: 400)
        let bad = await client().testKey(key)
        XCTAssertEqual(bad, .badKey)
    }

    // MARK: Validator

    func testBannedCaptionIsDroppedNotInvented() async throws {
        try reply("gemini-banned-caption")
        let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
        guard case .success(let reading) = r else { return XCTFail("ideas were fine; expected a reading") }
        XCTAssertNil(reading.caption)
        XCTAssertEqual(reading.ideas.count, 3)
    }

    func testThreeSameDistanceIdeasAreInvalid() async throws {
        try reply("gemini-same-distance")
        let r = await client().read(jpeg: jpeg, model: .flashLite, key: key)
        XCTAssertEqual(failure(r), .garbled)
    }

    func testCaptionRules() {
        XCTAssertEqual(SceneValidator.caption("woman reading menu."), "Woman reading menu")
        XCTAssertEqual(SceneValidator.caption("Papaya on a plate"), "Papaya on a plate")
        XCTAssertNil(SceneValidator.caption("Menu"))                               // 1 word
        XCTAssertNil(SceneValidator.caption("A man and his dog at the park"))      // 8 words
        XCTAssertNil(SceneValidator.caption("Person at desk"))                     // vague
        XCTAssertNil(SceneValidator.caption("Two things on table"))                // plural vague
        XCTAssertNil(SceneValidator.caption("Room 101 door"))                      // digits
        XCTAssertNil(SceneValidator.caption("Extraordinarily magnificent unbelievable scenery"))   // > 40 chars
        XCTAssertEqual(SceneValidator.caption("Dog's well-earned nap"), "Dog's well-earned nap")
        // Generic captions the tester found.
        for vague in ["Something on table", "Someone sitting down", "Close-up shot", "Closeup of cake", "View of room",
                      "Sunny area", "Blurry background", "Wide shots"] {
            XCTAssertNil(SceneValidator.caption(vague), vague)
        }
        // Idea names may still say close-up or view.
        XCTAssertNotNil(SceneValidator.idea(.init(name: "Face close-up", distance: "close", height: "eye", tip: "Step in")))
    }

    func testIdeaRulesDedupeAndMustKeep() {
        let raw = RawSceneReading(
            caption: "Cat on sofa", subject: "cat", action: "sleeping", setting: "living room",
            mustKeep: ["the cat", "the whole red sofa cushion", "the cat", "window", "lamp", "rug"],
            ideas: [
                RawSceneReading.RawIdea(name: "Sleepy face", distance: "close", height: "low", tip: "Crouch to its level"),
                RawSceneReading.RawIdea(name: "sleepy face", distance: "medium", height: "eye", tip: "Duplicate name"),
                RawSceneReading.RawIdea(name: "Sofa", distance: "medium", height: "eye", tip: "One word name"),
                RawSceneReading.RawIdea(name: "Cat on sofa", distance: "medium", height: "sideways", tip: "Step back a little"),
                RawSceneReading.RawIdea(name: "Living room", distance: "far", height: "eye", tip: "Unknown distance"),
                RawSceneReading.RawIdea(name: "Living room", distance: "wide", height: "high", tip: String(repeating: "x", count: 81)),
                RawSceneReading.RawIdea(name: "Whole room", distance: "WIDE", height: "high", tip: "Hold the phone up high"),
            ])
        let r = SceneValidator.validate(raw, source: .apple, ms: 1)
        XCTAssertEqual(r?.ideas.map(\.name), ["Sleepy face", "Cat on sofa", "Whole room"])
        XCTAssertEqual(r?.ideas[1].height, .chest)   // Unknown height → chest.
        XCTAssertEqual(r?.mustKeep, ["the cat", "window", "lamp", "rug"])
    }

    // MARK: Still encoder

    func testStillEncoderIs768WithNoMetadata() throws {
        let data = try XCTUnwrap(StillEncoder.jpeg(still(width: 3024, height: 4032)))
        let src = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        let w = props[kCGImagePropertyPixelWidth] as? Int ?? 0, h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        XCTAssertEqual(max(w, h), 768)
        XCTAssertEqual(w, 576)
        XCTAssertNil(props[kCGImagePropertyExifDictionary])
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
        XCTAssertFalse(StillEncoder.segmentMarkers(data).contains(0xE1), "an APP1 (EXIF/XMP) segment is in the JPEG")
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
    }

    func testStripMetadataDropsApp1() {
        // SOI, APP1 "Exif" (len 8), APP0 (len 4), SOS (len 2), data, EOI.
        let jpeg: [UInt8] = [0xFF, 0xD8,
                             0xFF, 0xE1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00,
                             0xFF, 0xE0, 0x00, 0x04, 0x01, 0x02,
                             0xFF, 0xDA, 0x00, 0x02, 0x11, 0x22, 0xFF, 0xD9]
        let out = StillEncoder.stripMetadata(Data(jpeg))
        XCTAssertEqual(StillEncoder.segmentMarkers(out), [0xE0, 0xDA])
        XCTAssertEqual(Array(out), [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x01, 0x02,
                                    0xFF, 0xDA, 0x00, 0x02, 0x11, 0x22, 0xFF, 0xD9])
    }

    // MARK: Orchestrator

    @MainActor
    func testSlowGeminiFallsBackToApple() async throws {
        try reply("gemini-ok", delay: 3)
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   geminiDeadline: 0.3, totalBudget: 1.5, isOnline: { true })
        let start = Date()
        let o = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertEqual(o.source, .apple)
        XCTAssertEqual(o.geminiFailure, .timeout)
        XCTAssertEqual(o.reading?.caption, "Apple says hello")
        XCTAssertNil(o.userMessage)   // A timeout falls back quietly.
        XCTAssertTrue(o.fresh)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.0)
    }

    @MainActor
    func testNoAppleEitherMeansRules() async throws {
        try reply("gemini-ok", delay: 3)
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(isAvailable: false),
                                   geminiDeadline: 0.3, totalBudget: 1, isOnline: { true })
        let o = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertNil(o.reading)
        XCTAssertNil(o.source)
    }

    @MainActor
    func testNoConsentOrOfflineSkipsGeminiAtOnce() async throws {
        try reply("gemini-ok")
        let apple = StubSceneReader(reading: appleReading())
        let noConsent = SceneUnderstanding(gemini: client(), apple: apple, isOnline: { true })
        let a = await noConsent.read(still: still(), model: .flashLite, consentGiven: false, key: key)
        XCTAssertEqual(a.source, .apple)
        XCTAssertNil(a.userMessage)
        let offline = SceneUnderstanding(gemini: client(), apple: apple, isOnline: { false })
        let b = await offline.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertEqual(b.source, .apple)
        XCTAssertEqual(b.geminiFailure, .offline)
        XCTAssertTrue(StubURLProtocol.sent.isEmpty, "nothing may be sent without consent or when offline")
    }

    @MainActor
    func testBadKeyToldOnceThenNotRetried() async throws {
        try reply("gemini-error-badkey", status: 400)
        // Its own key: a request left over from the previous test can't be counted here.
        let badKey = "test-bad-key-not-real-1111"
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   budget: GeminiBudget(minGap: 0), defaults: defaults(), isOnline: { true })
        let first = await u.read(still: still(), model: .flashLite, consentGiven: true, key: badKey)
        XCTAssertEqual(first.userMessage, "Your Gemini key isn't working. Using Apple's model.")
        XCTAssertEqual(first.source, .apple)
        u.reset()
        let second = await u.read(still: still(), model: .flashLite, consentGiven: true, key: badKey)
        XCTAssertNil(second.userMessage)
        let mine = StubURLProtocol.sent.filter { $0.request.value(forHTTPHeaderField: "x-goog-api-key") == badKey }
        XCTAssertEqual(mine.count, 1, "a known bad key isn't sent again")
    }

    /// A fresh, empty settings store for one test.
    func defaults(_ name: String = #function) -> UserDefaults {
        let suite = "test." + name
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    @MainActor
    func testNoKeyToldOnceEverAndOnlyAfterChoosingGemini() async {
        // Default user (never chose a model), no key: Apple, nothing said, nothing sent.
        let d = defaults()
        let quiet = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                       defaults: d, isOnline: { true })
        let a = await quiet.read(still: still(), model: .flashLite, consentGiven: false, key: nil)
        XCTAssertNil(a.userMessage)
        XCTAssertEqual(a.source, .apple)
        // Chose Gemini themselves: told once…
        UnderstandSettings.choose(.flashLite, defaults: d)
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   defaults: d, isOnline: { true })
        let b = await u.read(still: still(), model: .flashLite, consentGiven: false, key: nil)
        XCTAssertEqual(b.userMessage, GeminiClient.Failure.noKey.userMessage)
        XCTAssertEqual(b.source, .apple)
        // …and never again, not even after a restart (a new instance, same settings).
        let later = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                       defaults: d, isOnline: { true })
        let c = await later.read(still: still(), model: .flashLite, consentGiven: true, key: nil)
        XCTAssertNil(c.userMessage)
        XCTAssertTrue(StubURLProtocol.sent.isEmpty)
    }

    // MARK: Gemini call budget

    @MainActor
    func testSameSceneReusesTheLastReadingWithoutACall() async throws {
        try reply("gemini-ok")
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   budget: GeminiBudget(minGap: 0), defaults: defaults(), isOnline: { true })
        let fp: UInt64 = 0xF0F0_F0F0_1234_5678
        let first = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key, fingerprint: fp)
        XCTAssertEqual(first.reading?.caption, "Woman reading menu")
        for i in 0..<5 {
            u.reset()   // After each shot: a new look on the same table.
            let again = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key,
                                     fingerprint: fp ^ UInt64(i))   // A few bits of jitter.
            XCTAssertEqual(again.reading?.caption, "Woman reading menu")
            XCTAssertEqual(again.source, .flashLite)
        }
        XCTAssertEqual(StubURLProtocol.sent.count, 1, "same scene within 60 s: one call")
    }

    @MainActor
    func testSecondCallWithinSixSecondsUsesApple() async throws {
        try reply("gemini-ok")
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   defaults: defaults(), isOnline: { true })
        _ = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key, fingerprint: 0)
        u.reset()
        let second = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key, fingerprint: ~0)
        XCTAssertEqual(second.source, .apple)
        XCTAssertNil(second.userMessage, "over the budget: quietly")
        XCTAssertEqual(StubURLProtocol.sent.count, 1)
    }

    @MainActor
    func testDayCapIsKeptAcrossRestarts() async throws {
        try reply("gemini-ok")
        let d = defaults()
        d.set(GeminiBudget.dayString(Date()), forKey: SceneUnderstanding.dayKey)
        d.set(300, forKey: SceneUnderstanding.dayCountKey)
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   defaults: d, isOnline: { true })
        let o = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertEqual(o.source, .apple)
        XCTAssertTrue(StubURLProtocol.sent.isEmpty, "300 today: no call")
        // Yesterday's count doesn't carry over; a call is saved with today's date.
        d.set("2000-01-01", forKey: SceneUnderstanding.dayKey)
        let fresh = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                       defaults: d, isOnline: { true })
        let p = await fresh.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertEqual(p.source, .flashLite)
        XCTAssertEqual(d.integer(forKey: SceneUnderstanding.dayCountKey), 1)
        XCTAssertEqual(d.string(forKey: SceneUnderstanding.dayKey), GeminiBudget.dayString(Date()))
    }

    @MainActor
    func testResetCancelsTheRequestOnItsWay() async throws {
        try reply("gemini-ok", delay: 1.2)
        let u = SceneUnderstanding(gemini: client(timeout: 3), apple: StubSceneReader(reading: appleReading()),
                                   geminiDeadline: 3, defaults: defaults(), isOnline: { true })
        let start = Date()
        async let o = u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(u.budget.inFlight)
        u.reset()
        let outcome = await o
        XCTAssertFalse(outcome.fresh)
        XCTAssertNil(outcome.reading, "a stale look doesn't ask Apple either")
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0, "returns at once, doesn't wait for the reply")
        XCTAssertFalse(u.budget.inFlight)
        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(StubURLProtocol.stoppedBeforeReply, 1, "the URLSession task itself was cancelled")
    }

    @MainActor
    func testLateAnswerAfterFreezeDoesNotReplaceShownResult() async throws {
        try reply("gemini-ok")
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   budget: GeminiBudget(minGap: 0), defaults: defaults(), isOnline: { true })
        let first = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertTrue(first.fresh)
        XCTAssertEqual(u.shown?.reading?.caption, "Woman reading menu")
        u.freeze()
        try reply("gemini-late")
        let late = await u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        XCTAssertFalse(late.fresh)
        XCTAssertEqual(late.reading?.caption, "Papaya on a plate")
        XCTAssertEqual(u.shown?.reading?.caption, "Woman reading menu")
        u.reset()
        XCTAssertNil(u.shown)
    }

    @MainActor
    func testAnswerFromBeforeResetIsStale() async throws {
        try reply("gemini-ok", delay: 0.4)
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()),
                                   geminiDeadline: 2, isOnline: { true })
        async let o = u.read(still: still(), model: .flashLite, consentGiven: true, key: key)
        try await Task.sleep(nanoseconds: 100_000_000)
        u.reset()
        let outcome = await o
        XCTAssertFalse(outcome.fresh)
        XCTAssertNil(u.shown)
    }

    @MainActor
    func testCompareGivesOneRowPerModel() async throws {
        try reply("gemini-ok")
        let u = SceneUnderstanding(gemini: client(), apple: StubSceneReader(reading: appleReading()), isOnline: { true })
        let rows = await u.compare(still: still(), consentGiven: true, key: key)
        XCTAssertEqual(rows.map(\.model), SceneModel.allCases)
        for r in rows where r.model.isOnline { XCTAssertEqual(r.caption, "Woman reading menu", r.model.rawValue) }
        XCTAssertEqual(rows.last?.caption, "Apple says hello")
        XCTAssertEqual(StubURLProtocol.sent.count, 3)
        let noKey = await u.compare(still: still(), consentGiven: true, key: nil)
        XCTAssertEqual(noKey.filter { $0.error != nil }.count, 3)
    }

    // MARK: Key store

    func testMaskedKeyShowsOnlyLastFour() {
        XCTAssertEqual(KeyStore.masked("fakeKeyExampleExample1a2B"), "••••1a2B")
        XCTAssertEqual(KeyStore.masked("  short "), "••••")
    }

    func testKeyStoreRoundTrip() throws {
        let saved = KeyStore.save("  \(key)\n")
        try XCTSkipUnless(saved, "Keychain isn't available to this test host")
        XCTAssertEqual(KeyStore.load(), key)
        XCTAssertTrue(KeyStore.delete())
        XCTAssertNil(KeyStore.load())
    }

    // MARK: Apple's picker gets the picture only

    func testImageQuestionHasNoFrameDescriptions() {
        let q = OnDeviceShotPicker.imageQuestion(count: 3)
        for word in ["lens", "in the middle", "on the left", "an object", "a person", "the place looks like"] {
            XCTAssertFalse(q.lowercased().contains(word), word)
        }
    }

    // MARK: Idea placer

    /// A woman (face near the top) standing in the middle of the view.
    func womanInput() -> ShotFinder.Input {
        let woman = StableSubject(id: 1, kind: .person, box: CGRect(x: 0.35, y: 0.2, width: 0.3, height: 0.7),
                                  confidence: 0.9, eyesOpen: true, speed: 0)
        return ShotFinder.Input(subjects: [woman], zoom: 1, lenses: [1, 2, 4],
                                faces: [CGRect(x: 0.43, y: 0.22, width: 0.14, height: 0.12)])
    }

    func option(_ id: Int, _ kind: ShotOption.Kind, _ rect: CGRect, lens: CGFloat, score: Double,
                subject: Int? = 1, notes: String = "") -> ShotOption {
        ShotOption(id: id, kind: kind, rect: rect, lens: lens, score: score, subjectID: subject,
                   subjectKind: subject == nil ? nil : .person, notes: notes)
    }

    func testIdeaPlacerNeverCutsAFaceAndGivesDistinctFrames() {
        let input = womanInput()
        let wide = option(1, .wide, CGRect(x: 0, y: 0, width: 1, height: 1), lens: 1, score: 0.5, subject: nil)
        let waistUp = option(2, .subject, CGRect(x: 0.25, y: 0.1, width: 0.5, height: 0.5), lens: 2, score: 0.6)
        let cutsFace = option(3, .subject, CGRect(x: 0.25, y: 0.3, width: 0.5, height: 0.5), lens: 2, score: 0.9)
        let noted = option(4, .subject, CGRect(x: 0.0, y: 0.1, width: 0.5, height: 0.5), lens: 2, score: 0.95,
                           notes: "fill 0.40, cuts person")
        let face = option(5, .detail, CGRect(x: 0.375, y: 0.155, width: 0.25, height: 0.25), lens: 4, score: 0.5)
        let nearDup = option(6, .subject, CGRect(x: 0.26, y: 0.11, width: 0.5, height: 0.5), lens: 2, score: 0.55)
        let reading = SceneReading(
            caption: "Woman reading menu", subject: "woman", action: "reading", setting: "cafe",
            mustKeep: ["her face", "the menu"],
            ideas: [.init(name: "Face close-up", distance: .close, height: .eye, tip: "Step in"),
                    SceneReading.Idea(name: "Waist-up portrait", distance: .medium, height: .chest, tip: "Step back"),
                    SceneReading.Idea(name: "Whole street", distance: .wide, height: .chest, tip: "Back up"),
                    SceneReading.Idea(name: "Second portrait", distance: .medium, height: .low, tip: "Crouch")],
            source: .flashLite, ms: 400)
        let plan = IdeaPlacer.plan(reading, candidates: [wide, waistUp, cutsFace, noted, face, nearDup],
                                   input: input, firstPick: waistUp)

        XCTAssertEqual(plan.first, waistUp, "the first pick never changes")
        XCTAssertEqual(plan.firstIdea?.name, "Waist-up portrait")
        XCTAssertEqual(plan.placed.map(\.idea.name), ["Waist-up portrait", "Face close-up", "Whole street"])
        XCTAssertEqual(plan.placed.map(\.option.id), [2, 5, 1])
        for p in plan.placed {
            XCTAssertFalse(IdeaPlacer.cutsFace(p.option.rect, input.faces), "\(p.idea.name) cuts a face")
            XCTAssertFalse(p.option.notes.contains("cuts "))
        }
        for (i, a) in plan.placed.enumerated() {
            for b in plan.placed.dropFirst(i + 1) {
                XCTAssertLessThan(a.option.rect.iou(b.option.rect), 0.5, "\(a.idea.name) vs \(b.idea.name)")
            }
        }
    }

    func testIdeaPlacerKeepsFirstPickWhenNoIdeaFitsIt() {
        let input = womanInput()
        let wide = option(1, .wide, CGRect(x: 0, y: 0, width: 1, height: 1), lens: 1, score: 0.5, subject: nil)
        let waistUp = option(2, .subject, CGRect(x: 0.25, y: 0.1, width: 0.5, height: 0.5), lens: 2, score: 0.6)
        let reading = SceneReading(
            caption: nil, subject: "", action: "", setting: "", mustKeep: [],
            ideas: [.init(name: "Whole street", distance: .wide, height: .chest, tip: "Back up"),
                    SceneReading.Idea(name: "Hands close-up", distance: .close, height: .chest, tip: "Step in"),
                    SceneReading.Idea(name: "Low angle", distance: .wide, height: .low, tip: "Crouch")],
            source: .apple, ms: 900)
        let plan = IdeaPlacer.plan(reading, candidates: [wide, waistUp], input: input, firstPick: waistUp)
        XCTAssertEqual(plan.first, waistUp)
        XCTAssertNil(plan.firstIdea)
        // One wide frame only: the second wide idea and the close idea can't be placed.
        XCTAssertEqual(plan.placed.map(\.idea.name), ["Whole street"])
    }

    /// Vision's face box is brows to chin. A frame whose edge sits at the forehead or the chin
    /// passed the old check; padded by 15% a side, it's a cut.
    func testFrameEndingAtTheForeheadOrChinCutsTheFace() {
        let faces = womanInput().faces   // (0.43, 0.22, 0.14 × 0.12): top 0.22, chin 0.34
        let atForehead = CGRect(x: 0.25, y: 0.215, width: 0.5, height: 0.5)
        let atChin = CGRect(x: 0.3, y: 0.0, width: 0.4, height: 0.345)
        let roomy = CGRect(x: 0.25, y: 0.1, width: 0.5, height: 0.5)
        XCTAssertTrue(IdeaPlacer.cutsFace(atForehead, faces))
        XCTAssertTrue(IdeaPlacer.cutsFace(atChin, faces))
        XCTAssertFalse(IdeaPlacer.cutsFace(roomy, faces))
        // The view's own edge isn't a cut.
        XCTAssertFalse(IdeaPlacer.cutsFace(CGRect(x: 0, y: 0, width: 1, height: 1), faces))
    }
}
