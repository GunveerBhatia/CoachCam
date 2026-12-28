import CoreGraphics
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
