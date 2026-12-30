import CoreGraphics

/// What a detected thing is. Auto never shows these names; they only set priority
/// (people above animals above other objects).
enum SubjectKind: Int, Comparable, CaseIterable {
    case person = 0, animal, object, scene

    static func < (a: SubjectKind, b: SubjectKind) -> Bool { a.rawValue < b.rawValue }

    /// How strongly this kind tends to be "the subject".
    var weight: Double {
        switch self {
        case .person: return 1.0
        case .animal: return 0.9
        case .object: return 0.6
        case .scene: return 0.5
        }
    }
}

/// One raw detection from one analysed frame.
/// `box` is in upright photo coordinates: 0–1, top-left origin.
struct Candidate: Equatable {
    var kind: SubjectKind
    var box: CGRect
    var confidence: Double
    /// For people with a visible face: are the eyes open? nil = unknown.
    var eyesOpen: Bool?
    /// How much it stands out from what's right around it (brightness difference, 0–1). nil = not measured.
    var contrast: Double?
    /// Its average brightness (0–1). nil = not measured.
    var luma: Double?

    init(kind: SubjectKind, box: CGRect, confidence: Double, eyesOpen: Bool? = nil,
         contrast: Double? = nil, luma: Double? = nil) {
        self.kind = kind
        self.box = box
        self.confidence = confidence
        self.eyesOpen = eyesOpen
        self.contrast = contrast
        self.luma = luma
    }
}

/// Everything Auto needs from one analysed frame. Pure data, so the logic can be tested.
struct FrameObservation {
    var time: Double
    var candidates: [Candidate]
    /// 0–1: how much the frame looks like a landscape (mountain, sea, sky…), from Apple's scene classifier.
    var landscapeScore: Double
    /// 64-bit picture fingerprint for spotting near-duplicates.
    var fingerprint: UInt64 = 0
    /// Average brightness 0–1.
    var brightness: Double = 0.5
    /// How much the picture changed since the previous analysed frame, per second (0 = still).
    var frameChange: Double = 0
    /// Sharpness of the current subject (or the middle of the frame); compare over time only.
    var subjectSharpness: Double = 0
    /// Faces found this frame, with how bright each one is (for face exposure).
    var faces: [FaceSample] = []
    /// What Apple's scene classifier thinks the place is (a few words, most likely first).
    var sceneLabels: [String] = []
    /// The frame's own display zoom (FrameInfo.zoom); nil = not from the camera (stills, tests).
    var zoom: CGFloat?
}

/// One face: where it is (upright 0–1) and its brightness (preview luma 0–1, inner part of
/// the face so hair and background don't count).
struct FaceSample: Equatable {
    var box: CGRect
    var luma: Double
}

/// A subject that has been seen consistently over several frames.
struct StableSubject: Equatable, Identifiable {
    let id: Int
    var kind: SubjectKind
    var box: CGRect           // Smoothed.
    var confidence: Double    // Smoothed.
    var eyesOpen: Bool?
    /// How fast the smoothed box moves, in subject heights per second (0 = still).
    var speed: Double
    /// How much it stands out from its surroundings (0–1, smoothed). nil = not measured.
    var contrast: Double? = nil
    /// Average brightness (0–1, smoothed). nil = not measured.
    var luma: Double? = nil

    /// The whole frame as a subject (landscapes).
    static let sceneID = -1
    static func scene(confidence: Double) -> StableSubject {
        StableSubject(id: sceneID, kind: .scene, box: CGRect(x: 0, y: 0, width: 1, height: 1),
                      confidence: confidence, eyesOpen: nil, speed: 0)
    }
    var isScene: Bool { id == Self.sceneID }
}
