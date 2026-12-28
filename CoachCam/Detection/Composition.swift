import CoreGraphics

/// Scores how well a subject is placed, 0 (bad) – 1 (good). Simple, explainable rules:
/// - not cut off by the frame edge (heads especially),
/// - not tiny and not overflowing the frame,
/// - centre near a rule-of-thirds point or the middle,
/// - for landscapes: the phone is level.
enum Composition {
    static let anchors: [CGPoint] = [
        CGPoint(x: 1.0 / 3, y: 1.0 / 3), CGPoint(x: 2.0 / 3, y: 1.0 / 3),
        CGPoint(x: 1.0 / 3, y: 2.0 / 3), CGPoint(x: 2.0 / 3, y: 2.0 / 3),
        CGPoint(x: 0.5, y: 0.5)
    ]

    static func score(_ subject: StableSubject, levelErrorDegrees: Double?) -> Double {
        if subject.isScene {
            guard let level = levelErrorDegrees else { return 1 }
            return clamp(1 - (level - 1.5) / 4.5)          // ≤1.5° → 1, ≥6° → 0
        }
        let box = subject.box
        let area = Double(box.area)
        let margin = min(box.minX, box.minY, 1 - box.maxX, 1 - box.maxY)

        var cutOff = 1.0
        if margin < 0.01 && area < 0.5 { cutOff = 0.3 }
        if subject.kind == .person && box.minY < 0.01 && area < 0.6 { cutOff = 0.2 }   // Head cut off.

        let size: Double
        if area < 0.02 { size = 0.4 } else if area > 0.8 { size = 0.6 } else { size = 1 }

        let distance = Double(anchors.map { box.center.distance(to: $0) }.min() ?? 0)
        let placement = clamp(1 - (distance - 0.1) / 0.2 * 0.7)   // ≤0.1 → 1, ≥0.3 → 0.3

        return min(cutOff, size, placement)
    }

    private static func clamp(_ v: Double) -> Double { max(0, min(1, v)) }
}
