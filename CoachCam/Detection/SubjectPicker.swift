import CoreGraphics

/// What Auto thinks the subject is.
enum AutoSubjectState: Equatable {
    /// Nothing worth shooting yet.
    case none
    /// One subject clearly dominates (may be the whole scene, e.g. a mountain).
    case clear(StableSubject)
    /// Several could be the subject: show up to 3 choices, don't auto-capture.
    case unclear([StableSubject])

    /// Identity of the decision, ignoring box movement.
    var key: String {
        switch self {
        case .none: return "none"
        case .clear(let s): return "clear:\(s.id)"
        case .unclear(let list): return "unclear:" + list.map(\.id).sorted().map(String.init).joined(separator: ",")
        }
    }

    var clearSubject: StableSubject? {
        if case .clear(let s) = self { return s }
        return nil
    }
}

/// Decides whether one subject clearly dominates, with hysteresis so the answer doesn't
/// flip when you move a little. A new answer must hold for `switchDelay` seconds before
/// it replaces the current one. A subject you picked stays picked until it's gone for
/// `lockLostAfter` seconds.
///
/// Pure logic, covered by unit tests.
struct SubjectPicker {
    struct Config {
        var minArea: [SubjectKind: CGFloat] = [.person: 0.006, .animal: 0.01, .object: 0.015]
        var minConfidence: [SubjectKind: Double] = [.person: 0.5, .animal: 0.5, .object: 0.6]
        /// The top subject must score this many times the next one to be "clear".
        var clearRatio = 1.6
        /// With a landscape, subjects smaller than this don't count (a mountain with a tiny bird).
        var tinyNextToScene: CGFloat = 0.04
        /// A lone object this small next to a landscape is ambiguous (object or scene?).
        var smallObjectNextToScene: CGFloat = 0.15
        var switchDelay = 0.5
        var lockLostAfter = 1.5
        var maxChoices = 3
    }

    var config = Config()
    private(set) var state: AutoSubjectState = .none
    private(set) var lockedID: Int?
    private var pending: (key: String, since: Double)?
    private var lockMissingSince: Double?

    init(config: Config = Config()) {
        self.config = config
    }

    mutating func reset() {
        state = .none
        lockedID = nil
        pending = nil
        lockMissingSince = nil
    }

    /// You tapped one of the choices: it becomes the subject right away and stays locked.
    mutating func choose(_ subject: StableSubject) {
        lockedID = subject.id
        lockMissingSince = nil
        pending = nil
        state = .clear(subject)
    }

    mutating func unlock() {
        lockedID = nil
        lockMissingSince = nil
    }

    mutating func update(_ subjects: [StableSubject], time: Double) -> AutoSubjectState {
        // A locked subject wins while it exists.
        if let locked = lockedID {
            if let subject = subjects.first(where: { $0.id == locked }) {
                lockMissingSince = nil
                state = .clear(subject)
                return state
            }
            let since = lockMissingSince ?? time
            lockMissingSince = since
            if time - since < config.lockLostAfter { return state }   // Hold the last box briefly.
            unlock()
        }

        let raw = rawDecision(subjects)
        if raw.key == state.key {
            state = raw          // Same answer: take the fresh boxes.
            pending = nil
        } else if let p = pending, p.key == raw.key {
            if time - p.since >= config.switchDelay {
                state = raw
                pending = nil
            }
        } else {
            pending = (raw.key, time)
        }
        return state
    }

    /// The answer for this moment, before hysteresis.
    func rawDecision(_ subjects: [StableSubject]) -> AutoSubjectState {
        let scene = subjects.first(where: \.isScene)
        var others = subjects.filter { !$0.isScene && passes($0) }
        others = removeDuplicates(others)

        let ranked = others.sorted { score($0) > score($1) }
        if let scene {
            if ranked.isEmpty || ranked[0].box.area < config.tinyNextToScene { return .clear(scene) }
            if ranked.count == 1, ranked[0].kind == .object, ranked[0].box.area < config.smallObjectNextToScene {
                return .unclear([ranked[0], scene])
            }
        }
        guard let top = ranked.first else { return .none }
        guard ranked.count > 1 else { return .clear(top) }

        var second = score(ranked[1])
        // People rank above background objects.
        if top.kind == .person && ranked[1].kind != .person { second *= 0.6 }
        if score(top) >= second * config.clearRatio { return .clear(top) }

        var choices = Array(ranked.prefix(config.maxChoices))
        if let scene, choices.count < config.maxChoices { choices.append(scene) }
        return .unclear(choices)
    }

    /// Bigger, more confident, more central subjects score higher; people highest.
    func score(_ s: StableSubject) -> Double {
        let area = Double(s.box.area)
        let centerDistance = Double(s.box.center.distance(to: CGPoint(x: 0.5, y: 0.5)))
        let centerBonus = 1 - 0.5 * min(centerDistance / 0.7, 1)
        return s.kind.weight * area.squareRoot() * s.confidence * centerBonus
    }

    private func passes(_ s: StableSubject) -> Bool {
        s.box.area >= (config.minArea[s.kind] ?? 0.01) && s.confidence >= (config.minConfidence[s.kind] ?? 0.5)
    }

    /// Drops objects that are really part of a person (e.g. the saliency box around them)
    /// and same-kind boxes that overlap heavily.
    private func removeDuplicates(_ list: [StableSubject]) -> [StableSubject] {
        let people = list.filter { $0.kind == .person }
        var kept: [StableSubject] = []
        for s in list.sorted(by: { $0.confidence > $1.confidence }) {
            if s.kind != .person, people.contains(where: { $0.box.iou(s.box) > 0.5 || s.box.fractionInside($0.box) > 0.7 }) {
                continue
            }
            if kept.contains(where: { $0.kind == s.kind && $0.box.iou(s.box) > 0.5 }) { continue }
            kept.append(s)
        }
        return kept
    }
}
