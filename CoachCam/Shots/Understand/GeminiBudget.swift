import Foundation

/// How often Gemini may be asked (pure; tested in GeminiBudgetTests). SPEC v5 Part 2:
/// one call in flight, ≥ 6 s between calls, ≤ 10 a minute, ≤ 300 a day; the same scene within
/// 60 s reuses the last reading (no call). Anything refused here falls back to Apple's model.
struct GeminiBudget {
    enum Decision: Equatable {
        /// Ask Gemini now (call `started` right before sending).
        case call
        /// Same scene as the last reading, within `reuseFor`: use it, no call.
        case reuse(SceneReading)
        case busy, tooSoon, minuteCap, dayCap

        /// Words for the log.
        var why: String {
            switch self {
            case .call: return "call"
            case .reuse: return "same scene: last reading reused"
            case .busy: return "a call is already on its way"
            case .tooSoon: return "less than 6 s since the last call"
            case .minuteCap: return "10 calls this minute"
            case .dayCap: return "300 calls today"
            }
        }

        /// A hard cap (logged once, then quiet).
        var isCap: Bool { self == .minuteCap || self == .dayCap }
    }

    var minGap: Double = 6
    var perMinute = 10
    var perDay = 300
    var reuseFor: Double = 60
    /// Fingerprints this close (of 64 bits) are the same scene (a "move" in a set is ≥ 16).
    var sameSceneBits = 15

    /// Start times of calls in the last minute (seconds, any steady clock).
    private(set) var recent: [Double] = []
    private(set) var lastCall: Double?
    private(set) var inFlight = false
    /// The day ("yyyy-MM-dd", local) and how many calls were made on it.
    private(set) var day = ""
    private(set) var dayCount = 0
    private var last: (fingerprint: UInt64, time: Double, reading: SceneReading)?

    init(minGap: Double = 6, perMinute: Int = 10, perDay: Int = 300, reuseFor: Double = 60,
         day: String = "", dayCount: Int = 0) {
        self.minGap = minGap
        self.perMinute = perMinute
        self.perDay = perDay
        self.reuseFor = reuseFor
        self.day = day
        self.dayCount = dayCount
    }

    /// Whether to ask Gemini now. `fingerprint` nil = unknown scene (never reused).
    func decide(fingerprint: UInt64?, now: Double, today: String) -> Decision {
        if let fp = fingerprint, let l = last, now - l.time < reuseFor,
           ImageMetrics.distance(fp, l.fingerprint) <= sameSceneBits {
            return .reuse(l.reading)
        }
        if inFlight { return .busy }
        if (today == day ? dayCount : 0) >= perDay { return .dayCap }
        if recent.filter({ now - $0 < 60 }).count >= perMinute { return .minuteCap }
        if let t = lastCall, now - t < minGap { return .tooSoon }
        return .call
    }

    /// A request is being sent now.
    mutating func started(now: Double, today: String) {
        if today != day { day = today; dayCount = 0 }
        dayCount += 1
        recent = recent.filter { now - $0 < 60 } + [now]
        lastCall = now
        inFlight = true
    }

    /// The request ended (answer, error, timeout or cancelled). A reading is kept for reuse.
    mutating func finished(reading: SceneReading?, fingerprint: UInt64?, now: Double) {
        inFlight = false
        if let reading, let fingerprint { last = (fingerprint, now, reading) }
    }

    /// Calls in the last minute (log, debug).
    func callsLastMinute(now: Double) -> Int { recent.filter { now - $0 < 60 }.count }

    /// "2026-12-30" in the phone's time zone.
    static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
