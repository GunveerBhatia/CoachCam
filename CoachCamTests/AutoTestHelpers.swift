import CoreGraphics
import Foundation
@testable import CoachCam

func subject(_ id: Int, _ kind: SubjectKind, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
             confidence: Double = 0.9, eyesOpen: Bool? = nil, speed: Double = 0) -> StableSubject {
    StableSubject(id: id, kind: kind, box: CGRect(x: x, y: y, width: w, height: h),
                  confidence: confidence, eyesOpen: eyesOpen, speed: speed)
}

func candidate(_ kind: SubjectKind, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, confidence: Double = 0.9) -> Candidate {
    Candidate(kind: kind, box: CGRect(x: x, y: y, width: w, height: h), confidence: confidence)
}

func frame(_ time: Double, _ candidates: [Candidate], landscape: Double = 0) -> FrameObservation {
    FrameObservation(time: time, candidates: candidates, landscapeScore: landscape)
}

/// Repeatable random numbers for tests.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }

    /// Normal distribution, mean 0, standard deviation 1.
    mutating func gaussian() -> Double {
        let u1 = max(next(), 1e-12), u2 = next()
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
