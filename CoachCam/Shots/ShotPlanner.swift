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
    /// The photo you get, in the current view (0–1). nil = the whole view (a wide scene).
    let frame: CGRect?
    /// Too small to fill the frame even with the longest lens: "Step closer".
    let tooSmall: Bool
    /// How good a photo this is (higher is better). For ranking only.
    var quality: Double = 0
    /// The frame cuts nothing in half and lets in few distractions.
    var isClean = true

    var isScene: Bool { main.isScene }
    /// The visible frame on screen (the full view when there's no crop).
    var shownFrame: CGRect { frame ?? CGRect(x: 0, y: 0, width: 1, height: 1) }
    /// Track ids of the subjects, in order (rebuilds the shot as they move).
    var memberIDs: [Int] { subjects.map(\.id) }
}

/// Decides which shots to offer: up to 3 truly different photos, best first.
///
/// - A person with something interesting nearby (a sign, an object): [both, person only,
///   that thing only]. It never guesses who is posing: a stranger next to a sign gets the same
///   three. "Thing only" leaves the person out of the frame when it can.
/// - Two or more people of similar size: [all of them, the first, the second].
/// - No people: the best subjects by photo quality: how much they stand out from what's around
///   them, how clean the frame around them is, whether they're well lit, and whether the
///   lenses can reach them. A distant sign or pole can win.
/// - A wide scene is one option, but never hides a strong subject: it goes last then.
/// - Options whose frames overlap a lot are the same photo: only one is kept. Flat, boring
///   blobs are dropped. If a frame can't be clean (it would cut something in half), the next
///   best clean shot takes its place. If only one is good, there's one.
///
/// Stability: once options are shown they hold still while you decide. Their frames follow
/// their subjects, but the set and the order only change when one of them has been gone for
/// `goneAfter` seconds or you point the camera somewhere else. A new option can join at the end
/// (never reorders the others) after it has held for `joinAfter`.
///
/// Pure logic, covered by unit tests.
struct ShotPlanner {
    struct Config {
        var minArea: [SubjectKind: CGFloat] = [.person: 0.004, .animal: 0.004, .object: 0.0015]
        var minConfidence: [SubjectKind: Double] = [.person: 0.5, .animal: 0.5, .object: 0.5]
        /// "Something interesting" next to the main subject.
        var interestingArea: ClosedRange<CGFloat> = 0.0015...0.40
        var interestingMaxInside: CGFloat = 0.3
        /// Objects bigger than this are background (a wall, a table).
        var objectMaxArea: CGFloat = 0.40
        /// Objects that stand out less than this from their surroundings are boring…
        var boringContrast = 0.04
        /// …unless the detector is this sure about them.
        var boringUnlessConfidence = 0.8
        /// Another person counts as "similar" at this fraction of the top person's score.
        var similarPeople = 0.6
        var maxShots = 3
        /// Two options whose frames overlap more than this are the same photo.
        var sameFrameIoU: CGFloat = 0.5
        /// A subject this good is never hidden behind the wide scene.
        var strongQuality = 0.25
        /// How full the frame should be at lock (for "can the lenses reach it?").
        var lockFill: CGFloat = 0.92
        var goneAfter = 2.0
        var joinAfter = 1.5
        var lostAfter = 1.0
    }

    var config = Config()
    var composer = FrameComposer.Config()
    private(set) var shots: [Shot] = []
    private(set) var chosenID: String?
    private(set) var pinnedSubjectID: Int?
    private var pinnedMissingSince: Double?
    private var missingSince: [String: Double] = [:]
    private var joining: [String: Double] = [:]
    private var emptySince: Double?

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
        pinnedMissingSince = nil
        missingSince = [:]
        joining = [:]
        emptySince = nil
    }

    /// Show shot `index` (it becomes `current`).
    mutating func choose(index: Int) {
        guard shots.indices.contains(index) else { return }
        chosenID = shots[index].id
    }

    /// You tapped a subject: it becomes THE shot. Returns false if the point hits no subject.
    mutating func pin(at point: CGPoint, among subjects: [StableSubject], time: Double) -> Bool {
        let hits = subjects.filter { !$0.isScene && $0.box.insetBy(dx: -0.02, dy: -0.02).contains(point) }
        guard let hit = hits.min(by: { $0.box.area < $1.box.area }) else { return false }
        pinnedSubjectID = hit.id
        pinnedMissingSince = nil
        chosenID = nil
        shots = [single(hit, among: subjects, zoomRoom: 100)]
        return true
    }

    /// Back to automatic.
    mutating func release() {
        pinnedSubjectID = nil
        pinnedMissingSince = nil
        chosenID = nil
    }

    /// - Parameters:
    ///   - zoomRoom: how much further the lenses can zoom in from here (max zoom ÷ current zoom).
    ///   - pointedElsewhere: the picture changed completely (you turned the camera): new options.
    @discardableResult
    mutating func update(_ subjects: [StableSubject], time: Double, zoomRoom: CGFloat = 8,
                         pointedElsewhere: Bool = false) -> [Shot] {
        if let pinned = pinnedSubjectID {
            if let s = subjects.first(where: { $0.id == pinned }) {
                pinnedMissingSince = nil
                shots = [single(s, among: subjects, zoomRoom: zoomRoom)]
                return shots
            }
            let since = pinnedMissingSince ?? time
            pinnedMissingSince = since
            if time - since < config.lostAfter { return shots }
            release()
        }

        let raw = rawShots(subjects, zoomRoom: zoomRoom)
        if shots.isEmpty || pointedElsewhere {
            replace(with: raw)
            return shots
        }

        // Keep the options you're looking at; their frames follow their subjects.
        var refreshed: [Shot] = []
        var someoneGone = false
        for shot in shots {
            if let rebuilt = rebuild(shot, among: subjects, zoomRoom: zoomRoom) {
                missingSince[shot.id] = nil
                refreshed.append(rebuilt)
            } else {
                let since = missingSince[shot.id] ?? time
                missingSince[shot.id] = since
                if time - since >= config.goneAfter { someoneGone = true }
                refreshed.append(shot)
            }
        }
        shots = refreshed
        if someoneGone {
            replace(with: raw)
            return shots
        }

        // A new, different option may join at the end once it has held a while.
        let newOnes = raw.filter { candidate in
            !shots.contains { $0.id == candidate.id || samePhoto($0, candidate, among: subjects) }
        }
        joining = joining.filter { id, _ in newOnes.contains { $0.id == id } }
        for candidate in newOnes where shots.count < config.maxShots {
            let since = joining[candidate.id] ?? time
            joining[candidate.id] = since
            if time - since >= config.joinAfter {
                shots.append(candidate)
                joining[candidate.id] = nil
            }
        }
        return shots
    }

    private mutating func replace(with raw: [Shot]) {
        if raw.map(\.id) != shots.map(\.id) { chosenID = nil }
        shots = raw
        missingSince = [:]
        joining = [:]
    }

    /// The best options for this moment, before the stability rules.
    func rawShots(_ subjects: [StableSubject], zoomRoom: CGFloat = 8) -> [Shot] {
        let scene = subjects.first(where: \.isScene)
        let others = removeDuplicates(subjects.filter { !$0.isScene && passes($0) })
        let people = others.filter { $0.kind == .person }.sorted { score($0) > score($1) }
        let animals = others.filter { $0.kind == .animal }.sorted { score($0) > score($1) }

        var picked: [Shot] = []
        if let top = people.first ?? animals.first {
            let group = top.kind == .person ? people : animals
            let peers = group.filter { score($0) >= score(top) * config.similarPeople }
            if top.kind == .person, peers.count >= 2 {
                picked = [together(Array(peers.prefix(3)), among: subjects, zoomRoom: zoomRoom),
                          single(peers[0], among: subjects, zoomRoom: zoomRoom, leaveOut: [peers[1].id]),
                          single(peers[1], among: subjects, zoomRoom: zoomRoom, leaveOut: [peers[0].id])]
            } else if let thing = interesting(next: top, among: others) {
                // "Person only" leaves the thing out and "thing only" leaves the person out
                // (when it can), so the three are really three different photos.
                picked = [together([top, thing], among: subjects, zoomRoom: zoomRoom),
                          single(top, among: subjects, zoomRoom: zoomRoom, leaveOut: [thing.id]),
                          single(thing, among: subjects, zoomRoom: zoomRoom, leaveOut: [top.id])]
            } else {
                picked = [single(top, among: subjects, zoomRoom: zoomRoom)]
            }
            // The first option is always kept (it has the person in it); a "one of them only"
            // option that can't be clean makes way for the next best clean shot.
            picked = [picked[0]] + picked.dropFirst().filter(\.isClean)
        }

        // Everything else that could be a photo of its own, best first.
        let used = Set(picked.flatMap(\.memberIDs))
        var pool = others
            .filter { !used.contains($0.id) && $0.kind != .person }
            .map { single($0, among: subjects, zoomRoom: zoomRoom) }
            .filter { $0.isClean && $0.quality > 0 }
            .sorted { $0.quality > $1.quality }
        if picked.isEmpty, !pool.isEmpty {
            picked = [pool.removeFirst()]
        }
        for shot in pool where picked.count < config.maxShots {
            if !picked.contains(where: { samePhoto($0, shot, among: subjects) }) {
                picked.append(shot)
            }
        }

        // The wide scene: an option, but never in front of a strong subject.
        if let scene {
            let sceneShot = single(scene, among: subjects, zoomRoom: zoomRoom)
            let strongest = picked.map(\.quality).max() ?? 0
            if picked.isEmpty || strongest < config.strongQuality {
                picked.insert(sceneShot, at: 0)
            } else if picked.count < config.maxShots {
                picked.append(sceneShot)
            } else if picked[config.maxShots - 1].quality < config.strongQuality {
                // The scene only replaces a weak third option, never a strong subject.
                picked[config.maxShots - 1] = sceneShot
            }
        }
        return Array(removeSameFrames(picked, among: subjects).prefix(config.maxShots))
    }

    /// Bigger, more confident, more central subjects score higher; people highest.
    /// (Picks the main person; photo quality ranks the options.)
    func score(_ s: StableSubject) -> Double {
        let area = Double(s.box.area)
        let centerDistance = Double(s.box.center.distance(to: CGPoint(x: 0.5, y: 0.5)))
        let centerBonus = 1 - 0.5 * min(centerDistance / 0.7, 1)
        return s.kind.weight * area.squareRoot() * s.confidence * centerBonus
    }

    /// How good a photo of this subject would be, 0–1.
    /// Stands out from its surroundings × detector sure × clean frame × well lit × reachable.
    func quality(of subjects: [StableSubject], frame: FrameComposer.Result, zoomRoom: CGFloat) -> Double {
        guard let main = subjects.first else { return 0 }
        if main.isScene { return 0.2 * main.confidence }
        let kind = subjects.map(\.kind.weight).max() ?? 0.5
        let standsOut = subjects.compactMap(\.contrast).max().map { 0.5 + 0.5 * min($0 / 0.25, 1) } ?? 0.75
        let sure = subjects.map(\.confidence).max() ?? 0.5
        let clean = max(0, 1 - Double(frame.penalty) * 1.5)
        let light: Double = subjects.compactMap(\.luma).first.map { (0.12...0.9).contains($0) ? 1 : 0.6 } ?? 1
        // Needs more zoom than the lenses have: worse, then useless.
        let need = frame.rect.map { config.lockFill / max($0.width, $0.height) } ?? 1
        let reach: Double = need <= zoomRoom ? 1 : (need <= zoomRoom * 1.5 ? 0.5 : 0)
        // Cut by the edge of the view: you'd have to turn to get all of it.
        let atEdge = subjects.contains { s in
            s.box.minX < 0.005 || s.box.minY < 0.005 || s.box.maxX > 0.995 || s.box.maxY > 0.995
        }
        return kind * standsOut * sure * clean * light * reach * (atEdge ? 0.7 : 1)
    }

    // MARK: Building shots

    /// - leaveOut: subjects this frame should keep out if it can (they're another option's).
    func single(_ s: StableSubject, among all: [StableSubject], zoomRoom: CGFloat, leaveOut: Set<Int> = []) -> Shot {
        if s.isScene {
            return Shot(id: "scene", subjects: [s], main: s, focus: s.box, frame: nil, tooSmall: false,
                        quality: quality(of: [s], frame: FrameComposer.Result(rect: nil, tooSmall: false), zoomRoom: zoomRoom))
        }
        return build([s], among: all, zoomRoom: zoomRoom, leaveOut: leaveOut)
    }

    func together(_ list: [StableSubject], among all: [StableSubject], zoomRoom: CGFloat) -> Shot {
        build(list, among: all, zoomRoom: zoomRoom)
    }

    private func build(_ list: [StableSubject], among all: [StableSubject], zoomRoom: CGFloat,
                       leaveOut: Set<Int> = []) -> Shot {
        let focus = list.dropFirst().reduce(list[0].box) { $0.union($1.box) }
        let ids = Set(list.map(\.id))
        let obstacles = all
            .filter { !$0.isScene && !ids.contains($0.id) && passes($0) }
            .filter { $0.kind != .object || $0.box.area <= config.objectMaxArea }
            .map { FrameComposer.Obstacle(box: $0.box, weight: leaveOut.contains($0.id) ? 1.5
                                            : ($0.kind == .person ? 1 : ($0.kind == .animal ? 0.8 : 0.5))) }
        let composed = FrameComposer.compose(focus, isPerson: list[0].kind == .person, avoid: obstacles, config: composer)
        // Leaving a partner out only matters for being a different photo: it doesn't make the
        // frame "unclean" by itself (that's judged with normal weights).
        let cleanCheck = leaveOut.isEmpty ? composed : FrameComposer.Result(
            rect: composed.rect, tooSmall: composed.tooSmall,
            penalty: FrameComposer.penalty(of: composed.rect, focus: focus,
                                           avoid: obstacles.map { FrameComposer.Obstacle(box: $0.box, weight: min($0.weight, 1)) }))
        let need = composed.rect.map { config.lockFill / max($0.width, $0.height) } ?? 1
        return Shot(id: list.map { "\($0.id)" }.joined(separator: "+"), subjects: list, main: list[0], focus: focus,
                    frame: composed.rect, tooSmall: composed.tooSmall || need > zoomRoom,
                    quality: quality(of: list, frame: cleanCheck, zoomRoom: zoomRoom), isClean: cleanCheck.isClean)
    }

    /// The same option with its subjects where they are now. nil = one of them is missing.
    private func rebuild(_ shot: Shot, among subjects: [StableSubject], zoomRoom: CGFloat) -> Shot? {
        // A member whose track id changed (it moved fast, or was missed a moment) is carried
        // over to the same kind of subject in almost the same place, so the option keeps
        // following it instead of holding a stale copy.
        var members: [StableSubject] = []
        for old in shot.subjects {
            if let same = subjects.first(where: { $0.id == old.id }) {
                members.append(same)
                continue
            }
            let taken = Set(shot.memberIDs + members.map(\.id))
            // Nearest of its kind, within 1.5 of its size of where it was last seen (it may have
            // walked on while the tracker briefly missed it).
            let reach = 1.5 * max(old.box.width, old.box.height)
            guard let heir = subjects
                .filter({ $0.kind == old.kind && !$0.isScene && !taken.contains($0.id) })
                .min(by: { $0.box.center.distance(to: old.box.center) < $1.box.center.distance(to: old.box.center) }),
                  heir.box.center.distance(to: old.box.center) <= reach else { return nil }
            members.append(heir)
        }
        guard !members.isEmpty else { return nil }
        if members[0].isScene { return single(members[0], among: subjects, zoomRoom: zoomRoom) }
        return members.count == 1 ? single(members[0], among: subjects, zoomRoom: zoomRoom)
            : together(members, among: subjects, zoomRoom: zoomRoom)
    }

    private func interesting(next main: StableSubject, among others: [StableSubject]) -> StableSubject? {
        others
            .filter { $0.id != main.id && $0.kind != .person }
            .filter { config.interestingArea.contains($0.box.area) }
            .filter { $0.box.fractionInside(main.box) < config.interestingMaxInside }
            .max { score($0) < score($1) }
    }

    private func removeSameFrames(_ list: [Shot], among subjects: [StableSubject]) -> [Shot] {
        var kept: [Shot] = []
        for shot in list where !kept.contains(where: { samePhoto($0, shot, among: subjects) }) {
            kept.append(shot)
        }
        return kept
    }

    /// Two options are the same photo if their frames nearly coincide, or overlap a lot and
    /// show the same things.
    func samePhoto(_ a: Shot, _ b: Shot, among subjects: [StableSubject]) -> Bool {
        let iou = a.shownFrame.iou(b.shownFrame)
        if iou > 0.8 { return true }
        guard iou > config.sameFrameIoU else { return false }
        func contents(_ f: CGRect) -> Set<Int> {
            Set(subjects.filter { !$0.isScene && $0.box.fractionInside(f) > 0.9 }.map(\.id))
        }
        return contents(a.shownFrame) == contents(b.shownFrame)
    }

    func passes(_ s: StableSubject) -> Bool {
        guard s.box.area >= (config.minArea[s.kind] ?? 0.01), s.confidence >= (config.minConfidence[s.kind] ?? 0.5) else {
            return false
        }
        if s.kind == .object {
            if s.box.area > config.objectMaxArea { return false }
            if let c = s.contrast, c < config.boringContrast, s.confidence < config.boringUnlessConfidence { return false }
        }
        return true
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
