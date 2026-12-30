import CoreGraphics
import Foundation

/// Auto's set: one press, 4 photos of the subject you chose (or the best one): the full scene,
/// the whole subject, a detail, and a new angle you make by moving ("Lower the phone",
/// "Step left"). Each next shot is chosen from what the camera sees now. A shot that can't be
/// lined up is swapped for an easier one; a step that would repeat a photo already taken (or a
/// new angle you never move for) is skipped, so a set has 1 to 4 photos (1 = a blank wall and
/// no move: only the scene is new). Pure; tested.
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

    /// Where a set is: which step, how many photos taken and skipped, and how many it will
    /// have (`count`: the slots and the shutter's arcs, always the same number).
    struct Progress: Equatable {
        private(set) var index = 0
        private(set) var taken = 0
        private(set) var skipped = 0

        init() {}

        /// The current step (the last one once the set is done).
        var step: Step { SetPlanner.steps[min(index, SetPlanner.steps.count - 1)] }
        var done: Bool { index >= SetPlanner.steps.count }
        /// Photos this set will have: every step not skipped (never fewer than already taken).
        var count: Int { max(taken, SetPlanner.steps.count - skipped) }

        /// The current step's photo was taken; on to the next step.
        mutating func took() { guard !done else { return }; taken += 1; index += 1 }
        /// The current step was skipped (it would repeat a photo, or no move came).
        mutating func skip() { guard !done else { return }; skipped += 1; index += 1 }
    }

    /// The frame for a step, from what the camera sees now (`candidates` from ShotFinder).
    /// `easier` counts how many times this step couldn't be lined up: each time it asks for
    /// something easier. nil = take the whole view as it is (always possible).
    /// `avoid`: the frames already taken in this set (same view coordinates; the whole view is
    /// the full rect). A frame too like one of them is never offered again.
    static func frame(for step: Step, subject: Int?, candidates all: [ShotOption], easier: Int = 0,
                      avoid: [CGRect] = []) -> ShotOption? {
        let candidates = all.filter { c in avoid.allSatisfy { clearlyDifferent(c.rect, $0) } }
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
            // A detail of the subject's middle, never a corner of it.
            case 0: return best { $0.kind == .detail && mine($0) && !ShotFinder.isOffMiddle($0) }
                ?? best { $0.kind == .subject && mine($0) && $0.lens >= 2 }
            case 1: return best { $0.kind == .subject && mine($0) }
            default: return nil
            }
        case .angle:
            return nil   // You move; it shoots the whole view.
        }
    }

    /// Two frames make different photos: they overlap less than half (IoU < 0.5), or one is
    /// at least 1.4× wider than the other (a real change of lens).
    static func clearlyDifferent(_ a: CGRect, _ b: CGRect) -> Bool {
        let small = min(a.width, b.width), big = max(a.width, b.width)
        return a.iou(b) < 0.5 || big >= small * 1.4
    }

    /// The whole view as it is (the full rect) would repeat a frame already taken.
    static func wholeViewTaken(_ taken: [CGRect]) -> Bool {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        return taken.contains { !clearlyDifferent(whole, $0) }
    }

    /// A frame taken at `zoom` (rect in that view) as seen from the wide view at `wideZoom`.
    static func inWideView(_ r: CGRect, zoom: CGFloat, wideZoom: CGFloat) -> CGRect {
        let k = wideZoom / max(zoom, 0.01)
        return CGRect(x: 0.5 + (r.minX - 0.5) * k, y: 0.5 + (r.minY - 0.5) * k, width: r.width * k, height: r.height * k)
    }

    /// The move for the new angle: lower the phone for something low in the view or on a
    /// table; otherwise step to the side with more room.
    static func angleCue(subjectBox: CGRect?) -> String {
        guard let b = subjectBox else { return "Lower the phone" }
        if b.midY > 0.55 || b.height < 0.35 { return "Lower the phone" }
        return b.midX > 0.5 ? "Step left" : "Step right"
    }

    /// The new angle is ready once you've clearly moved the phone and then held it. A move is a
    /// turn of the phone (gyro) or a clear change of the picture since the set began ("Step
    /// left", "Lower the phone" without tilting). Without a real move it never shoots (that
    /// would repeat the first photo): after `giveUp` the step is skipped instead.
    struct AngleTrigger {
        var moveTurn = 0.12
        /// Picture change that counts as a move: fingerprint bits differing (of 64). Hand shake
        /// stays well under it ("the same picture" is ≤ 10 elsewhere); a new scene is > 20.
        var moveImage = 16
        var hold = 0.5
        /// No real move and hold within this long: skip the step (never hangs).
        var giveUp = 6.0
        private var start: (time: Double, x: Double, y: Double)?
        private(set) var moved = false
        private var steadySince: Double?

        init() {}

        /// `imageChange`: fingerprint distance between the view now and the view when the set
        /// began (0 = unknown or the same).
        mutating func update(time: Double, turnX: Double, turnY: Double, rotationRate: Double, imageChange: Int = 0) -> Bool {
            if start == nil { start = (time, turnX, turnY) }
            guard let s = start else { return false }
            if abs(turnX - s.x) + abs(turnY - s.y) > moveTurn || imageChange >= moveImage { moved = true }
            if rotationRate < 0.15 { if steadySince == nil { steadySince = time } } else { steadySince = nil }
            let held = steadySince.map { time - $0 >= hold } ?? false
            return held && moved
        }

        /// Waited `giveUp` without a real move and hold: skip the angle.
        func expired(time: Double) -> Bool {
            guard let s = start else { return false }
            return time - s.time >= giveUp
        }

        mutating func reset() { start = nil; moved = false; steadySince = nil }
    }
}
