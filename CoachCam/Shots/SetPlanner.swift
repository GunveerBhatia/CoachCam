import CoreGraphics
import Foundation

/// Auto's set: one press, 4 photos of the subject you chose (or the best one): the full scene,
/// the whole subject, a detail, and a new angle you make by moving ("Lower the phone",
/// "Step left"). Each next shot is chosen from what the camera sees now. A shot that can't be
/// lined up is swapped for an easier one, never dropped: the set always takes at least 3
/// photos, even of one object. Pure; tested.
enum SetPlanner {
    enum Step: String, CaseIterable {
        case scene, subject, detail, angle

        /// What the tip line says.
        var words: String {
            switch self {
            case .scene: return "The whole scene"
            case .subject: return "Now all of it"
            case .detail: return "Now a detail"
            case .angle: return "Now a new angle"
            }
        }
    }

    static let steps: [Step] = [.scene, .subject, .detail, .angle]

    /// The frame for a step, from what the camera sees now (`candidates` from ShotFinder).
    /// `easier` counts how many times this step couldn't be lined up: each time it asks for
    /// something easier. nil = take the whole view as it is (always possible).
    static func frame(for step: Step, subject: Int?, candidates: [ShotOption], easier: Int = 0) -> ShotOption? {
        func best(_ f: (ShotOption) -> Bool) -> ShotOption? { candidates.filter(f).max { $0.score < $1.score } }
        func mine(_ o: ShotOption) -> Bool { subject == nil || o.subjectID == subject }
        let widest = candidates.map(\.rect.width).max() ?? 1
        switch step {
        case .scene:
            guard easier == 0 else { return nil }
            return best { $0.rect.width >= widest - 0.001 && ($0.kind == .wide || $0.kind == .subject) && mine($0) }
                ?? best { $0.kind == .wide }
        case .subject:
            switch easier {
            case 0: return best { $0.kind == .subject && mine($0) && $0.rect.width < widest - 0.001 } ?? best { $0.kind == .subject && mine($0) }
            case 1: return best { ($0.kind == .subject || $0.kind == .wide) && mine($0) && $0.lens <= 1.01 }
            default: return nil
            }
        case .detail:
            switch easier {
            case 0: return best { $0.kind == .detail && mine($0) } ?? best { $0.kind == .subject && mine($0) && $0.lens >= 2 }
            case 1: return best { $0.kind == .subject && mine($0) }
            default: return nil
            }
        case .angle:
            return nil   // You move; it shoots the whole view.
        }
    }

    /// The move for the new angle: lower the phone for something low in the view or on a
    /// table; otherwise step to the side with more room.
    static func angleCue(subjectBox: CGRect?) -> String {
        guard let b = subjectBox else { return "Lower the phone" }
        if b.midY > 0.55 || b.height < 0.35 { return "Lower the phone" }
        return b.midX > 0.5 ? "Step left" : "Step right"
    }

    /// The new angle is ready once you've clearly moved the phone and then held it.
    struct AngleTrigger {
        var moveTurn = 0.12
        var hold = 0.5
        /// Shoots once held after this long, and regardless after twice this (never hangs).
        var giveUp = 5.0
        private var start: (time: Double, x: Double, y: Double)?
        private var moved = false
        private var steadySince: Double?

        init() {}

        mutating func update(time: Double, turnX: Double, turnY: Double, rotationRate: Double) -> Bool {
            if start == nil { start = (time, turnX, turnY) }
            guard let s = start else { return false }
            if abs(turnX - s.x) + abs(turnY - s.y) > moveTurn { moved = true }
            if rotationRate < 0.15 { if steadySince == nil { steadySince = time } } else { steadySince = nil }
            let held = steadySince.map { time - $0 >= hold } ?? false
            // After giveUp, a moment of stillness is enough; after twice that, it shoots anyway
            // (a phone that never stops moving still ends the set).
            return held && (moved || time - s.time >= giveUp) || time - s.time >= giveUp * 2
        }

        mutating func reset() { start = nil; moved = false; steadySince = nil }
    }
}
