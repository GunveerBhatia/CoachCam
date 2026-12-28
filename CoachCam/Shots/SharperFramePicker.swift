import Foundation

/// After a tap, looks back through the last second of frames for a clearly sharper moment
/// (e.g. you tapped as the subject moved or your hand shook).
/// Pure logic, covered by unit tests.
enum SharperFramePicker {
    struct Frame {
        var time: Double
        var sharpness: Double
    }

    /// Index of a frame worth offering, or nil.
    /// - The frame nearest the tap (within `matchTolerance`) stands in for the photo.
    /// - The offer must be at least `minGain` times sharper and taken before the tap.
    static func pick(_ frames: [Frame], tapTime: Double, window: Double = 1.0,
                     minGain: Double = 1.5, minSharpness: Double = 5, matchTolerance: Double = 0.15) -> Int? {
        guard let reference = frames.enumerated().min(by: { abs($0.element.time - tapTime) < abs($1.element.time - tapTime) }),
              abs(reference.element.time - tapTime) <= matchTolerance else { return nil }
        let earlier = frames.enumerated().filter {
            $0.element.time >= tapTime - window && $0.element.time <= tapTime - 0.08
        }
        guard let best = earlier.max(by: { $0.element.sharpness < $1.element.sharpness }) else { return nil }
        guard best.element.sharpness >= minSharpness,
              best.element.sharpness >= reference.element.sharpness * minGain else { return nil }
        return best.offset
    }
}
