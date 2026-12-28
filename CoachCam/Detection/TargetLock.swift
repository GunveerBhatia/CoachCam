import CoreGraphics

/// Keeps hold of the ONE thing you picked while you move the phone and the camera zooms.
///
/// Inputs, all in the current camera view (0–1, top-left origin):
/// - the frame-by-frame tracker's box (fast, every camera frame it can manage),
/// - the detector's boxes (slower, a few times a second), each with what it looks like,
/// - zoom changes (the picture grows about its centre) and phone turns (from the gyro).
///
/// Rules:
/// - **Never jump to a different subject.** A tracker box that leaps further than the phone
///   moved, changes size suddenly, or stops looking like the subject (someone walked in front)
///   is refused, and the lock becomes *unsure*.
/// - Unsure: the target stays where the phone's motion says it should be, and the camera
///   zooms out a little (the guide's job). After `lostAfter` it's *lost*.
/// - It's found again only by something of the same kind, about the same size, that looks
///   like it and is near where it should be. If two things match about equally (two similar
///   signs), it refuses both and keeps looking, rather than guess.
/// - Look-alikes: while tracking, it remembers seeing something of the same kind that looks
///   alike nearby (two people in similar tops). For a while after that, it's only found again
///   right where it should be (within `closeFind` of its narrow side), so the look-alike next
///   to it can never take over while yours is hidden.
/// - What it looks like adapts slowly (per second, not per frame), and never away from how it
///   looked when you picked it, so something slowly covering it isn't learned.
/// - Every loss, refusal and recovery is reported in `events`, for the shot log.
///
/// Pure logic, covered by unit tests.
struct TargetLock {
    enum Status: String { case tracking, unsure, lost }

    enum Event: Equatable {
        case unsure(String)
        case lost
        case found(after: Double, how: String)
        case refusedJump
        case refusedLookalikes(Int)
        case refusedDifferent
        /// Something that looks alike was seen next to it (re-finding gets stricter).
        case lookalikeNearby
    }

    struct Config {
        /// Tracker confidence below this = unsure.
        var minTrackerConfidence = 0.3
        /// A tracker step may move this far (in box sizes) beyond what the phone's motion explains…
        var maxJump: CGFloat = 0.6
        /// …and change size by at most this factor per step.
        var maxGrowth: CGFloat = 1.35
        /// Looks less like the subject than this = something is in front of it.
        var minSimilarity = 0.6
        /// To find it again it must look at least this much like the subject…
        var findSimilarity = 0.75
        /// …and beat the next best match by this much.
        var lookalikeMargin = 0.1
        /// Size (relative to where it should be) allowed when finding it again.
        var findSize: ClosedRange<CGFloat> = 0.6...1.7
        /// How far from where it should be it may be found: this (in box sizes) plus `searchGrowth` per second unsure.
        var searchRadius: CGFloat = 0.8
        var searchGrowth: CGFloat = 1.2
        /// …but never further than this (in box sizes), so a look-alike nearby can't take over
        /// while yours is hidden.
        var maxSearchRadius: CGFloat = 1.2
        var lostAfter = 1.0
        /// How fast what it looks like adapts while tracking well (lighting, pose), per second.
        var appearanceLearning: Float = 0.1
        /// Look-alikes within this many box sizes are remembered…
        var lookalikeArea: CGFloat = 3
        /// …for this long; meanwhile it's only found within `closeFind` × its narrow side.
        var lookalikeMemory = 10.0
        var closeFind: CGFloat = 0.3
    }

    var config = Config()
    let kind: SubjectKind
    /// Best estimate of where the subject is now.
    private(set) var rect: CGRect
    private(set) var status: Status = .tracking
    /// What it looks like (nil = unknown: no appearance checks).
    private(set) var appearance: [Float]?
    /// Set when the frame-by-frame tracker must restart from `rect` (after it was found again).
    private(set) var reseed: CGRect?
    private(set) var events: [Event] = []
    private var unsureSince: Double?
    /// What it looked like when you picked it: learning never drifts away from this.
    private(set) var anchor: [Float]?
    private var lastLearn: Double?
    private var lookalikeSeen: Double?

    init(kind: SubjectKind, rect: CGRect, appearance: [Float]?, config: Config = Config()) {
        self.kind = kind
        self.rect = rect
        self.appearance = appearance
        self.anchor = appearance
        self.config = config
    }

    /// Takes the events gathered since the last call.
    mutating func takeEvents() -> [Event] {
        defer { events = [] }
        return events
    }

    mutating func takeReseed() -> CGRect? {
        defer { reseed = nil }
        return reseed
    }

    mutating func setAppearance(_ a: [Float]?) {
        if appearance == nil { appearance = a; anchor = a }
    }

    /// The camera zoomed from `from` to `to` (display zoom): everything grows about the centre.
    mutating func zoomChanged(from: CGFloat, to: CGFloat) {
        guard from > 0, to > 0, abs(to / from - 1) > 1e-4 else { return }
        rect = Self.zoomed(rect, by: to / from)
    }

    /// The phone turned: the picture shifted by (dx, dy) view units.
    mutating func phoneMoved(dx: CGFloat, dy: CGFloat) {
        rect = rect.offsetBy(dx: dx, dy: dy)
    }

    /// One frame-by-frame tracker result. `similarity` = how much the box looks like the subject.
    /// `phoneShift`: how far the gyro says the picture moved since the last step (a box that
    /// followed the phone's turn isn't a jump).
    mutating func trackerStep(box: CGRect?, confidence: Double, similarity: Double?, time: Double,
                              phoneShift: CGVector = .zero) {
        switch status {
        case .tracking:
            guard let box, confidence >= config.minTrackerConfidence else {
                becomeUnsure("tracker lost confidence", time: time)
                return
            }
            if isJump(box, phoneShift: phoneShift) {
                events.append(.refusedJump)
                becomeUnsure("jumped further than the phone moved", time: time)
                return
            }
            if let similarity, similarity < config.minSimilarity {
                events.append(.refusedDifferent)
                becomeUnsure("stopped looking like it (something in front?)", time: time)
                return
            }
            rect = box
        case .unsure, .lost:
            // The tracker may recover by itself, but only with a box that clearly looks like it.
            // (A plain subject with no pattern to compare needs a very sure tracker instead.)
            if let box, near(box, time: time), sizeOK(box), closeEnough(box, time: time) {
                if let similarity, similarity >= config.findSimilarity, confidence >= config.minTrackerConfidence {
                    found(box, how: String(format: "tracker, looks %.0f%% alike", similarity * 100), time: time)
                } else if similarity == nil, appearanceUnknown, confidence >= 0.7 {
                    found(box, how: "tracker (plain subject, very sure)", time: time)
                }
            }
        }
        updateStatus(time: time)
    }

    /// The detector's results for one analysed frame: (box, kind, similarity to the subject).
    mutating func detections(_ list: [(box: CGRect, kind: SubjectKind, similarity: Double?)], time: Double) {
        guard status != .tracking else {
            // While tracking the detector is too slow to steer by; it only watches for look-alikes.
            let unit = max(size(rect), 0.02)
            let alike = list.contains { d in
                d.kind == kind && d.box.iou(rect) < 0.3
                    && d.box.center.distance(to: rect.center) >= 0.6 * narrow(rect)
                    && d.box.center.distance(to: rect.center) <= config.lookalikeArea * unit
                    && (d.similarity ?? (appearanceUnknown ? 1 : 0)) >= config.findSimilarity - config.lookalikeMargin
            }
            if alike {
                if !wary(time) { events.append(.lookalikeNearby) }
                lookalikeSeen = time
            }
            return
        }
        let nearby = list.filter { $0.kind == kind && sizeOK($0.box) && near($0.box, time: time) && closeEnough($0.box, time: time) }
        let matches = nearby
            .compactMap { d -> (box: CGRect, score: Double, similarity: Double)? in
                // A plain subject (no pattern to compare) is only found if it's the one thing there.
                let s = d.similarity ?? (appearanceUnknown && nearby.count == 1 ? config.findSimilarity : nil)
                guard let s, s >= config.findSimilarity else { return nil }
                // Closer to where it should be scores a little higher.
                let distance = Double(d.box.center.distance(to: rect.center) / max(size(rect), 0.02))
                return (d.box, s - 0.04 * distance, s)
            }
            .sorted { $0.score > $1.score }
        guard let best = matches.first else {
            updateStatus(time: time)
            return
        }
        if matches.count > 1, best.score - matches[1].score < config.lookalikeMargin {
            events.append(.refusedLookalikes(matches.count))
            updateStatus(time: time)
            return
        }
        found(best.box, how: String(format: "detector, looks %.0f%% alike", best.similarity * 100), time: time)
    }

    /// Learn what it looks like now (only while tracking well, slowly, and never away from
    /// how it looked when picked).
    mutating func learnAppearance(_ a: [Float], similarity: Double, time: Double) {
        defer { lastLearn = time }
        guard status == .tracking, similarity >= config.findSimilarity, let old = appearance, old.count == a.count else { return }
        if let anchor, let s = Appearance.similarity(anchor, a), s < config.findSimilarity { return }
        let dt = Float(min(0.5, max(0, time - (lastLearn ?? time))))
        let k = min(0.5, config.appearanceLearning * dt)
        guard k > 0 else { return }
        appearance = zip(old, a).map { $0 * (1 - k) + $1 * k }
    }

    // MARK: - Helpers

    private mutating func becomeUnsure(_ why: String, time: Double) {
        guard status == .tracking else { return }
        status = .unsure
        unsureSince = time
        events.append(.unsure(why))
    }

    private mutating func updateStatus(time: Double) {
        if status == .unsure, let since = unsureSince, time - since >= config.lostAfter {
            status = .lost
            events.append(.lost)
        }
    }

    private mutating func found(_ box: CGRect, how: String, time: Double) {
        let after = unsureSince.map { time - $0 } ?? 0
        rect = box
        status = .tracking
        unsureSince = nil
        reseed = box
        events.append(.found(after: after, how: how))
    }

    private func size(_ r: CGRect) -> CGFloat { max(r.width, r.height) }
    private func narrow(_ r: CGRect) -> CGFloat { max(min(r.width, r.height), 0.02) }

    /// A look-alike was seen nearby recently.
    private func wary(_ time: Double) -> Bool {
        lookalikeSeen.map { time - $0 <= config.lookalikeMemory } ?? false
    }

    /// With a look-alike around, only right where it should be.
    private func closeEnough(_ box: CGRect, time: Double) -> Bool {
        !wary(time) || box.center.distance(to: rect.center) <= config.closeFind * narrow(rect)
    }

    /// No usable pattern for this subject (plain, flat, or not measured).
    private var appearanceUnknown: Bool {
        guard let a = appearance else { return true }
        return a.allSatisfy { abs($0) < 1e-6 }
    }

    private func isJump(_ box: CGRect, phoneShift: CGVector) -> Bool {
        // Near where it was, or near where the phone's turn moved it: either is fine.
        let predicted = rect.offsetBy(dx: phoneShift.dx, dy: phoneShift.dy)
        // Sideways in widths, up and down in heights (a person's height mustn't excuse sliding
        // onto the person next to them).
        func steps(_ from: CGRect) -> CGFloat {
            max(abs(box.midX - from.midX) / max(from.width, 0.03), abs(box.midY - from.midY) / max(from.height, 0.03))
        }
        let move = min(steps(rect), steps(predicted))
        let growth = max(box.width / max(rect.width, 1e-4), rect.width / max(box.width, 1e-4),
                         box.height / max(rect.height, 1e-4), rect.height / max(box.height, 1e-4))
        return move > config.maxJump || growth > config.maxGrowth
    }

    private func near(_ box: CGRect, time: Double) -> Bool {
        let unsureFor = CGFloat(unsureSince.map { max(0, time - $0) } ?? 0)
        let radius = min(config.searchRadius + config.searchGrowth * unsureFor, config.maxSearchRadius) * max(size(rect), 0.05)
        return box.center.distance(to: rect.center) <= radius
    }

    private func sizeOK(_ box: CGRect) -> Bool {
        let ratio = size(box) / max(size(rect), 1e-4)
        return config.findSize.contains(ratio)
    }

    /// `r` after zooming by `factor` about the centre of the view.
    static func zoomed(_ r: CGRect, by factor: CGFloat) -> CGRect {
        CGRect(x: 0.5 + (r.minX - 0.5) * factor, y: 0.5 + (r.minY - 0.5) * factor,
               width: r.width * factor, height: r.height * factor)
    }
}

/// What something looks like: a tiny normalized brightness pattern (6 × 6 cells), so the
/// same thing still matches when the light changes a little. Pure; tested.
enum Appearance {
    static let side = 6

    /// From the cell averages (row-major, `side` × `side`, 0–255).
    static func signature(cells: [Double]) -> [Float]? {
        guard cells.count == side * side else { return nil }
        let mean = cells.reduce(0, +) / Double(cells.count)
        let variance = cells.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(cells.count)
        let sd = variance.squareRoot()
        // A flat patch has no pattern to compare: keep it, but every comparison says "can't tell".
        guard sd > 2 else { return [Float](repeating: 0, count: cells.count) }
        return cells.map { Float(($0 - mean) / sd) }
    }

    /// 0 (nothing alike) … 1 (same pattern). nil = can't tell (a flat patch).
    static func similarity(_ a: [Float], _ b: [Float]) -> Double? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        let energyA = a.reduce(0) { $0 + $1 * $1 }, energyB = b.reduce(0) { $0 + $1 * $1 }
        guard energyA > 1e-3, energyB > 1e-3 else { return nil }
        let dot = zip(a, b).reduce(Float(0)) { $0 + $1.0 * $1.1 }
        let correlation = Double(dot / (energyA.squareRoot() * energyB.squareRoot()))
        return max(0, min(1, (correlation + 1) / 2))
    }
}
