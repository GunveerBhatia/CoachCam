import CoreGraphics

/// One shot the camera offers: what it's about and the photo you'd get.
struct Shot: Equatable, Identifiable {
    /// Stable identity from the subjects' track ids, e.g. "3+7", "3", "scene".
    let id: String
    let subjects: [StableSubject]
    /// The subject that matters most (a person if there is one): eyes, sharpness, stillness.
    let main: StableSubject
    /// Union of the subjects' boxes.
    let focus: CGRect
    /// The photo you get (upright 0–1). nil = the full photo.
    let frame: CGRect?
    /// Too small to frame well: "Move closer".
    let tooSmall: Bool

    var isScene: Bool { main.isScene }
    /// The visible frame on screen (the full photo when there's no crop).
    var shownFrame: CGRect { frame ?? CGRect(x: 0, y: 0, width: 1, height: 1) }
}

/// Decides which shots to offer: ONE best shot plus up to 2 alternatives.
///
/// - A person with something interesting nearby (a sign, an object): [both together, person
///   only, object only]. The first shot always includes the person.
/// - Two or more people of similar size: [all of them, the first, the second].
/// - One clear subject: that one shot. A landscape: the whole scene (full photo).
/// - Nothing clear: no shot (the shutter then saves the normal full photo).
/// - Shots whose frames are nearly identical are merged, so every option is a different photo.
///
/// Stability: the set of shots only changes after the new set has held for `switchDelay`
/// (no delay when nothing was shown). Your choice (swipe or dot) and a tapped subject stay
/// chosen as you move, until they've been gone for `lostAfter` seconds.
///
/// Pure logic, covered by unit tests.
struct ShotPlanner {
    struct Config {
        var minArea: [SubjectKind: CGFloat] = [.person: 0.006, .animal: 0.01, .object: 0.015]
        var minConfidence: [SubjectKind: Double] = [.person: 0.5, .animal: 0.5, .object: 0.6]
        /// "Something interesting" next to the main subject.
        var interestingArea: ClosedRange<CGFloat> = 0.01...0.40
        var interestingMaxInside: CGFloat = 0.3
        /// A lone object (no person, no animal) needs at least this much of the picture.
        var loneObjectMinArea: CGFloat = 0.03
        /// Another person counts as "similar" at this fraction of the top person's score.
        var similarPeople = 0.6
        var switchDelay = 0.4
        var lostAfter = 1.0
        /// Two shots whose frames overlap this much are the same photo.
        var sameFrameIoU: CGFloat = 0.9
    }

    var config = Config()
    var composer = FrameComposer.Config()
    private(set) var shots: [Shot] = []
    private(set) var chosenID: String?
    private(set) var pinnedSubjectID: Int?
    private var chosenMissingSince: Double?
    private var pinnedMissingSince: Double?
    private var pending: (key: String, since: Double)?

    init(config: Config = Config()) {
        self.config = config
    }

    var current: Shot? { shots.first { $0.id == chosenID } ?? shots.first }
    var currentIndex: Int { shots.firstIndex { $0.id == current?.id } ?? 0 }
    var isPinned: Bool { pinnedSubjectID != nil }

    mutating func reset() {
        shots = []
        chosenID = nil
        pinnedSubjectID = nil
        chosenMissingSince = nil
        pinnedMissingSince = nil
        pending = nil
    }

    /// Swipe or dot: show shot `index`.
    mutating func choose(index: Int) {
        guard shots.indices.contains(index) else { return }
        chosenID = shots[index].id
        chosenMissingSince = nil
    }

    /// You tapped a subject: it becomes THE shot and stays selected as you move.
    /// Returns false if the point hits no subject.
    mutating func pin(at point: CGPoint, among subjects: [StableSubject], time: Double) -> Bool {
        let hits = subjects.filter { !$0.isScene && $0.box.contains(point) }
        guard let hit = hits.min(by: { $0.box.area < $1.box.area }) else { return false }
        pinnedSubjectID = hit.id
        pinnedMissingSince = nil
        chosenID = nil
        shots = [single(hit)]
        pending = nil
        return true
    }

    /// Tap on empty space: back to automatic.
    mutating func release() {
        pinnedSubjectID = nil
        pinnedMissingSince = nil
        chosenID = nil
    }

    @discardableResult
    mutating func update(_ subjects: [StableSubject], time: Double) -> [Shot] {
        // A pinned subject wins while it exists.
        if let pinned = pinnedSubjectID {
            if let s = subjects.first(where: { $0.id == pinned }) {
                pinnedMissingSince = nil
                shots = [single(s)]
                return shots
            }
            let since = pinnedMissingSince ?? time
            pinnedMissingSince = since
            if time - since < config.lostAfter { return shots }
            release()
        }

        let raw = rawShots(subjects)
        let rawKey = raw.map(\.id).joined(separator: "|")
        let key = shots.map(\.id).joined(separator: "|")
        if rawKey == key || shots.isEmpty {
            shots = raw
            pending = nil
        } else if let p = pending, p.key == rawKey {
            if time - p.since >= config.switchDelay {
                shots = raw
                pending = nil
            }
        } else {
            pending = (rawKey, time)
        }

        // Your choice stays while it exists; it's dropped after being gone for a while.
        if let chosen = chosenID {
            if shots.contains(where: { $0.id == chosen }) {
                chosenMissingSince = nil
            } else {
                let since = chosenMissingSince ?? time
                chosenMissingSince = since
                if time - since >= config.lostAfter { chosenID = nil; chosenMissingSince = nil }
            }
        }
        return shots
    }

    /// The shots for this moment, before stability rules.
    func rawShots(_ subjects: [StableSubject]) -> [Shot] {
        let scene = subjects.first(where: \.isScene)
        let others = removeDuplicates(subjects.filter { !$0.isScene && passes($0) })
        let people = others.filter { $0.kind == .person }.sorted { score($0) > score($1) }
        let animals = others.filter { $0.kind == .animal }.sorted { score($0) > score($1) }
        let objects = others.filter { $0.kind == .object }.sorted { score($0) > score($1) }

        var result: [Shot] = []
        if let top = people.first {
            let peers = people.filter { score($0) >= score(top) * config.similarPeople }
            if peers.count >= 2 {
                result = [together(Array(peers.prefix(3))), single(peers[0]), single(peers[1])]
            } else if let thing = interesting(next: top, among: others) {
                result = [together([top, thing]), single(top), single(thing)]
            } else {
                result = [single(top)]
            }
        } else if let top = animals.first {
            if let thing = interesting(next: top, among: others) {
                result = [together([top, thing]), single(top), single(thing)]
            } else {
                result = [single(top)]
            }
        } else if let scene {
            result = [single(scene)]
        } else if let top = objects.first, top.box.area >= config.loneObjectMinArea {
            result = [single(top)]
        }
        return removeSameFrames(result)
    }

    /// Bigger, more confident, more central subjects score higher; people highest.
    func score(_ s: StableSubject) -> Double {
        let area = Double(s.box.area)
        let centerDistance = Double(s.box.center.distance(to: CGPoint(x: 0.5, y: 0.5)))
        let centerBonus = 1 - 0.5 * min(centerDistance / 0.7, 1)
        return s.kind.weight * area.squareRoot() * s.confidence * centerBonus
    }

    // MARK: Building shots

    private func single(_ s: StableSubject) -> Shot {
        if s.isScene {
            return Shot(id: "scene", subjects: [s], main: s, focus: s.box, frame: nil, tooSmall: false)
        }
        let composed = FrameComposer.compose(s.box, isPerson: s.kind == .person, config: composer)
        return Shot(id: "\(s.id)", subjects: [s], main: s, focus: s.box, frame: composed.rect, tooSmall: composed.tooSmall)
    }

    private func together(_ list: [StableSubject]) -> Shot {
        let focus = list.dropFirst().reduce(list[0].box) { $0.union($1.box) }
        let main = list[0]
        let composed = FrameComposer.compose(focus, isPerson: main.kind == .person, config: composer)
        return Shot(id: list.map { "\($0.id)" }.joined(separator: "+"), subjects: list, main: main,
                    focus: focus, frame: composed.rect, tooSmall: composed.tooSmall)
    }

    private func interesting(next main: StableSubject, among others: [StableSubject]) -> StableSubject? {
        others
            .filter { $0.id != main.id && $0.kind != .person }
            .filter { config.interestingArea.contains($0.box.area) }
            .filter { $0.box.fractionInside(main.box) < config.interestingMaxInside }
            .max { score($0) < score($1) }
    }

    private func removeSameFrames(_ list: [Shot]) -> [Shot] {
        var kept: [Shot] = []
        for shot in list where !kept.contains(where: { $0.shownFrame.iou(shot.shownFrame) > config.sameFrameIoU }) {
            kept.append(shot)
        }
        return kept
    }

    private func passes(_ s: StableSubject) -> Bool {
        s.box.area >= (config.minArea[s.kind] ?? 0.01) && s.confidence >= (config.minConfidence[s.kind] ?? 0.5)
    }

    /// Drops objects that are really part of a person (e.g. the saliency box around them)
    /// and same-kind boxes that overlap heavily.
    private func removeDuplicates(_ list: [StableSubject]) -> [StableSubject] {
        let people = list.filter { $0.kind == .person }
        var kept: [StableSubject] = []
        for s in list.sorted(by: { $0.confidence > $1.confidence }) {
            if s.kind != .person, people.contains(where: { $0.box.iou(s.box) > 0.5 || s.box.fractionInside($0.box) > 0.7 }) {
                continue
            }
            if kept.contains(where: { $0.kind == s.kind && $0.box.iou(s.box) > 0.5 }) { continue }
            kept.append(s)
        }
        return kept
    }
}
