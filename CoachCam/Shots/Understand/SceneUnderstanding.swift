import CoreGraphics
import Foundation
import Network

/// UNDERSTAND: what is happening in the view. Gemini (opt-in, own key) races a 2.5 s
/// deadline; then Apple's on-device model with what's left of the budget; then nothing (the
/// rules carry on alone). The first result shown is frozen: a later answer is only logged.
@MainActor
final class SceneUnderstanding {
    struct Outcome: Sendable {
        /// The validated reading, or nil: use the rules alone.
        var reading: SceneReading?
        /// Who answered (nil = rules).
        var source: SceneModel?
        /// Time from the call to the answer.
        var ms: Int
        /// Something to show the user once this session (bad key, no key, quota…), or nil.
        var userMessage: String?
        /// Why Gemini wasn't used, if it was tried or wanted (log, Compare).
        var geminiFailure: GeminiClient.Failure?
        /// False when it arrived after `freeze()` or `reset()`: don't show it.
        var fresh: Bool
    }

    struct CompareRow: Sendable, Identifiable {
        var model: SceneModel
        var caption: String?
        var ideaNames: [String]
        var ms: Int
        /// Plain words when this model gave nothing usable.
        var error: String?
        var id: String { model.rawValue }
    }

    // Budgets (seconds).
    var geminiDeadline: Double
    var totalBudget: Double
    var compareLimit: Double

    private let gemini: GeminiClient
    private let apple: any SceneReader
    private let isOnline: @Sendable () -> Bool

    /// The result on screen for the current scene.
    private(set) var shown: Outcome?
    private(set) var isFrozen = false
    private var generation = 0
    private var toldUser = Set<GeminiClient.Failure>()
    /// After a bad/blocked key or "not available here", Gemini isn't tried again this session
    /// (until the key changes); after a quota error, not for a minute.
    private var badKeyHash: Int?
    private var unavailableHere = false
    private var quotaUntil: Date?

    init(gemini: GeminiClient = GeminiClient(), apple: any SceneReader = AppleSceneReader(),
         geminiDeadline: Double = 2.5, totalBudget: Double = 3.5, compareLimit: Double = 8,
         isOnline: @escaping @Sendable () -> Bool = { NetworkWatch.shared.isOnline }) {
        self.gemini = gemini
        self.apple = apple
        self.geminiDeadline = geminiDeadline
        self.totalBudget = totalBudget
        self.compareLimit = compareLimit
        self.isOnline = isOnline
        NetworkWatch.shared.start()
    }

    /// A new scene (a new find, "look again"): unfreezes; answers still on their way are stale.
    func reset() {
        generation += 1
        isFrozen = false
        shown = nil
    }

    /// Call once the result is on screen: nothing replaces it until `reset()`.
    func freeze() { isFrozen = true }

    /// Reads the scene once. Never throws; always returns within about `totalBudget` seconds.
    func read(still: CGImage, model: SceneModel, consentGiven: Bool, key: String?) async -> Outcome {
        let gen = generation
        let start = Date()
        func elapsed() -> Double { Date().timeIntervalSince(start) }
        func ms() -> Int { Int(elapsed() * 1000) }

        var failure: GeminiClient.Failure?
        var reading: SceneReading?
        var source: SceneModel?

        if model.isOnline {
            switch geminiPlan(consentGiven: consentGiven, key: key) {
            case .skip(let why):
                failure = why
                log("gemini skipped: " + (why.map { String(describing: $0) } ?? "no consent"))
            case .go(let key):
                let client = gemini.with(timeout: geminiDeadline)
                let jpeg = await Task.detached(priority: .userInitiated) { StillEncoder.jpeg(still) }.value
                if let jpeg {
                    let result = await Deadline.run(seconds: geminiDeadline + 0.05) {
                        await client.read(jpeg: jpeg, model: model, key: key)
                    }
                    switch result ?? .failure(.timeout) {
                    case .success(let r): reading = r; source = model
                    case .failure(let f): failure = f; note(f, key: key)
                    }
                    let what = reading != nil ? "ok" : String(describing: failure ?? .garbled)
                    log("\(model.rawValue): \(what) in \(ms()) ms")
                } else {
                    log("couldn't make the still; gemini skipped")
                }
            }
        }

        if reading == nil, apple.isAvailable {
            let budget = max(1.0, totalBudget - elapsed())
            let apple = self.apple
            let t0 = Date()
            let r = await Deadline.run(seconds: budget, late: { late in
                let lateMs = Int(Date().timeIntervalSince(t0) * 1000)
                let caption = late?.caption ?? "no caption"
                Log.info("[UNDERSTAND] late apple answer after \(lateMs) ms (not shown): \(caption)")
            }) { await apple.read(still: still) }
            if let r = r ?? nil { reading = r; source = .apple }
            let what = reading != nil ? "ok" : (r == nil ? "timeout" : "nothing usable")
            log("apple: \(what) at \(ms()) ms")
        }

        if reading == nil { log("rules only at \(ms()) ms") }
        let caption = reading?.caption ?? "no caption"
        var outcome = Outcome(reading: reading, source: source, ms: ms(), userMessage: nil,
                              geminiFailure: failure, fresh: true)
        if gen != generation || isFrozen {
            outcome.fresh = false
            log("late answer from \(source?.rawValue ?? "rules") after \(outcome.ms) ms (not shown): \(caption)")
            return outcome
        }
        // A message the user can act on, once per session.
        if let f = failure, f.tellsUser, !toldUser.contains(f) {
            toldUser.insert(f)
            var message = f.userMessage
            if !apple.isAvailable {   // Don't promise Apple's model on a phone without it.
                message = message.replacingOccurrences(of: " Using Apple's model for now.", with: "")
                    .replacingOccurrences(of: " Using Apple's model.", with: "")
            }
            outcome.userMessage = message
        }
        shown = outcome
        if let r = reading {
            let ideas = r.ideas.map { "\($0.name) (\($0.distance.rawValue))" }.joined(separator: ", ")
            log("shown \(source?.rawValue ?? "?"): \"\(caption)\" · ideas \(ideas)")
        }
        return outcome
    }

    /// The same still to every model at once, each with its own `compareLimit`. Logged.
    func compare(still: CGImage, consentGiven: Bool, key: String?) async -> [CompareRow] {
        let jpeg = await Task.detached(priority: .userInitiated) { StillEncoder.jpeg(still) }.value
        let client = gemini.with(timeout: compareLimit)
        let apple = self.apple
        let limit = compareLimit
        let online = isOnline()
        var rows: [CompareRow] = []
        await withTaskGroup(of: CompareRow.self) { group in
            for model in SceneModel.allCases {
                group.addTask {
                    let start = Date()
                    func row(_ r: SceneReading?, _ error: String?) -> CompareRow {
                        CompareRow(model: model, caption: r?.caption, ideaNames: r?.ideas.map(\.name) ?? [],
                                   ms: Int(Date().timeIntervalSince(start) * 1000), error: error)
                    }
                    if model == .apple {
                        guard apple.isAvailable else { return row(nil, "Not on this iPhone") }
                        let r = await Deadline.run(seconds: limit) { await apple.read(still: still) }
                        switch r {
                        case .none: return row(nil, "Took too long")
                        case .some(.none): return row(nil, "No usable answer")
                        case .some(.some(let reading)): return row(reading, nil)
                        }
                    }
                    guard consentGiven else { return row(nil, "Not allowed to send") }
                    guard let key, !key.isEmpty else { return row(nil, "No key") }
                    guard online else { return row(nil, "Offline") }
                    guard let jpeg else { return row(nil, "Couldn't make the still") }
                    switch await client.read(jpeg: jpeg, model: model, key: key) {
                    case .success(let r): return row(r, nil)
                    case .failure(let f): return row(nil, f.userMessage.components(separatedBy: ".").first ?? "\(f)")
                    }
                }
            }
            for await r in group { rows.append(r) }
        }
        rows.sort { a, b in
            (SceneModel.allCases.firstIndex(of: a.model) ?? 0) < (SceneModel.allCases.firstIndex(of: b.model) ?? 0)
        }
        for r in rows {
            let what = r.error ?? "\"\(r.caption ?? "no caption")\" · " + r.ideaNames.joined(separator: ", ")
            log("compare \(r.model.rawValue) \(r.ms) ms: \(what)")
        }
        return rows
    }

    // MARK: - Private

    private enum GeminiPlan { case go(String), skip(GeminiClient.Failure?) }

    /// Whether to ask Gemini now. No consent: skip quietly (the UI asks). Offline: skip at once.
    private func geminiPlan(consentGiven: Bool, key: String?) -> GeminiPlan {
        guard consentGiven else { return .skip(nil) }
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return .skip(.noKey) }
        if badKeyHash == key.hashValue { return .skip(.badKey) }
        if unavailableHere { return .skip(.unavailableHere) }
        if let until = quotaUntil, until > Date() { return .skip(.quota) }
        guard isOnline() else { return .skip(.offline) }
        return .go(key)
    }

    private func note(_ f: GeminiClient.Failure, key: String) {
        switch f {
        case .badKey, .keyBlocked: badKeyHash = key.hashValue
        case .unavailableHere: unavailableHere = true
        case .quota: quotaUntil = Date().addingTimeInterval(60)
        default: break
        }
    }

    private func log(_ s: String) { Log.info("[UNDERSTAND] " + s) }
}

/// Whether there's any network path at all (so Gemini is skipped at once when offline).
final class NetworkWatch: @unchecked Sendable {
    static let shared = NetworkWatch()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var online = true
    private var started = false

    var isOnline: Bool { lock.lock(); defer { lock.unlock() }; return online }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self.online = path.status == .satisfied
            self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "coachcam.network"))
    }
}

/// Saved choices for UNDERSTAND (Settings and Options read and write these).
enum UnderstandSettings {
    private static let modelKey = "understand.model"
    private static let consentKey = "understand.geminiConsent"

    /// The chosen model ("Shot ideas"); default Gemini 3.5 Flash-Lite.
    static var model: SceneModel {
        get { UserDefaults.standard.string(forKey: modelKey).flatMap(SceneModel.init(rawValue:)) ?? .default }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: modelKey) }
    }

    /// nil = not asked yet (show the one-time notice before the first online scan);
    /// true = Allow; false = Keep on this phone. The Settings switch writes true/false.
    static var consent: Bool? {
        get { UserDefaults.standard.object(forKey: consentKey) as? Bool }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: consentKey) }
            else { UserDefaults.standard.removeObject(forKey: consentKey) }
        }
    }
}
