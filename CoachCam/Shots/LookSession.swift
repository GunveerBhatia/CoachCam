import CoreGraphics
import Foundation

/// Find once, then hold the result (owner's test of build 53: the frames kept changing).
///
/// Hold still → "Finding your shot" → one result → frozen. While frozen nothing is re-scored:
/// no new frames, dots or labels; the frames only glide with the scene. It looks again only
/// when you ask (Look again), or when you clearly point somewhere else for over a second:
/// the phone turned well away from where it was, or the best frame left the screen.
/// Normal hand shake never does it. Pure; tested.
struct LookSession {
    enum Phase: Equatable {
        /// Not steady yet (or looking again).
        case waiting
        /// Steady: the rules' answer is in; the model may still improve it until `deadline`.
        case finding(token: Int, deadline: Double)
        /// The result is on screen and frozen.
        case shown
    }

    enum Action: Equatable {
        case none
        /// Score the view now (the rules' instant answer) and ask the model.
        case find(token: Int)
        /// Show the result now (the model answered, or ran out of time).
        case show(token: Int)
        /// Clear the result and look again.
        case lookAgain(String)
    }

    /// Steady for this long before it looks.
    var steadyFor = 0.35
    /// The model may improve the rules' answer for this long, before anything is shown.
    var modelWait = 1.0
    /// Pointing somewhere else: turned this far (radians) from where the result was shown…
    var awayTurn = 0.3
    /// …or the best frame off the screen, for this long.
    var awayFor = 1.0

    private(set) var phase: Phase = .waiting
    private var steadySince: Double?
    private var awaySince: Double?
    private var shakySince: Double?
    private var token = 0
    /// One shaky frame doesn't cancel finding; this long of movement does.
    var shakeFor = 0.3

    /// Call on every analysed frame.
    /// - steady: the phone is turning slowly (not the strict Auto trigger, just "held").
    /// - turnSinceShown: how far the phone has turned since the result was shown (radians).
    /// - bestOnScreen: whether the best frame's centre is still on the screen.
    mutating func update(time: Double, steady: Bool, turnSinceShown: Double = 0, bestOnScreen: Bool = true) -> Action {
        switch phase {
        case .waiting:
            // Held by hand: a shaky frame now and then is still "held"; 0.3 s of movement isn't.
            if !steady {
                if shakySince == nil { shakySince = time }
                if time - (shakySince ?? time) > shakeFor { steadySince = nil }
                return .none
            }
            shakySince = nil
            if steadySince == nil { steadySince = time }
            guard time - (steadySince ?? time) >= steadyFor else { return .none }
            token += 1
            phase = .finding(token: token, deadline: time + modelWait)
            shakySince = nil
            return .find(token: token)
        case .finding(let t, let deadline):
            if !steady {
                // Moved (for real, not one shaky frame) before anything was shown: start over.
                if shakySince == nil { shakySince = time }
                if time - (shakySince ?? time) > shakeFor {
                    phase = .waiting
                    steadySince = nil
                    shakySince = nil
                    return .none
                }
            } else {
                shakySince = nil
            }
            if time >= deadline {
                phase = .shown
                awaySince = nil
                return .show(token: t)
            }
            return .none
        case .shown:
            let away = turnSinceShown > awayTurn || !bestOnScreen
            guard away else { awaySince = nil; return .none }
            if awaySince == nil { awaySince = time }
            guard time - (awaySince ?? time) > awayFor else { return .none }
            let reason = bestOnScreen ? "you pointed somewhere else" : "the frame left the screen"
            reset()
            return .lookAgain(reason)
        }
    }

    /// The model answered (or there's no model): show now, if it's still the same look.
    mutating func ready(token t: Int, time: Double? = nil) -> Action {
        // (Whether the answer may change the result is `inTime`; either way it's shown now.)
        guard case .finding(let current, _) = phase, current == t else { return .none }
        phase = .shown
        awaySince = nil
        return .show(token: t)
    }

    /// Look again (you asked, or something was picked and finished).
    mutating func reset() {
        phase = .waiting
        steadySince = nil
        awaySince = nil
        shakySince = nil
    }

    /// Whether `time` is still within the model's window for this look.
    func inTime(token t: Int, time: Double) -> Bool {
        guard case .finding(let current, let deadline) = phase, current == t else { return false }
        return time <= deadline + 0.05
    }

    /// The token of the look being found, if any.
    var findingToken: Int? {
        if case .finding(let t, _) = phase { return t }
        return nil
    }

    var isShown: Bool { phase == .shown }
}

/// UNDERSTAND for one look, on screen (pure; tested in UnderstandWiringTests).
///
/// The rules' frames show at once; the scene reading comes later (Gemini → Apple → rules).
/// Only the FIRST answer for the current look may change anything, and only once; a later or
/// stale answer is only logged. "Finding your shot" shows only after half a second of waiting.
struct UnderstandLook: Equatable {
    /// Wait this long for a reading before the tip line says "Finding your shot…".
    static let findingAfter = 0.5

    /// The look being read (FindCamera's look token), nil = nothing asked.
    private(set) var token: Int?
    private(set) var askedAt = 0.0
    /// The first answer for `token` has arrived (or there won't be one).
    private(set) var answered = true

    /// A new look asks for a reading.
    mutating func begin(token t: Int, time: Double) {
        token = t
        askedAt = time
        answered = false
    }

    /// Look again / camera stopped: whatever is on its way is stale.
    mutating func cancel() {
        token = nil
        answered = true
    }

    /// Whether this answer may change the screen: the current look, its first answer, and not
    /// flagged late by SceneUnderstanding (`Outcome.fresh`).
    func accepts(token t: Int, fresh: Bool) -> Bool {
        fresh && !answered && token == t
    }

    mutating func markAnswered() { answered = true }

    /// Still waiting for the first reading, for at least `findingAfter`.
    func waiting(now: Double) -> Bool {
        token != nil && !answered && now - askedAt >= Self.findingAfter
    }
}

/// Words and choices for wiring UNDERSTAND into Find the shot. Pure; tested.
enum UnderstandWiring {
    static let findingText = "Finding your shot…"
    /// A message from the reader (bad key, quota…) stays in the tip line this long.
    static let noticeSeconds = 3.0
    /// After picking a shot that has an idea, its name and tip show this long before the
    /// guide's words (Manual, coaching on).
    static let aimIdeaSeconds = 1.5

    /// "Menu up close · Lower the phone to the table".
    static func ideaText(_ idea: SceneReading.Idea) -> String { "\(idea.name) · \(idea.tip)" }

    /// The tip line while shots are on offer. Auto always says to press (one press takes the
    /// set; nothing waits for a reading). Manual with coaching: the selected frame's idea, else
    /// "Finding your shot…" while a reading is overdue, else the picker's tip or the hint.
    static func offerTip(auto: Bool, coaching: Bool, selectedIdea: SceneReading.Idea?, waiting: Bool,
                         pickerTip: String?) -> String {
        let hint = FindCamera.optionsHint(auto: auto)
        guard !auto, coaching else { return hint }
        if let selectedIdea { return ideaText(selectedIdea) }
        if waiting { return findingText }
        return pickerTip ?? hint
    }

    /// The name pill above the frame. A reading wins: its own caption or nothing (never an
    /// invented or vague one). Without a reading, the on-device picker's label (build 63) —
    /// held back while a Gemini reading is still expected, so the pill doesn't change twice.
    static func pill(reading: SceneReading?, answered: Bool, holdPicker: Bool, pickerLabel: String?) -> String? {
        if let reading { return reading.caption.flatMap(SceneValidator.caption) }
        if holdPicker && !answered { return nil }
        return pickerLabel
    }

    /// The picker's tip, by the same rule as the pill (nil while a reading is in charge).
    static func pickerTip(reading: SceneReading?, answered: Bool, holdPicker: Bool, tip: String?) -> String? {
        if reading != nil { return nil }
        if holdPicker && !answered { return nil }
        return tip
    }

    /// The notice to show now, if it hasn't run out.
    static func notice(_ n: (text: String, until: Double)?, now: Double) -> String? {
        guard let n, now < n.until else { return nil }
        return n.text
    }

    /// What a plan does to the options on screen.
    struct Attached: Equatable {
        /// The options to show, first unchanged. Kept options keep their ids; new ones have id 0
        /// (the board gives them one).
        var options: [ShotOption]
        /// Ideas by index in `options`.
        var ideas: [Int: SceneReading.Idea]
        /// The non-first options were replaced (only when allowed).
        var replaced: Bool
        /// Ideas that ended up on no option (log).
        var dropped: [String]
    }

    /// Attaches the plan's ideas to the shown options. The first option never changes; it only
    /// gains its idea. A placed idea on a frame already shown (IoU ≥ 0.5) names that dot. If
    /// some placed ideas are on frames not shown and `mayReplace` (nothing touched yet), the
    /// dots become: the named shown dots, then the new idea frames, then unnamed old dots that
    /// don't overlap, up to `maxOthers`. Otherwise nothing moves; unmatched ideas are dropped.
    static func attach(_ plan: IdeaPlan, reading: SceneReading, to shown: [ShotOption], mayReplace: Bool,
                       maxOthers: Int = 3) -> Attached {
        guard let first = shown.first else {
            return Attached(options: shown, ideas: [:], replaced: false, dropped: reading.ideas.map(\.name))
        }
        let same: (CGRect, CGRect) -> Bool = { $0.iou($1) >= IdeaPlacer.distinctIoU }
        var ideas: [Int: SceneReading.Idea] = [:]
        // The plan's first entry is the first pick's own idea (IdeaPlacer); only trust it if the
        // pick is the one on screen.
        var others = plan.placed
        if let fi = plan.firstIdea, !others.isEmpty {
            others.removeFirst()
            if plan.first.map({ same($0.rect, first.rect) }) ?? false { ideas[0] = fi }
        }
        var unmatched: [PlacedIdea] = []
        for p in others {
            if let i = shown.indices.dropFirst().first(where: { ideas[$0] == nil && same(shown[$0].rect, p.option.rect) }) {
                ideas[i] = p.idea
            } else if !same(first.rect, p.option.rect) {
                unmatched.append(p)
            }
        }
        let attachedNames = Set(ideas.values.map(\.name))
        func droppedNames(_ kept: Set<String>) -> [String] {
            reading.ideas.map(\.name).filter { !kept.contains($0) }
        }
        guard mayReplace, !unmatched.isEmpty else {
            return Attached(options: shown, ideas: ideas, replaced: false, dropped: droppedNames(attachedNames))
        }
        var list = [first]
        var newIdeas: [Int: SceneReading.Idea] = [:]
        if let fi = ideas[0] { newIdeas[0] = fi }
        for i in shown.indices.dropFirst() where ideas[i] != nil && list.count <= maxOthers {
            newIdeas[list.count] = ideas[i]
            list.append(shown[i])
        }
        for p in unmatched where list.count <= maxOthers {
            guard !list.contains(where: { same($0.rect, p.option.rect) }) else { continue }
            newIdeas[list.count] = p.idea
            var o = p.option
            o.id = 0
            list.append(o)
        }
        for i in shown.indices.dropFirst() where ideas[i] == nil && list.count <= maxOthers {
            guard !list.contains(where: { same($0.rect, shown[i].rect) }) else { continue }
            list.append(shown[i])
        }
        let replaced = list.map(\.rect) != shown.map(\.rect)
        return Attached(options: list, ideas: newIdeas, replaced: replaced,
                        dropped: droppedNames(Set(newIdeas.values.map(\.name))))
    }
}
