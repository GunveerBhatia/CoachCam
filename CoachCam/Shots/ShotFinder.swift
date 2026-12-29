import CoreGraphics
import Foundation

/// One shot on offer: exactly what a real lens (1×, 2×, 4×, 8×) would see, placed somewhere
/// in the current view. `rect` is in the current view (0–1, upright); its size is
/// current zoom ÷ lens.
struct ShotOption: Equatable, Identifiable {
    enum Kind: String, CaseIterable { case wide, subject, detail, light }

    var id = 0
    var kind: Kind
    var rect: CGRect
    var lens: CGFloat
    var score: Double
    var subjectID: Int?
    var subjectKind: SubjectKind?
    /// Why it scored like that (log only).
    var notes = ""
}

/// Looks at the current view and scores many lens-sized frames, the way a photographer would
/// (see docs/photo-playbook.md): a clear subject, good light, a clean background, nothing
/// blocking it, balance. Hard no: a cut-off head, a frame cutting at the knees or ankles.
/// Then picks up to 4 that are truly different. Pure; tested.
enum ShotFinder {
    struct Input {
        var subjects: [StableSubject]
        var landscape: Double = 0
        var image: LumaImage?
        /// The current view's display zoom (0.5, 1, 2…).
        var zoom: CGFloat
        /// Lenses a shot may use, e.g. [1, 2, 4, 8] (only those ≥ the current zoom count).
        var lenses: [CGFloat]
        /// Faces seen (upright), for head size and where the head really starts.
        var faces: [CGRect] = []
    }

    /// The smallest target allowed, as a share of the view (smaller can't be judged or held).
    static let smallestSide: CGFloat = 1.0 / 16

    static func options(_ input: Input, max count: Int = 4) -> [ShotOption] {
        choose(candidates(input), max: count)
    }

    // MARK: - Candidates

    static func candidates(_ input: Input) -> [ShotOption] {
        let sides = input.lenses
            .filter { $0 >= input.zoom * 0.99 }
            .map { (lens: $0, side: input.zoom / $0) }
            .filter { $0.side >= smallestSide && $0.side <= 1.0001 }
        let subjects = input.subjects.filter { !$0.isScene }
        var out: [ShotOption] = []

        for s in subjects {
            for (lens, side) in sides where side < 0.999 {
                switch s.kind {
                case .person:
                    if let o = personFrame(s, lens: lens, side: side, input: input) { out.append(o) }
                case .animal, .object:
                    out.append(contentsOf: objectFrames(s, lens: lens, side: side, input: input))
                case .scene:
                    break
                }
            }
        }
        if let wide = wideFrame(input, sides: sides) { out.append(wide) }
        if let light = lightFrame(input, sides: sides) { out.append(light) }
        return out.filter { $0.score > 0 }
    }

    /// Where the head really starts: the top of the face plus room for hair, a turban, a hijab
    /// or a hat (they count as the head), or the top of the body box.
    static func headTop(_ person: CGRect, faces: [CGRect]) -> (top: CGFloat, face: CGRect?) {
        let face = faces.filter { person.insetBy(dx: -0.02, dy: -0.02).contains(CGPoint(x: $0.midX, y: $0.midY)) }
            .max { $0.area < $1.area }
        guard let face else { return (person.minY, nil) }
        return (min(person.minY, face.minY - face.height * 0.55), face)
    }

    /// How good a frame's bottom edge is for a person: cut between joints, never at the neck,
    /// knees or ankles. `c` = how far down the body the edge falls (0 = top of head, 1 = feet).
    static func cutScore(_ c: CGFloat) -> Double {
        switch c {
        case ..<0.18: return 0             // at the neck or the face: never
        case ..<0.22: return 0.4
        case ..<0.34: return 1             // head and shoulders, chest
        case ..<0.44: return 0.5           // elbows, waist
        case ..<0.48: return 0.8
        case ..<0.53: return 0.6           // wrists
        case ..<0.68: return 1             // hips to mid-thigh
        case ..<0.8: return 0.25           // knees
        case ..<0.9: return 0.6            // mid-calf
        case ..<1.0: return 0.2            // ankles
        case ..<1.04: return 0.3           // feet touching the edge
        default: return 1                  // whole body with room
        }
    }

    private static func personFrame(_ s: StableSubject, lens: CGFloat, side: CGFloat, input: Input) -> ShotOption? {
        let (top, face) = headTop(s.box, faces: input.faces)
        let bodyHeight = max(s.box.maxY - top, (face?.height ?? 0) * 7.2)
        let headroom = side * 0.11
        var x = (face.map { ($0.midX + s.box.midX) / 2 } ?? s.box.midX) - side / 2
        var y = top - headroom
        x = min(max(x, 0), 1 - side)
        y = min(max(y, 0), 1 - side)
        let frame = CGRect(x: x, y: y, width: side, height: side)
        var notes: [String] = []

        // Hard no: the head isn't all in (measured from the top of hair, turban or hat).
        if top < frame.minY + side * 0.02 { return nil }
        if let face, face.minX < frame.minX || face.maxX > frame.maxX { return nil }
        // A face filling most of the frame is too tight.
        if let face, face.height > side * 0.5 { return nil }

        let c = (frame.maxY - top) / max(bodyHeight, 0.001)
        let cut = cutScore(c)
        if cut == 0 { return nil }
        notes.append(String(format: "cut %.2f", c))
        let room = (top - frame.minY) / side
        var penalty = 0.0
        if room > 0.22 { penalty += Double(room - 0.22) * 1.2; notes.append("too much headroom") }

        let visible = s.box.intersection(frame)
        let fillHeight = visible.isNull ? 0 : visible.height / side
        let fill = c >= 1 ? band(Double(fillHeight), low: 0.45, high: 0.92) : band(Double(fillHeight), low: 0.5, high: 1.01)
        // A body wider than the frame (a whole person in a tight frame) only works when tight.
        if s.box.width > side * 1.02, c > 0.45 { penalty += 0.25; notes.append("sides cut") }

        var option = ShotOption(kind: .subject, rect: frame, lens: lens, score: 0, subjectID: s.id, subjectKind: .person)
        option.score = common(frame, subject: s, input: input, fill: fill, cut: cut, penalty: penalty, notes: &notes)
        option.notes = notes.joined(separator: ", ")
        return option
    }

    private static func objectFrames(_ s: StableSubject, lens: CGFloat, side: CGFloat, input: Input) -> [ShotOption] {
        let size = max(s.box.width, s.box.height)
        let fill = size / side
        var out: [ShotOption] = []
        let frame = CGRect(x: min(max(s.box.midX - side / 2, 0), 1 - side),
                           y: min(max(s.box.midY - side / 2, 0), 1 - side), width: side, height: side)
        var notes: [String] = []
        if fill >= 0.3, fill <= 0.85, frame.contains(s.box.insetBy(dx: 0.002, dy: 0.002)) {
            var o = ShotOption(kind: .subject, rect: frame, lens: lens, score: 0, subjectID: s.id, subjectKind: s.kind)
            o.score = common(frame, subject: s, input: input, fill: band(Double(fill), low: 0.4, high: 0.75),
                             cut: 1, penalty: 0, notes: &notes)
            o.notes = notes.joined(separator: ", ")
            out.append(o)
        } else if s.kind == .object, fill > 1.15, fill < 3, side * CGFloat(input.image?.width ?? 96) >= 10 {
            // Closer than the whole thing: a detail (texture, a corner of it).
            var o = ShotOption(kind: .detail, rect: frame, lens: lens, score: 0, subjectID: s.id, subjectKind: s.kind)
            o.score = common(frame, subject: s, input: input, fill: 0.8, cut: 1, penalty: 0.08, notes: &notes)
            if let image = input.image, let d = image.detail(frame), d < 6 { o.score -= 0.2; notes.append("no texture") }
            o.notes = notes.joined(separator: ", ")
            out.append(o)
        }
        return out
    }

    /// The whole place: the current view itself when it's a real lens, or the widest lens
    /// view around what's interesting.
    private static func wideFrame(_ input: Input, sides: [(lens: CGFloat, side: CGFloat)]) -> ShotOption? {
        let people = input.subjects.filter { $0.kind == .person }
        // Never the 0.5× for a close face.
        let bigFace = input.faces.contains { $0.height > 0.12 } || people.contains { $0.box.height > 0.6 }
        guard let widest = sides.max(by: { $0.side < $1.side }) else { return nil }
        if widest.lens < 1, bigFace { return nil }
        let side = widest.side
        let interest = input.subjects.filter { !$0.isScene }
        var cx: CGFloat = 0.5, cy: CGFloat = 0.5
        if !interest.isEmpty {
            let w = interest.map { $0.box.area }.reduce(0, +)
            if w > 0 {
                cx = interest.map { $0.box.midX * $0.box.area }.reduce(0, +) / w
                cy = interest.map { $0.box.midY * $0.box.area }.reduce(0, +) / w
            }
        }
        let frame = CGRect(x: min(max(cx - side / 2, 0), 1 - side), y: min(max(cy - side / 2, 0), 1 - side),
                           width: side, height: side)
        var score = 0.35 + input.landscape * 0.4
        var notes = ["wide"]
        if let image = input.image {
            score += lightScore(image.mean(frame)) * 0.15
            // A place shot needs something to look at, but not a mess.
            if let d = image.detail(frame) {
                score += d < 4 ? -0.15 : (d > 40 ? -0.1 : 0.05)
                notes.append(String(format: "detail %.0f", d))
            }
        }
        // People cut by the frame's edge look wrong in a place shot.
        for p in people where cutByEdge(p.box, frame) { score -= 0.15 }
        if bigFace { score -= 0.15 }
        return ShotOption(kind: .wide, rect: frame, lens: widest.lens, score: score, notes: notes.joined(separator: ", "))
    }

    /// The light: a part of the view clearly brighter than the rest (a lamp, a window, sun on a
    /// wall), with some detail in it.
    private static func lightFrame(_ input: Input, sides: [(lens: CGFloat, side: CGFloat)]) -> ShotOption? {
        guard let image = input.image, let all = image.mean(CGRect(x: 0, y: 0, width: 1, height: 1)) else { return nil }
        var best: ShotOption?
        for (lens, side) in sides where side >= 0.2 && side <= 0.6 {
            let step = side / 2
            var y: CGFloat = 0
            while y + side <= 1.0001 {
                var x: CGFloat = 0
                while x + side <= 1.0001 {
                    let frame = CGRect(x: x, y: y, width: side, height: side)
                    if let m = image.mean(frame), let d = image.detail(frame) {
                        let lift = (m - all) / 60
                        if lift > 0.6, d > 5, m < 245 {
                            let score = min(0.75, 0.3 + lift * 0.25) + (d > 12 ? 0.05 : 0)
                            if score > (best?.score ?? 0) {
                                best = ShotOption(kind: .light, rect: frame, lens: lens, score: score,
                                                  notes: String(format: "light +%.0f", m - all))
                            }
                        }
                    }
                    x += step
                }
                y += step
            }
        }
        return best
    }

    // MARK: - Shared judgement

    private static func common(_ frame: CGRect, subject s: StableSubject, input: Input, fill: Double, cut: Double,
                               penalty: Double, notes: inout [String]) -> Double {
        var p = penalty
        let subjectTerm = s.kind.weight * min(1, s.confidence)
        var light = 0.6, clean = 0.6
        if let image = input.image {
            let subjectLuma = s.luma.map { $0 * 255 }
            light = subjectLuma.map { lightScore($0, low: 80, high: 210) } ?? lightScore(image.mean(frame))
            if let all = image.detail(frame), let inner = image.detail(s.box.intersection(frame)) {
                let a = Double(frame.area), b = Double(s.box.intersection(frame).area)
                let background = a - b > 1e-4 ? (all * a - inner * b) / (a - b) : all
                clean = 1 - min(1, max(0, (background - 8) / 32))
                notes.append(String(format: "bg %.0f", background))
            }
        }
        // Others cut by the frame's edge, or standing in front of the subject.
        for o in input.subjects where o.id != s.id && !o.isScene {
            if o.box.intersection(s.box).area > o.box.area * 0.8 { continue }   // Part of the subject.
            if cutByEdge(o.box, frame) { p += o.kind == .person ? 0.2 : 0.08; notes.append("cuts \(o.kind)") }
            let overlap = o.box.intersection(s.box).area
            if overlap > s.box.area * 0.25, o.kind != .object || o.box.area < s.box.area {
                p += 0.3; notes.append("blocked")
            }
        }
        // Balance: centre or a third.
        let dx = min(abs(s.box.midX - frame.midX), abs(s.box.midX - (frame.minX + frame.width / 3)),
                     abs(s.box.midX - (frame.maxX - frame.width / 3))) / frame.width
        let balance = max(0, 1 - Double(dx) * 5)
        if s.speed > 0.5 { p += (s.speed - 0.5) * 0.4; notes.append("moving") }
        if s.eyesOpen == false { p += 0.08; notes.append("eyes closed") }
        return subjectTerm * 0.3 + light * 0.15 + clean * 0.15 + balance * 0.1 + fill * 0.15 + cut * 0.15 - p
    }

    static func lightScore(_ mean: Double?, low: Double = 70, high: Double = 195) -> Double {
        guard let m = mean else { return 0.5 }
        if m < low { return max(0, (m - 15) / (low - 15)) }
        if m > high { return max(0, (248 - m) / (248 - high)) }
        return 1
    }

    static func band(_ v: Double, low: Double, high: Double) -> Double {
        if v < low { return max(0, v / low) }
        if v > high { return max(0, 1 - (v - high) * 3) }
        return 1
    }

    /// Partly in and partly out of the frame.
    static func cutByEdge(_ box: CGRect, _ frame: CGRect) -> Bool {
        let inside = box.intersection(frame).area
        let share = box.area > 0 ? inside / box.area : 0
        return share > 0.12 && share < 0.85
    }

    // MARK: - Choosing

    /// Two frames show the same photo.
    static func same(_ a: ShotOption, _ b: ShotOption) -> Bool {
        if a.rect.iou(b.rect) > 0.45 { return true }
        if let s = a.subjectID, s == b.subjectID, a.kind == b.kind, abs(log2(a.lens / b.lens)) < 0.6 { return true }
        return false
    }

    /// The best, then up to `max − 1` more that are clearly different (a new kind of shot
    /// gets a small bonus). Fewer when the scene is boring.
    static func choose(_ all: [ShotOption], max count: Int = 4) -> [ShotOption] {
        guard let top = all.max(by: { $0.score < $1.score }), top.score >= 0.3 else { return [] }
        var picked = [top]
        var rest = all.filter { $0 != top }
        while picked.count < count {
            let kinds = Set(picked.map(\.kind))
            let ranked = rest
                .filter { o in !picked.contains { same($0, o) } && o.score >= 0.3 && o.score >= top.score * 0.55 }
                .map { o in (o, o.score + (kinds.contains(o.kind) ? 0 : 0.08)) }
                .max { $0.1 < $1.1 }
            guard let next = ranked?.0 else { break }
            picked.append(next)
            rest.removeAll { $0 == next }
        }
        return picked
    }
}
