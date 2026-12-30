import Foundation

/// Asks Google Gemini what is happening in one small still (opt-in, the owner's own key).
/// The key goes in the `x-goog-api-key` header, never in the URL. Nothing here logs the key,
/// the image or a request/response body.
struct GeminiClient: Sendable {
    enum Failure: Error, Equatable, Sendable {
        case badKey, keyBlocked, unavailableHere, quota, serverBusy, timeout, offline, garbled, noKey

        /// Plain words for the user.
        var userMessage: String {
            switch self {
            case .badKey: return "Your Gemini key isn't working. Using Apple's model."
            case .keyBlocked: return "Google blocked this Gemini key. Using Apple's model."
            case .unavailableHere: return "Gemini isn't available here. Using Apple's model."
            case .quota: return "Gemini limit reached. Using Apple's model for now."
            case .serverBusy: return "Gemini is busy. Using Apple's model."
            case .timeout: return "Gemini took too long. Using Apple's model."
            case .offline: return "No internet. Using Apple's model."
            case .garbled: return "Gemini's answer didn't make sense. Using Apple's model."
            case .noKey: return "Add a Gemini key in Settings to use it. Using Apple's model."
            }
        }

        /// Worth telling the user (once per session): something they can fix or should know.
        /// Timeouts, busy servers and odd answers just fall back quietly.
        var tellsUser: Bool {
            switch self {
            case .badKey, .keyBlocked, .quota, .noKey, .unavailableHere: return true
            default: return false
            }
        }
    }

    static let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/"
    static let defaultTimeout: TimeInterval = 2.5

    let session: URLSession
    let timeout: TimeInterval

    static let sharedSession = makeSession()

    init(session: URLSession = GeminiClient.sharedSession, timeout: TimeInterval = GeminiClient.defaultTimeout) {
        self.session = session
        self.timeout = timeout
    }

    func with(timeout: TimeInterval) -> GeminiClient { GeminiClient(session: session, timeout: timeout) }

    /// Ephemeral: no cache, no cookies, no credential storage. Tests pass a URLProtocol stub.
    static func makeSession(protocolClasses: [AnyClass]? = nil) -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.httpCookieStorage = nil
        c.urlCredentialStorage = nil
        c.waitsForConnectivity = false
        c.timeoutIntervalForRequest = 10
        c.timeoutIntervalForResource = 15
        if let protocolClasses { c.protocolClasses = protocolClasses }
        return URLSession(configuration: c)
    }

    // MARK: - Reading a still

    /// The reading for one JPEG still, or why not. Never throws; honours task cancellation
    /// (reported as `.timeout`).
    func read(jpeg: Data, model: SceneModel, key: String?) async -> Result<SceneReading, Failure> {
        guard model.isOnline else { return .failure(.unavailableHere) }
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return .failure(.noKey) }
        let start = Date()
        let request = Self.makeRequest(jpeg: jpeg, model: model, key: key, timeout: timeout)
        let sent = await send(request)
        switch sent {
        case .failure(let f): return .failure(f)
        case .success(let data):
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            guard let raw = Self.parse(data) else { return .failure(.garbled) }
            guard let reading = SceneValidator.validate(raw, source: model, ms: ms) else { return .failure(.garbled) }
            return .success(reading)
        }
    }

    /// A tiny text-only request for Settings: nil means the key works.
    func testKey(_ key: String, model: SceneModel = .flashLite) async -> Failure? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return .noKey }
        guard model.isOnline else { return .unavailableHere }
        let body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": "Reply with the word OK."]]]],
            "generationConfig": ["maxOutputTokens": 8, "thinkingConfig": ["thinkingLevel": model.thinkingLevel ?? "MINIMAL"]],
        ]
        let request = Self.request(model: model, key: key, body: body, timeout: max(timeout, 8))
        let client = with(timeout: max(timeout, 8))
        switch await client.send(request) {
        case .success: return nil
        case .failure(let f): return f
        }
    }

    /// Sends a request with a hard deadline; HTTP and network errors mapped to `Failure`.
    private func send(_ request: URLRequest) async -> Result<Data, Failure> {
        let session = self.session
        let result: Result<Data, Failure>? = await Deadline.run(seconds: timeout) { () async -> Result<Data, Failure> in
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else { return .failure(.garbled) }
                if let f = Self.mapStatus(http.statusCode, body: data) { return .failure(f) }
                return .success(data)
            } catch {
                return .failure(Self.mapError(error))
            }
        }
        return result ?? .failure(.timeout)
    }

    // MARK: - Request (pure, tested)

    static func url(for model: SceneModel) -> URL {
        URL(string: endpoint + model.rawValue + ":generateContent")!
    }

    static func makeRequest(jpeg: Data, model: SceneModel, key: String, timeout: TimeInterval = defaultTimeout) -> URLRequest {
        var config: [String: Any] = [
            "responseMimeType": "application/json",
            "responseJsonSchema": schema,
            "mediaResolution": "MEDIA_RESOLUTION_MEDIUM",
            "maxOutputTokens": 600,
            "temperature": 0.4,
        ]
        if let level = model.thinkingLevel { config["thinkingConfig"] = ["thinkingLevel": level] }
        let body: [String: Any] = [
            "contents": [[
                "role": "user",
                "parts": [
                    ["inline_data": ["mime_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
                    ["text": prompt],
                ],
            ]],
            "generationConfig": config,
        ]
        return request(model: model, key: key, body: body, timeout: timeout)
    }

    private static func request(model: SceneModel, key: String, body: [String: Any], timeout: TimeInterval) -> URLRequest {
        var r = URLRequest(url: url(for: model), cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    static let prompt = """
        You are a photographer next to the user. Look at this camera frame and say what is HAPPENING. \
        caption: 2–5 exact words naming who or what and the action, like "Woman reading menu" or "Papaya on a plate". \
        Never use vague words: object, thing, item, detail, person, people, scene, image, photo, picture, stuff, something, someone, shot, view, area, background, close-up. \
        mustKeep: things that must stay in frame for the photo to make sense (her face, hands, the menu). \
        ideas: 3–4 clearly different shots (use close, medium and wide). name is 2–3 words. \
        tip is one short step the person can do right now with a phone (step left, crouch, wait for them to look up); \
        no gear, no editing. Never guess names or brands.
        """

    static var schema: [String: Any] { [
        "type": "object",
        "properties": [
            "caption": ["type": "string"],
            "subject": ["type": "string"],
            "action": ["type": "string"],
            "setting": ["type": "string"],
            "mustKeep": ["type": "array", "items": ["type": "string"], "maxItems": 4],
            "ideas": [
                "type": "array", "minItems": 3, "maxItems": 4,
                "items": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string"],
                        "distance": ["type": "string", "enum": ["close", "medium", "wide"]],
                        "height": ["type": "string", "enum": ["low", "chest", "eye", "high"]],
                        "tip": ["type": "string"],
                    ],
                    "required": ["name", "distance", "height", "tip"],
                ],
            ],
        ],
        "required": ["caption", "subject", "action", "setting", "mustKeep", "ideas"],
    ] }

    // MARK: - Response (pure, tested)

    private struct Envelope: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable { var text: String?; var thought: Bool? }
                var parts: [Part]?
            }
            var content: Content?
            var finishReason: String?
        }
        var candidates: [Candidate]?
    }

    /// The model's JSON answer, or nil if it is cut short, blocked or not the JSON asked for.
    static func parse(_ data: Data) -> RawSceneReading? {
        guard let env = try? JSONDecoder().decode(Envelope.self, from: data),
              let first = env.candidates?.first, first.finishReason == "STOP" else { return nil }
        let text = (first.content?.parts ?? []).filter { $0.thought != true }.compactMap(\.text).joined()
        guard let json = text.data(using: .utf8), !json.isEmpty else { return nil }
        return try? JSONDecoder().decode(RawSceneReading.self, from: json)
    }

    static func mapStatus(_ status: Int, body: Data) -> Failure? {
        switch status {
        case 200..<300: return nil
        case 401: return .badKey
        case 403: return .keyBlocked
        case 429: return .quota
        case 500..<600: return .serverBusy
        case 400:
            let text = String(decoding: body, as: UTF8.self)
            if text.contains("API_KEY_INVALID") { return .badKey }
            if text.contains("FAILED_PRECONDITION") { return .unavailableHere }
            return .garbled
        case 404: return .unavailableHere   // The model id isn't offered to this key.
        default: return .garbled
        }
    }

    static func mapError(_ error: Error) -> Failure {
        if error is CancellationError { return .timeout }
        guard let u = error as? URLError else { return .garbled }
        switch u.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dataNotAllowed,
             .cannotConnectToHost, .internationalRoamingOff:
            return .offline
        case .timedOut, .cancelled: return .timeout
        default: return .garbled
        }
    }
}
