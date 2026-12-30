import CoreGraphics
import Foundation

/// An idea from the scene reading, on a real frame ShotFinder measured.
struct PlacedIdea: Equatable {
    var idea: SceneReading.Idea
    var option: ShotOption
}

/// What the ideas add to ShotFinder's own picks. The first pick never changes; it only gains a
/// name and tip when an idea fits it.
struct IdeaPlan: Equatable {
    var first: ShotOption?
    /// The idea that fits the first pick, if one does.
    var firstIdea: SceneReading.Idea?
    /// Every placed idea, the first pick's (if any) first. Frames differ (IoU < 0.5).
    var placed: [PlacedIdea]
}

/// CHOOSE: each idea → a real lens-sized frame. Pure; tested.
/// - wide: the whole view or the widest lens frames;
/// - medium: a frame of the main subject with all of it in (a person waist-up counts);
/// - close: a ≥ 1.4× tighter frame (than the widest) holding the subject's middle in its
///   central half.
/// Never a frame noted "cuts …" or one that cuts a face; must-keep things that detection can
/// locate (faces, people, animals) stay wholly in. Camera height is advice, never a lens.
/// Ideas that can't be placed are dropped.
enum IdeaPlacer {
    static let distinctIoU: CGFloat = 0.5
    static let closeZoom: CGFloat = 1.4

    static func plan(_ reading: SceneReading, candidates: [ShotOption], input: ShotFinder.Input,
                     firstPick: ShotOption?) -> IdeaPlan {
        let pool = candidates.filter { $0.kind != .light }
        let main = mainSubject(input, firstPick: firstPick)
        let keep = Keep(reading.mustKeep, input: input, main: main)
        let widest = pool.map(\.rect.width).max() ?? 1

        func fits(_ idea: SceneReading.Idea, _ o: ShotOption) -> Bool {
            !o.notes.contains("cuts ") && !cutsFace(o.rect, input.faces)
                && keep.allows(o.rect, close: idea.distance == .close)
                && matches(idea.distance, o, main: main, input: input, widest: widest)
        }

        var used: [CGRect] = firstPick.map { [$0.rect] } ?? []
        var placed: [PlacedIdea] = []
        var rest = reading.ideas
        var firstIdea: SceneReading.Idea?
        if let first = firstPick, let i = rest.firstIndex(where: { fits($0, first) }) {
            firstIdea = rest.remove(at: i)
            placed.append(PlacedIdea(idea: firstIdea!, option: first))
        }
        for idea in rest {
            let best = pool
                .filter { o in fits(idea, o) && !used.contains { $0.iou(o.rect) >= distinctIoU } }
                .max { $0.score < $1.score }
            guard let o = best else { continue }
            used.append(o.rect)
            placed.append(PlacedIdea(idea: idea, option: o))
        }
        return IdeaPlan(first: firstPick, firstIdea: firstIdea, placed: placed)
    }

    /// The first pick's subject, else the most important thing in view.
    static func mainSubject(_ input: ShotFinder.Input, firstPick: ShotOption?) -> StableSubject? {
        let things = input.subjects.filter { !$0.isScene }
        if let id = firstPick?.subjectID, let s = things.first(where: { $0.id == id }) { return s }
        return things.max { ShotFinder.importance($0) < ShotFinder.importance($1) }
    }

    /// Each frame has one distance, so an idea never lands on a frame of another kind:
    /// wide = whole view / widest lens; medium = the main subject whole (a person waist-up
    /// counts); close = tighter than the widest by ≥ 1.4× with the subject's middle in its
    /// central half. Anything else (another subject's frame, a corner) has none.
    static func distance(of o: ShotOption, main: StableSubject?, input: ShotFinder.Input,
                         widest: CGFloat) -> SceneReading.Distance? {
        if ShotFinder.isWholeView(o) || o.rect.width >= widest - 0.001 { return .wide }
        guard let main, o.subjectID == main.id, o.kind == .subject || o.kind == .detail else { return nil }
        if o.kind == .subject, holdsWhole(main, o.rect, faces: input.faces) { return .medium }
        if o.rect.width <= widest / closeZoom + 0.001, !o.notes.contains("off its middle"),
           onMiddle(middle(of: main, faces: input.faces), o.rect) { return .close }
        return nil
    }

    static func matches(_ d: SceneReading.Distance, _ o: ShotOption, main: StableSubject?,
                        input: ShotFinder.Input, widest: CGFloat) -> Bool {
        distance(of: o, main: main, input: input, widest: widest) == d
    }

    /// The subject's whole shape is in; a person waist-up (face in, at least half the body) counts.
    static func holdsWhole(_ s: StableSubject, _ frame: CGRect, faces: [CGRect]) -> Bool {
        if ShotFinder.fit(s.box, in: frame) == .whole { return true }
        guard s.kind == .person,
              let face = faces.first(where: { s.box.insetBy(dx: -0.02, dy: -0.02).contains($0.center) }),
              ShotFinder.inside(face, frame) else { return false }
        let body = s.box.intersection(frame)
        return !body.isNull && body.height >= s.box.height * 0.5
    }

    /// Where a subject's heart is: a person's face, else the middle of its box.
    static func middle(of s: StableSubject, faces: [CGRect]) -> CGPoint {
        if s.kind == .person, let face = faces.filter({ s.box.insetBy(dx: -0.02, dy: -0.02).contains($0.center) })
            .max(by: { $0.area < $1.area }) {
            return face.center
        }
        return s.box.center
    }

    /// The point sits in the frame's central half.
    static func onMiddle(_ p: CGPoint, _ frame: CGRect) -> Bool {
        frame.insetBy(dx: frame.width / 4, dy: frame.height / 4).contains(p)
    }

    /// Vision's face box is tight (brows to chin): each side is padded by this much of the
    /// face's size before the cut check, so a frame edge at the hairline or chin counts as a cut.
    static let facePad: CGFloat = 0.15

    static func padded(_ face: CGRect) -> CGRect {
        face.insetBy(dx: -face.width * facePad, dy: -face.height * facePad)
    }

    /// Any face partly in the frame whose padded box runs past it (not only at the view's edge).
    static func cutsFace(_ frame: CGRect, _ faces: [CGRect]) -> Bool {
        faces.contains { f in
            let inter = f.intersection(frame)
            guard !inter.isNull, inter.area > 0 else { return false }
            return isCut(padded(f), by: frame)
        }
    }

    /// Some side of `box` runs past `frame` where the frame could have included it.
    static func isCut(_ box: CGRect, by frame: CGRect) -> Bool {
        let m: CGFloat = 0.004
        return (box.minX < frame.minX - m && frame.minX > 0.002)
            || (box.maxX > frame.maxX + m && frame.maxX < 0.998)
            || (box.minY < frame.minY - m && frame.minY > 0.002)
            || (box.maxY > frame.maxY + m && frame.maxY < 0.998)
    }

    /// Must-keep words detection can locate. Pronouns ("her face") say whose, not what.
    struct Keep {
        var faces: [CGRect] = []
        /// People who must be in at least waist-up (their hands, the person).
        var people: [StableSubject] = []
        /// Boxes that must be wholly in (the outfit, the feet, the dog).
        var whole: [CGRect] = []
        var allFaces: [CGRect] = []

        static let faceWords: Set<String> = ["face", "faces", "head", "eyes", "smile", "expression"]
        static let peopleWords: Set<String> = [
            "person", "people", "man", "woman", "men", "women", "girl", "boy", "child", "kid", "kids", "baby",
            "hands", "hand", "arms", "couple", "family", "friends",
        ]
        static let fullBodyWords: Set<String> = ["body", "outfit", "feet", "legs", "shoes", "dancer", "runner", "player"]
        static let animalWords: Set<String> = ["dog", "cat", "pet", "puppy", "kitten", "bird", "horse", "animal"]

        init(_ mustKeep: [String], input: ShotFinder.Input, main: StableSubject?) {
            let words = Set(mustKeep.flatMap { $0.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) })
            let wantsFull = !words.isDisjoint(with: Self.fullBodyWords)
            let wantsPeople = wantsFull || !words.isDisjoint(with: Self.peopleWords)
            let wantsFaces = wantsPeople || !words.isDisjoint(with: Self.faceWords)
            let wantsAnimals = !words.isDisjoint(with: Self.animalWords)
            allFaces = input.faces
            // Only the people the photo is about: the main subject and anyone close to the camera.
            let big = ShotFinder.bigFaces(input)
            let persons = input.subjects.filter { s in
                s.kind == .person && (s.id == main?.id || big.contains { s.box.insetBy(dx: -0.02, dy: -0.02).contains($0.center) })
            }
            if wantsPeople { people = persons }
            if wantsFull { whole += persons.map(\.box) }
            if wantsFaces {
                faces = input.faces.filter { f in
                    persons.contains { $0.box.insetBy(dx: -0.02, dy: -0.02).contains(f.center) } || big.contains(f)
                }
            }
            if wantsAnimals {
                whole += input.subjects.filter { $0.kind == .animal && ($0.id == main?.id || main?.kind != .animal) }.map(\.box)
            }
        }

        /// A close-up keeps the faces (a portrait); wider shots keep the people at least
        /// waist-up and whole bodies/animals wholly in.
        func allows(_ frame: CGRect, close: Bool) -> Bool {
            if faces.contains(where: { IdeaPlacer.isCut(IdeaPlacer.padded($0), by: frame) }) { return false }
            if close { return true }
            if people.contains(where: { !IdeaPlacer.holdsWhole($0, frame, faces: allFaces) }) { return false }
            return !whole.contains { IdeaPlacer.isCut($0, by: frame) }
        }
    }
}
