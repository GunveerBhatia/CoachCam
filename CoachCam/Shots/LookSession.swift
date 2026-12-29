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
        guard case .finding(let current, let deadline) = phase, current == t else { return .none }
        // A hard deadline: an answer after it doesn't change the result (the rules' is shown).
        if let time, time > deadline + 0.05 {
            phase = .shown
            awaySince = nil
            return .show(token: t)
        }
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
