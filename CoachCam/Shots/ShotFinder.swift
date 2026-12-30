import CoreGraphics
import Foundation

/// One shot on offer: exactly what a real lens (0.5×, 1×, 1.4×, 2×, 3×, 4×, 8×) would see,
/// placed somewhere in the current view. `rect` is in the current view (0–1, upright); its
/// size is current zoom ÷ lens.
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
    /// How much fine detail a close-up holds (0 when not judged).
    var texture = 0.0
}

/// Frames the moment, not the object (docs/photo-playbook.md, owner's test of build 53).
///
/// It scores many lens-sized frames at every size and position (wider ones and ones shifted
/// in every direction, not only centred on the thing) and asks what a photographer asks:
/// - Is the subject's whole shape in? Never cut off the end of something by accident. A
///   frame inside the subject is a close-up: welcome as another option, never the default.
/// - Are the surroundings that explain it in: what it sits on, the light falling on it?
///   A subject filling the frame with no context scores low.
/// - Composition: off-centre balance, diagonals and leading lines, light and shadow, layers.
/// - People: the head always in, never cut at the neck, knees or ankles.
/// Then it picks up to 4 truly different frames, a whole-shape frame first. Pure; tested.
enum ShotFinder {
    struct Input {
        var subjects: [StableSubject]
        var landscape: Double = 0
        var image: LumaImage?
        /// The current view's display zoom (0.5, 1, 2…).
        var zoom: CGFloat
        /// Lenses a shot may use, e.g. [0.5, 1, 2, 4, 8] (only those ≥ the current zoom count).
        var lenses: [CGFloat]
        /// Faces seen (upright), for head size and where the head really starts.
        var faces: [CGRect] = []
    }

    /// The smallest target allowed, as a share of the view (smaller can't be judged or held).
    static let smallestSide: CGFloat = 1.0 / 16

    static func options(_ input: Input, max count: Int = 4) -> [ShotOption] {
        choose(candidates(input, wayOut: true), max: count, input: input)
    }

    /// `a` lies wholly within `r`.
    static func inside(_ a: CGRect, _ r: CGRect) -> Bool {
        a.minX >= r.minX - 1e-6 && a.maxX <= r.maxX + 1e-6 && a.minY >= r.minY - 1e-6 && a.maxY <= r.maxY + 1e-6
    }

    /// Faces close to the camera (big in the view): those people are the subject.
    static func bigFaces(_ input: Input) -> [CGRect] { input.faces.filter { $0.height > 0.12 } }

    /// Whether a 1× frame (half the view) could hold every big face with room around it; if
    /// not, the person is too close for anything but the wide lens.
    static func facesFitAt1x(_ input: Input) -> Bool {
        let big = bigFaces(input)
        guard let first = big.first else { return true }
        let all = big.dropFirst().reduce(first) { $0.union($1) }
        return all.width <= 0.5 * 0.8 && all.height <= 0.5 * 0.6
    }

    // MARK: - Candidates

    /// `wayOut`: also keep the whole view where a close face rules out the ultra-wide, as a last
    /// way out for the picker only (Auto's steps and the scene ideas never use it).
    static func candidates(_ input: Input, wayOut: Bool = false) -> [ShotOption] {
        let sides = input.lenses
            .filter { $0 >= input.zoom * 0.99 }
            .map { (lens: $0, side: min(1, input.zoom / $0)) }
            .filter { $0.side >= smallestSide }
        guard !sides.isEmpty else { return [] }
        let look = Look(input)
        let widest = sides.map(\.side).max() ?? 1
        var out: [ShotOption] = []
        for (lens, side) in sides {
            for frame in positions(side: side, input: input) {
                if let o = judge(frame, lens: lens, widest: wayOut && side >= widest - 0.0001, look: look) { out.append(o) }
            }
        }
        if let light = lightFrame(input, sides: sides, look: look) { out.append(light) }
        return thin(out.filter { $0.score > 0 })
    }

    /// Where frames of this size go: a grid over the whole view (shifted in every direction),
    /// plus frames that put each subject on a third or in the centre. Small frames only near a
    /// subject (they're details).
    static func positions(side: CGFloat, input: Input) -> [CGRect] {
        if side >= 0.999 { return [CGRect(x: 0, y: 0, width: 1, height: 1)] }
        let room = 1 - side
        var origins: [CGPoint] = []
        let step = max(side / 4, 0.04)
        let n = max(1, Int((room / step).rounded(.up)))
        for j in 0...n {
            for i in 0...n {
                origins.append(CGPoint(x: room * CGFloat(i) / CGFloat(n), y: room * CGFloat(j) / CGFloat(n)))
            }
        }
        for s in input.subjects where !s.isScene {
            let cx = s.box.midX, cy = s.box.midY
            for fx in [0.5, 1.0 / 3, 2.0 / 3] as [CGFloat] {
                for fy in [0.5, 0.42, 2.0 / 3] as [CGFloat] {
                    origins.append(CGPoint(x: cx - side * fx, y: cy - side * fy))
                }
            }
            if s.kind == .person {
                let top = headTop(s.box, faces: input.faces).top
                for fx in [0.5, 1.0 / 3, 2.0 / 3] as [CGFloat] {
                    origins.append(CGPoint(x: cx - side * fx, y: top - side * 0.1))
                }
            }
        }
        var frames: [CGRect] = []
        for o in origins {
            let f = CGRect(x: min(max(o.x, 0), room), y: min(max(o.y, 0), room), width: side, height: side)
            if side < 0.2, !input.subjects.contains(where: { !$0.isScene && $0.box.intersects(f) }) { continue }
            if !frames.contains(where: { abs($0.minX - f.minX) < 0.005 && abs($0.minY - f.minY) < 0.005 }) { frames.append(f) }
        }
        return frames
    }

    /// Keeps the best few frames of each kind, subject and lens (enough to choose from).
    private static func thin(_ all: [ShotOption]) -> [ShotOption] {
        var groups: [String: [ShotOption]] = [:]
        for o in all { groups["\(o.kind.rawValue)-\(o.subjectID ?? -9)-\(o.lens)", default: []].append(o) }
        return groups.values.flatMap { $0.sorted { $0.score > $1.score }.prefix(3) }
    }

    // MARK: - Judging one frame

    /// How one subject sits in a frame.
    enum Fit: Equatable {
        case whole          // Its whole shape is in (or it's cut only where the view itself ends).
        case closeUp        // The frame is inside it: a clearly intentional close-up.
        case cut(Double)    // Cut by the frame: how much of it is out (0–1).
        case out            // Not in it (or barely).
    }

    static func isCut(_ f: Fit) -> Bool { if case .cut = f { return true }; return false }

    static func fit(_ box: CGRect, in frame: CGRect) -> Fit {
        let inter = box.intersection(frame)
        let inside = inter.isNull ? 0 : inter.area / max(box.area, 1e-6)
        if inside < 0.1 { return .out }
        if !inter.isNull, inter.area / max(frame.area, 1e-6) > 0.82, inside < 0.8 { return .closeUp }
        // A side of the box outside the frame counts only where the frame could have included it.
        let m: CGFloat = 0.004
        var cutSides = 0
        if box.minX < frame.minX - m, frame.minX > 0.002 { cutSides += 1 }
        if box.maxX > frame.maxX + m, frame.maxX < 0.998 { cutSides += 1 }
        if box.minY < frame.minY - m, frame.minY > 0.002 { cutSides += 1 }
        if box.maxY > frame.maxY + m, frame.maxY < 0.998 { cutSides += 1 }
        return cutSides == 0 ? .whole : .cut(Double(1 - inside))
    }

    /// `widest`: the widest frame of a picker's way-out pass (see `candidates(wayOut:)`).
    private static func judge(_ frame: CGRect, lens: CGFloat, widest: Bool, look: Look) -> ShotOption? {
        let input = look.input
        let subjects = input.subjects.filter { !$0.isScene }
        var notes: [String] = []
        var penalty = 0.0
        var score0 = 0.0   // Bonuses found along the way.
        var texture = 0.0

        // Never cut a face: any face partly in the frame, or touching its edge, rules it out
        // (unless the view itself ends there).
        for f in input.faces {
            let inter = f.intersection(frame)
            guard !inter.isNull, inter.area > 0 else { continue }
            let m = f.width * 0.15
            let cutLeft = f.minX < frame.minX + m && frame.minX > 0.002
            let cutRight = f.maxX > frame.maxX - m && frame.maxX < 0.998
            let cutTop = f.minY < frame.minY + f.height * 0.3 && frame.minY > 0.002
            let cutBottom = f.maxY > frame.maxY - f.height * 0.1 && frame.maxY < 0.998
            if cutLeft || cutRight || cutTop || cutBottom { return nil }
        }

        // How each subject sits, and the person rules.
        var whole: [StableSubject] = []
        var closeUps: [StableSubject] = []
        for s in subjects {
            var f = fit(s.box, in: frame)
            if s.kind == .person, f != .out {
                guard let p = personRules(s, frame: frame, input: input, notes: &notes) else { return nil }
                penalty += p.penalty
                // A person framed waist-up or head-and-shoulders is a whole portrait, not a cut.
                if isCut(f) || f == .closeUp {
                    // (A cost, not a bar: they may be a passer-by.)
                    if p.portrait { f = .whole } else { penalty += 0.2; notes.append("person cut") }
                }
            }
            // Cut by the view's own edge: in this photo it's cut too (a hurried view is not a
            // framed one). Every frame that keeps that edge shares the fault; one that frames
            // around it doesn't.
            if f == .whole, let side = viewCut(s.box, frame) {
                if s.kind == .person {
                    // People: the head and portrait rules (and the stray-fragment rule) decide.
                } else if (side > 0.6 || s.box.area > 0.2) && !isMainOfView(s, subjects) {
                    penalty += 0.03   // A room, a table, the floor: the setting.
                } else if side > 0.6 || s.box.area > 0.2 {
                    penalty += 0.06; notes.append("cut by the view")   // The main thing itself: cut in this photo.
                }
                else {
                    // Matters for what the photo is about; little for a small thing at the side.
                    let share = Double(s.box.area / max(subjects.map(\.box.area).max() ?? 1, 1e-6))
                    penalty += 0.03 + 0.11 * min(1, share)
                    if share > 0.5 { notes.append("cut by the view") }
                }
            }
            switch f {
            case .whole: whole.append(s)
            case .closeUp: closeUps.append(s)
            case .cut(let share):
                // Cutting the end off something by accident. People have their own rules above
                // (a frame may stop at the hips); for things it's always a fault.
                if s.kind != .person {
                    // Bigger than this frame (a table, the floor): it can't fit, so it's the setting.
                    // (An animal is never the setting: half a dog is a cut dog.)
                    // (But the main thing in the view is never "the setting": half a bed is a cut bed.)
                    let mainOfView = subjects.max { importance($0) < importance($1) }?.id == s.id
                    // Part of something bigger in view (the egg on the plate): a close-up of the plate
                    // may crop it.
                    let partOf = subjects.contains { o in o.id != s.id && o.box.area > s.box.area * 1.5
                        && inside(s.box, o.box.insetBy(dx: -0.02, dy: -0.02)) }
                    if s.kind == .object, !mainOfView, s.box.width > frame.width * 1.05 || s.box.height > frame.height * 1.05 {
                        penalty += 0.06
                    } else if s.kind == .object, partOf {
                        penalty += 0.05
                    } else {
                        let big = s.box.area >= (subjects.map(\.box.area).max() ?? 0) * 0.35
                        penalty += (big ? 0.3 : 0.1) + share * 0.3
                        notes.append("cuts \(s.kind)")   // Never the first pick.
                    }
                }
            case .out:
                // A bit of a pet poking into the frame (a paw, a tail) still reads as a cut pet.
                if s.kind == .animal, s.box.intersection(frame).area > s.box.area * 0.03 {
                    penalty += 0.2; notes.append("cuts animal")
                } else if s.kind == .object, subjects.max(by: { importance($0) < importance($1) })?.id == s.id,
                          s.box.intersection(frame).area > frame.area * 0.03 {
                    // A sliver of the main thing along the frame's edge (the top of the sofa).
                    penalty += 0.15; notes.append("cuts \(s.kind)")
                }
            }
        }

        // A light source (a lamp, a blown window) is never the subject: it's the light.
        let main = (whole + closeUps).filter { !isLightSource($0, input: input) }.max { importance($0) < importance($1) }
        let closeUp = main.map { m in closeUps.contains { $0.id == m.id } } ?? false
        let kind: ShotOption.Kind
        if let main {
            kind = closeUp ? .detail : (widest && whole.count >= subjects.count ? .wide : .subject)
            if closeUp, let image = input.image, let d = image.detail(frame) {
                // A close-up lives on texture: crisp food, fur, bark. A blank one is nothing.
                texture = d
                if d < 6 { penalty += 0.2; notes.append("no texture") }
                else { score0 += min(0.12, max(0, (d - 10) / 25 * 0.12)); notes.append(String(format: "texture %.0f", d)) }
                // (And the nearer its centre, the better.)
                let gap = Double(hypot(frame.midX - main.box.midX, frame.midY - main.box.midY))
                penalty += 0.1 * min(1, gap / max(Double(hypot(main.box.width, main.box.height)) / 2, 0.01))
            }
            // Only a close-up of its heart (the cake, not the topper beside it) can come first:
            // the subject's centre sits in the frame's central half (never a corner close-up).
            // Geometry only: it holds with or without the camera image.
            if closeUp, !onItsMiddle(frame, subject: main.box) {
                notes.append("off its middle")
            }
        } else if widest, abs(frame.midX - 0.5) < 0.02, abs(frame.midY - 0.5) < 0.02 {
            kind = .wide
        } else {
            return nil
        }

        // The parts of the score.
        let tone = look.tone(frame)
        let exposure = main.flatMap { $0.luma }.map { lightScore($0 * 255, low: 80, high: 210) } ?? lightScore(input.image?.mean(frame))
        var parts: [(String, Double, Double)] = []   // name, value 0–1, weight
        if let main {
            let inter = main.box.intersection(frame)
            let fill = Double(inter.isNull ? 0 : inter.area / frame.area)
            var context = closeUp ? 0.55 : contextScore(fill: fill, person: main.kind == .person)
            // A portrait: judged by how big the face is in the frame, not how much body fills it.
            if main.kind == .person, !closeUp, let face = headTop(main.box, faces: input.faces).face {
                let f = Double(face.height / frame.height)
                if face.height >= 0.08 {
                    // Near the camera, facing it: head and shoulders to the waist reads best;
                    // stepping back only adds what's around them.
                    context = f < 0.15 ? 0.3 : (f < 0.3 ? 0.3 + (f - 0.15) / 0.15 * 0.7 : (f <= 0.48 ? 1 : max(0.2, 1 - (f - 0.48) * 4)))
                } else if main.box.maxY > frame.maxY + 0.004 {
                    context = f < 0.08 ? 0.5 : (f <= 0.32 ? 1 : max(0.2, 1 - (f - 0.32) * 4))
                }
            }
            // A landscape with small figures in it: the whole place is the context.
            if widest, input.landscape > 0 { context = max(context, 0.5 + input.landscape * 0.5) }
            if context < 0.4, !closeUp { notes.append("fills the frame") }
            parts.append(("subject", main.kind.weight * min(1, main.confidence), 0.24))
            parts.append(("context", context, 0.16))
            // Someone facing the camera reads well centred (a portrait), as well as on a third.
            var bal = balance(focus(main, faces: input.faces), frame)
            if main.kind == .person, let face = headTop(main.box, faces: input.faces).face, !closeUp {
                bal = max(bal, 1 - Double(abs(face.midX - frame.midX) / frame.width) * 2)
            }
            parts.append(("balance", bal, 0.1))
            parts.append(("setting", setting(main.box, frame, look: look), 0.08))
            parts.append(("clean", look.clean(frame, subject: main.box), 0.14))
            notes.append(String(format: "fill %.2f", fill))
        } else {
            // A place with no subject: the whole view, worth it for a landscape or good light.
            parts.append(("place", 0.45 + input.landscape * 0.45, 0.24))
            parts.append(("context", 0.6, 0.16))
            parts.append(("balance", 0.6, 0.1))
            parts.append(("setting", look.brightSpot.map { frame.contains(CGPoint(x: $0.midX, y: $0.midY)) ? 1 : 0.5 } ?? 0.5, 0.08))
            parts.append(("clean", look.busyness(frame), 0.08))
        }
        parts.append(("lines", look.lines(frame), 0.1))
        parts.append(("tone", tone, 0.1))
        parts.append(("layers", look.layers(frame), 0.06))
        parts.append(("light", exposure, 0.1))

        // Others standing in front of the subject; things moving; closed eyes.
        if let main {
            for o in subjects where o.id != main.id {
                if o.box.intersection(main.box).area > o.box.area * 0.8 { continue }   // Part of it.
                let overlap = o.box.intersection(main.box).area
                let group = o.kind == .person && main.kind == .person && o.box.area / max(main.box.area, 1e-6) > 0.4
                if !group, main.kind != .object, overlap > main.box.area * 0.25, o.kind != .object || o.box.area < main.box.area {
                    penalty += 0.3; notes.append("blocked")
                }
            }
            if main.speed > 0.5 { penalty += (main.speed - 0.5) * 0.4; notes.append("moving") }
            if main.eyesOpen == false { penalty += 0.08; notes.append("eyes closed") }
            // A person with the thing beside them (her bananas, his pizza): both in is the story.
            // (Not for someone near the camera facing it: their face is the photo.)
            if main.kind == .person, !closeUp, (headTop(main.box, faces: input.faces).face?.height ?? 0) < 0.08 {
                let reach = main.box.insetBy(dx: -main.box.width * 0.6, dy: -main.box.height * 0.4)
                for o in subjects where o.kind != .person && o.id != main.id && o.box.intersects(reach)
                    && o.box.area >= main.box.area * 0.2 && o.box.area <= main.box.area * 5 {
                    let inter = o.box.intersection(frame)
                    let share = inter.isNull ? 0 : inter.area / o.box.area
                    if share >= 0.5 { score0 += 0.05 * Double(min(1, share)); notes.append("with \(o.kind)") }
                    break
                }
            }
        }
        // Part of someone else at the frame's edge (a leg, an arm) pulls the eye away.
        for p in subjects where p.kind == .person && p.id != main?.id {
            let inter = p.box.intersection(frame)
            guard !inter.isNull, inter.area > 0 else { continue }
            let share = inter.area / max(p.box.area, 1e-6)
            let atViewEdge = p.box.minX < 0.01 || p.box.maxX > 0.99 || p.box.minY < 0.01 || p.box.maxY > 0.99
            let atFrameEdge = inter.minX <= frame.minX + 0.01 || inter.maxX >= frame.maxX - 0.01
            if main != nil, atViewEdge, atFrameEdge, inter.width < frame.width * 0.2 {
                penalty += 0.1; notes.append("stray person at edge")
            } else if main == nil, cutByEdge(p.box, frame) || share < 0.85 && atViewEdge {
                penalty += 0.15
            }
        }
        // Lenses: the ultra-wide is softer at the edges; long digital zoom is softer.
        if lens < 0.99 { penalty += 0.04 }
        if lens < 0.99, closeUp { penalty += 0.04 }   // A close-up wants a longer lens.
        if lens > 2.01 { penalty += 0.04 * Double(log2(lens / 2)) }
        // A speck blown up past 2× is a soft, grainy photo: show it with the place instead.
        if lens > 1.99, let main, main.box.height < 0.15 { penalty += 0.1; notes.append("small and soft") }
        // Never the ultra-wide for a close face.
        // (Unless it's too close for anything else: a baby filling the view, two people at a table.)
        // (Kept as a last way out, never first: with every closer frame ruled out the view itself
        // is still a photo — real detection: a man cutting a cake, his face at the top edge.)
        if lens < 0.99, !bigFaces(input).isEmpty, facesFitAt1x(input) {
            guard widest else { return nil }
            penalty += 0.3; notes.append("faces fit closer")
        }
        // Two people close to the camera: leaving one out isn't a photo of them.
        let inFrame = bigFaces(input).filter { inside($0, frame) }
        if let f = inFrame.first, bigFaces(input).contains(where: { o in
            !o.intersects(frame) && o.height >= f.height * 0.6 }) {
            penalty += 0.25; notes.append("leaves out a face")
        }
        // The whole place with people cut by its edge looks wrong.

        var score = parts.reduce(0) { $0 + $1.1 * $1.2 } - penalty + score0
        // People first; and their whole body (the action, the outfit) beats a cut when it fits.
        if let main, main.kind == .person {
            score += 0.05
            // (Not when it shrinks them into the surroundings.)
            // Someone near the camera facing it is a portrait first: no reward for stepping back.
            let nearFace = (headTop(main.box, faces: input.faces).face?.height ?? 0) >= 0.08
            if fit(main.box, in: frame) == .whole, main.box.area / frame.area >= 0.2, !nearFace { score += 0.06; notes.append("whole body") }
        }
        if closeUp { score *= 0.8 }
        for (name, v, _) in parts where ["lines", "tone", "layers", "setting"].contains(name) && v > 0.7 { notes.append(name) }
        return ShotOption(kind: kind, rect: frame, lens: lens, score: score, subjectID: main?.id, subjectKind: main?.kind,
                          notes: notes.joined(separator: ", "), texture: texture)
    }

    /// A lamp, a blown window: brighter than a subject can be (nearly white all over).
    static func isLightSource(_ s: StableSubject, input: Input) -> Bool {
        guard s.kind == .object, s.box.area < 0.12 else { return false }
        if let l = s.luma, l > 0.88 { return true }
        // Its brightest small cell burnt out (the bulb, the window glass).
        guard let image = input.image else { return false }
        let top = Double(image.cells(s.box, columns: 4, rows: 4).compactMap { $0 }.max() ?? 0)
        let mean = image.mean(s.box) ?? 255
        return top > 236 || top > 215 && top - mean > 50   // a hot centre: the bulb in a lamp
    }

    /// A close-up is "on its middle" when the subject's centre lies in the frame's central half
    /// (25% in from each side). Anything else is a corner of it: never first, never offered.
    static func onItsMiddle(_ frame: CGRect, subject box: CGRect) -> Bool {
        frame.insetBy(dx: frame.width * 0.25, dy: frame.height * 0.25).contains(CGPoint(x: box.midX, y: box.midY))
    }

    static func isOffMiddle(_ o: ShotOption) -> Bool { o.notes.contains("off its middle") }

    static func isMainOfView(_ s: StableSubject, _ subjects: [StableSubject]) -> Bool {
        subjects.max { importance($0) < importance($1) }?.id == s.id
    }

    static func importance(_ s: StableSubject) -> Double {
        let edge = s.box.minX < 0.01 || s.box.maxX > 0.99 || s.box.minY < 0.01 || s.box.maxY > 0.99
        // A person comes first, unless it's only part of someone at the edge (a leg, an arm).
        return s.kind.weight * min(1, s.confidence) * Double(s.box.area).squareRoot()
            + (s.kind == .person ? (edge ? 0.1 : 0.5) : 0)
    }

    /// How much of the frame the subject should fill: enough to be the subject, with room for
    /// what explains it. A person can fill more (a portrait).
    static func contextScore(fill: Double, person: Bool) -> Double {
        // Zoom out only as far as the subject needs: a small subject lost in its surroundings
        // (the clutter around a hurried view) is worse than one that clearly owns the frame.
        let low = person ? 0.2 : 0.15, high = person ? 0.6 : 0.55, full = person ? 0.85 : 0.85
        if fill < low { return max(0.2, 0.35 + 0.65 * fill / low) }
        if fill <= high { return 1 }
        if fill <= full { return 1 - (fill - high) / (full - high) * 0.75 }
        return 0.15
    }

    /// Off-centre balance: the subject on a third reads best, centred is fine, at the edge is bad.
    static func balance(_ p: CGPoint, _ frame: CGRect) -> Double {
        let x = Double((p.x - frame.minX) / frame.width)
        let y = Double((p.y - frame.minY) / frame.height)
        func axis(_ v: Double) -> Double {
            let third = min(abs(v - 1.0 / 3), abs(v - 2.0 / 3))
            let centre = abs(v - 0.5)
            if third < 0.06 { return 1 }
            if centre < 0.05 { return 0.8 }
            if v < 0.15 || v > 0.85 { return 0.2 }
            return 0.7
        }
        return axis(x) * 0.6 + axis(y) * 0.4
    }

    /// Where the eye goes: a person's head (eyes), or the middle of a thing.
    static func focus(_ s: StableSubject, faces: [CGRect]) -> CGPoint {
        guard s.kind == .person else { return CGPoint(x: s.box.midX, y: s.box.midY) }
        if let face = headTop(s.box, faces: faces).face { return CGPoint(x: face.midX, y: face.midY) }
        return CGPoint(x: s.box.midX, y: s.box.minY + s.box.height * 0.1)
    }

    /// What explains the subject: room below it (what it sits on) and the light falling on it.
    static func setting(_ box: CGRect, _ frame: CGRect, look: Look) -> Double {
        var v = 0.5
        if box.maxY > frame.maxY + 0.004 {
            v = 0.6   // A portrait cut below: what it stands on isn't the point.
        } else if box.maxY < 0.985 {
            let below = Double((frame.maxY - box.maxY) / frame.height)
            v = below < 0.03 ? 0.2 : (below < 0.35 ? 0.85 : 0.6)
        }
        if let spot = look.brightSpot, frame.contains(CGPoint(x: spot.midX, y: spot.midY)), !box.contains(CGPoint(x: spot.midX, y: spot.midY)) {
            v = min(1, v + 0.3)
        }
        return v
    }

    /// Where the head really starts: the top of the face plus room for hair, a turban, a hijab
    /// or a hat (they count as the head), or the top of the body box.
    static func headTop(_ person: CGRect, faces: [CGRect]) -> (top: CGFloat, face: CGRect?) {
        let face = faces.filter { person.insetBy(dx: -0.02, dy: -0.02).contains(CGPoint(x: $0.midX, y: $0.midY)) }
            .max { $0.area < $1.area }
        guard let face else { return (person.minY, nil) }
        return (min(person.minY, face.minY - face.height * 0.55), face)
    }

    /// A person in the frame: nil if the frame breaks a hard rule (head cut, face cut, cut at
    /// the neck, face too big); otherwise a penalty for weaker cuts.
    private static func personRules(_ s: StableSubject, frame: CGRect, input: Input,
                                    notes: inout [String]) -> (penalty: Double, portrait: Bool)? {
        let (top, face) = headTop(s.box, faces: input.faces)
        let side = frame.height
        // The head isn't all in (unless the view itself ends there).
        if top < frame.minY + side * 0.02, frame.minY > 0.002 { return nil }
        if let face, face.minX < frame.minX - 0.002 || face.maxX > frame.maxX + 0.002 { return nil }
        if let face, face.height > side * 0.6 { return nil }
        var penalty = 0.0
        // Sides cut with no face to go by: most of them has to be in, not a strip of a sleeve.
        if face == nil {
            let inter = s.box.intersection(frame)
            if inter.isNull || inter.width < s.box.width * 0.6 { return nil }
        }
        let bodyHeight = max(s.box.maxY - top, (face?.height ?? 0) * 7.2)
        let room = (top - frame.minY) / side
        let sidesCut = (s.box.minX < frame.minX - 0.004 && frame.minX > 0.002) || (s.box.maxX > frame.maxX + 0.004 && frame.maxX < 0.998)
        var portrait = !sidesCut
        if s.box.maxY > frame.maxY + 0.004, frame.maxY < 0.998 {
            // Cut at the bottom and floating low in the frame: never.
            if room > 0.3 { return nil }
            let c = (frame.maxY - top) / max(bodyHeight, 0.001)
            let cut = cutScore(c)
            if cut == 0 { return nil }
            penalty += (1 - cut) * 0.3
            notes.append(String(format: "cut %.2f", c))
            // Arms cut by the sides only work when tight (head and shoulders, chest).
            portrait = !sidesCut || c <= 0.62
            // Arms out past the frame are fine to the waist; below that it looks cut.
            if sidesCut, c > 0.45 { penalty += c > 0.62 ? 0.25 : 0.08; notes.append("sides cut") }
            // The eye line belongs in the upper part of a portrait (about a third down).
            if let face {
                let eyes = (face.minY + face.height * 0.4 - frame.minY) / side
                if eyes > 0.4 { penalty += Double(eyes - 0.4) * 1.0; notes.append("eyes low") }
            }
            // Cut below and lots of empty space above: the face sinks. Eyes belong up top.
            if room > 0.26 { return nil }
            if room > 0.18 { penalty += Double(room - 0.18) * 2.5; notes.append("too much headroom") }
        }
        return (penalty, portrait && top >= frame.minY - 0.002 || frame.minY <= 0.002 && portrait)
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

    /// The light: a part of the view clearly brighter than the rest (a lamp, a window, sun on a
    /// wall), with some detail in it.
    private static func lightFrame(_ input: Input, sides: [(lens: CGFloat, side: CGFloat)], look: Look) -> ShotOption? {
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
                            let cuts = input.subjects.contains { s in !s.isScene && s.kind != .person && isCut(fit(s.box, in: frame)) }
                            // Never through a person or a face.
                            if input.subjects.contains(where: { $0.kind == .person && cutByEdge($0.box, frame) })
                                || input.faces.contains(where: { cutByEdge($0, frame) }) { x += step; continue }
                            let score = min(0.7, 0.3 + lift * 0.25) + (d > 12 ? 0.05 : 0) + look.lines(frame) * 0.05 - (cuts ? 0.15 : 0)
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
    /// The box runs off the view at an edge this frame keeps: how big the box is along that
    /// edge (0–1), or nil if it isn't cut by the view inside this frame.
    static func viewCut(_ box: CGRect, _ frame: CGRect) -> CGFloat? {
        var size: CGFloat?
        if box.minX < 0.005, frame.minX < 0.005 { size = max(size ?? 0, box.height) }
        if box.maxX > 0.995, frame.maxX > 0.995 { size = max(size ?? 0, box.height) }
        if box.minY < 0.005, frame.minY < 0.005 { size = max(size ?? 0, box.width) }
        if box.maxY > 0.995, frame.maxY > 0.995 { size = max(size ?? 0, box.width) }
        return size
    }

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

    /// The best whole-shape frame first (a close-up only if there's nothing else), then up to
    /// `max − 1` more that are clearly different (a new kind of shot gets a small bonus).
    /// Fewer when the scene is boring.
    static func choose(_ all: [ShotOption], max count: Int = 4, input: Input? = nil) -> [ShotOption] {
        // The main thing in the view; a first pick about something else needs to be clearly better.
        // (Someone facing the camera comes before anything else, and before someone turned away.)
        let viewMain = input.flatMap { i -> Int? in
            let all = i.subjects.filter { !$0.isScene && !isLightSource($0, input: i) }
            let facing = all.filter { $0.kind == .person && headTop($0.box, faces: i.faces).face != nil }
            return (facing.isEmpty ? all : facing).max { importance($0) < importance($1) }?.id
        }
        // Someone close to the camera, facing it: they're the subject of the first pick.
        let closePeople: Set<Int> = input.map { i in
            let big = bigFaces(i)
            return Set(i.subjects.filter { s in s.kind == .person && big.contains { inside($0, s.box.insetBy(dx: -0.02, dy: -0.02)) } }.map(\.id))
        } ?? []
        // The first pick: never the light, never a frame that cuts something off by accident.
        // The whole view has to be clearly the best photo (not just the safe one), and a
        // close-up has to be clearly better to come first (an intentional close-up).
        func firstScore(_ o: ShotOption) -> Double {
            o.score - (isWholeView(o) ? (smallFigures ? -0.05 : wholeViewMargin) : 0) - (o.kind == .detail ? closeMargin(o) : 0)
                - (viewMain != nil && o.subjectID != viewMain && !isWholeView(o) ? mainMargin : 0)
        }
        // A wide place with only small figures in it (a beach full of kites): the place is the photo.
        // (Real detection boxes people bent over a kite at a quarter of the view's height.)
        let smallFigures = input.map { i in
            i.landscape > 0 && i.subjects.filter { !$0.isScene && !($0.kind == .object && $0.confidence < 0.5) }.allSatisfy { $0.box.height < 0.15 || ($0.kind == .person && $0.box.height < 0.3 && $0.box.area < 0.06) }
        } ?? false
        // Real detection's "stands out" boxes are often a part of a thing (a knee, the corner of a
        // plate) or the whole view: a frame built on one isn't about anything nameable.
        func weakSubject(_ o: ShotOption) -> Bool {
            guard !isWholeView(o), o.kind != .wide, let i = input,
                  let s = i.subjects.first(where: { $0.id == o.subjectID }), s.kind == .object else { return false }
            let b = s.box
            let edges = [b.minX < 0.01, b.minY < 0.01, b.maxX > 0.99, b.maxY > 0.99].filter { $0 }.count
            return s.confidence < 0.5 || edges >= 2 || (b.width >= 0.9 && b.height >= 0.9)
        }
        // A close-up of a plate or a cake is a real photo; of a dog or a bed it's a fragment.
        func closeMargin(_ o: ShotOption) -> Double {
            guard let s = input?.subjects.first(where: { $0.id == o.subjectID }) else { return closeUpMarginBig }
            // (Food, flowers, a cake: things full of fine detail. A blanket or a dog: big margin.)
            // (Or the view is already of that one thing, like a cake filling it.)
            return s.kind == .object && (o.texture >= 22 || s.box.area >= 0.6) ? Self.closeUpMargin : closeUpMarginBig
        }
        var notLight = all.filter { $0.kind != .light }
        // Never first: a frame about a weak box, or a tight close-up (above 1×). The whole
        // subject or the place comes first; close-ups are other options.
        // (Real detection: a box that fills the view is the view, not a thing — a bed, a sofa.)
        let firm = notLight.filter { !weakSubject($0) && !($0.kind == .detail && $0.lens > 1.01)
            && !$0.notes.contains("faces fit closer") }
        // (Only if one of them could really be first: scores enough and isn't ruled out below.)
        if firm.contains(where: { $0.score >= 0.3 && !$0.notes.contains("cuts ") && !isOffMiddle($0) }) { notLight = firm }
        let withThem = notLight.filter { $0.subjectID.map(closePeople.contains) ?? false }
        if !withThem.isEmpty { notLight = withThem }
        let clean = notLight.filter { !$0.notes.contains("cuts ") && !isOffMiddle($0) && !$0.notes.contains("faces fit closer") }
        var pool = !clean.isEmpty ? clean : (!notLight.isEmpty ? notLight : all)
        // A detail is never first while a frame with the whole main subject in it is good enough
        // (unless that subject already fills most of the view: then a close-up is the photo).
        if let i = input, let mainID = viewMain, let mainBox = i.subjects.first(where: { $0.id == mainID })?.box,
           mainBox.area <= 0.8,
           all.contains(where: { ($0.kind == .subject || $0.kind == .wide) && $0.subjectID == mainID && $0.score >= 0.45
               && !$0.notes.contains("cut")
               && fit(mainBox, in: $0.rect) == .whole }) {
            let noDetail = pool.filter { $0.kind != .detail }
            if !noDetail.isEmpty { pool = noDetail }
        }
        guard var top = pool.max(by: { firstScore($0) < firstScore($1) }), top.score >= 0.3 else { return [] }
        // A crop that cuts a person short loses to a whole view that scores higher (real detection:
        // four at a picnic table cut down to two).
        let group = (input?.subjects.filter { $0.kind == .person && $0.confidence >= 0.5 && $0.box.height >= 0.2 }.count ?? 0) >= 2
        if group, !isWholeView(top), top.notes.range(of: #"(^|, )cut 0\.[0-9]"#, options: .regularExpression) != nil,
           let whole = pool.filter(isWholeView).max(by: { $0.score < $1.score }), whole.score > top.score {
            top = whole
        }
        var picked = [top]
        // A close-up off its subject's middle (a corner of it) is never on offer; nor a frame about
        // a weak box; a bright patch only when there's nothing else.
        var rest = all.filter { $0 != top && !isOffMiddle($0) && !(weakSubject($0) && $0.lens > 0.71) }
        // Real-detection review: other options must be photos too. No bright patch (a wall, the
        // sky), no blown-up speck, no close-up that cuts its subject, no frame that drops a face.
        rest.removeAll { $0.kind == .light || ($0.notes.contains("small and soft") && $0.lens > 2.01) || $0.notes.contains("leaves out a face")
            || ($0.kind == .detail && $0.notes.contains("cuts ")) }
        // A strong close-up is always on offer as another option.
        if let close = rest.filter({ $0.kind == .detail && $0.score >= max(0.45, top.score * 0.6) && !same($0, top) })
            .max(by: { $0.score < $1.score }) {
            picked.append(close)
            rest.removeAll { $0 == close }
        }
        while picked.count < count {
            let kinds = Set(picked.map(\.kind))
            let ranked = rest
                .filter { o in !picked.contains { same($0, o) || ($0.kind == .detail && o.kind == .detail && $0.subjectID != nil && $0.subjectID == o.subjectID) }
                    && o.score >= 0.3 && o.score >= top.score * 0.55 }
                .map { o in (o, o.score + (kinds.contains(o.kind) ? 0 : 0.08)) }
                .max { $0.1 < $1.1 }
            guard let next = ranked?.0 else { break }
            picked.append(next)
            rest.removeAll { $0 == next }
        }
        // Always a way out: the whole view is one of the options.
        if count > 1, !picked.contains(where: isWholeView), let wide = all.filter(isWholeView).max(by: { $0.score < $1.score }),
           wide.score >= 0.3, !picked.contains(where: { same($0, wide) }) {
            if picked.count >= count { picked.removeLast() }
            picked.append(wide)
        }
        return picked
    }

    /// The whole view must beat the best framed shot by this much to be the first pick.
    static let wholeViewMargin = 0.1
    /// A close-up must beat the whole view by this much to come first.
    static let closeUpMargin = 0.05
    static let closeUpMarginBig = 0.12
    static let mainMargin = 0.08

    static func isWholeView(_ o: ShotOption) -> Bool { o.rect.width >= 0.995 && o.rect.height >= 0.995 }

    /// One line per frame on offer, for the log: its score and why.
    static func explain(_ options: [ShotOption]) -> [String] {
        options.enumerated().map { i, o in
            String(format: "#%d %@ %@ (%.2f) at %.2f,%.2f · %@", i + 1, o.kind.rawValue, lensLabel(o.lens), o.score,
                   o.rect.minX, o.rect.minY, o.notes)
        }
    }

    static func lensLabel(_ z: CGFloat) -> String {
        abs(z - z.rounded()) < 0.01 ? "\(Int(z.rounded()))×" : String(format: "%.1f×", z)
    }
}

// MARK: - What the picture looks like

extension ShotFinder {
    /// Measurements of the view's picture, quick for any frame (summed-area tables): light and
    /// shadow, diagonal lines, layers, busyness, and where the brightest light is.
    struct Look {
        let input: Input
        let brightSpot: CGRect?
        private let w: Int, h: Int
        private let sum: [Double], sq: [Double], diag: [Double], edge: [Double]

        init(_ input: Input) {
            self.input = input
            guard let image = input.image, image.width > 2, image.height > 2 else {
                w = 0; h = 0; sum = []; sq = []; diag = []; edge = []; brightSpot = nil
                return
            }
            let w = image.width, h = image.height, p = image.pixels
            self.w = w; self.h = h
            let w1 = w + 1
            var s = [Double](repeating: 0, count: w1 * (h + 1)), q = s, dg = s, e = s
            for y in 0..<h {
                var rs = 0.0, rq = 0.0, rd = 0.0, re = 0.0
                for x in 0..<w {
                    let v = Double(p[y * w + x])
                    let gx = x + 1 < w && x > 0 ? Double(p[y * w + x + 1] - p[y * w + x - 1]) / 2 : 0
                    let gy = y + 1 < h && y > 0 ? Double(p[(y + 1) * w + x] - p[(y - 1) * w + x]) / 2 : 0
                    let mag = (gx * gx + gy * gy).squareRoot()
                    rs += v; rq += v * v
                    re += mag
                    // Diagonal-ness of the edge: 1 at 45°, 0 when level or upright.
                    rd += mag > 4 ? mag * (2 * abs(gx * gy) / (gx * gx + gy * gy)) : 0
                    let i = (y + 1) * w1 + x + 1
                    s[i] = s[i - w1] + rs; q[i] = q[i - w1] + rq; dg[i] = dg[i - w1] + rd; e[i] = e[i - w1] + re
                }
            }
            sum = s; sq = q; diag = dg; edge = e
            // The brightest clear patch (a window, a lamp, sun on the floor).
            var best: (CGRect, Double)?
            let all = image.mean(CGRect(x: 0, y: 0, width: 1, height: 1)) ?? 128
            for j in 0..<6 {
                for i in 0..<6 {
                    let r = CGRect(x: CGFloat(i) / 6, y: CGFloat(j) / 6, width: 1.0 / 6, height: 1.0 / 6)
                    // Light falling on things, not the source: lifted but not burnt out.
                    if let m = image.mean(r), m - all > 45, 230 > m, m > (best?.1 ?? 0) { best = (r, m) }
                }
            }
            brightSpot = best?.0
        }

        private func box(_ r: CGRect) -> (Int, Int, Int, Int)? {
            guard w > 0 else { return nil }
            let x0 = max(0, Int((r.minX * CGFloat(w)).rounded())), y0 = max(0, Int((r.minY * CGFloat(h)).rounded()))
            let x1 = min(w, Int((r.maxX * CGFloat(w)).rounded())), y1 = min(h, Int((r.maxY * CGFloat(h)).rounded()))
            return x1 - x0 >= 2 && y1 - y0 >= 2 ? (x0, y0, x1, y1) : nil
        }

        private func total(_ t: [Double], _ b: (Int, Int, Int, Int)) -> Double {
            let w1 = w + 1
            return t[b.3 * w1 + b.2] - t[b.1 * w1 + b.2] - t[b.3 * w1 + b.0] + t[b.1 * w1 + b.0]
        }

        private func stats(_ r: CGRect) -> (mean: Double, sd: Double, diag: Double, edge: Double)? {
            guard let b = box(r) else { return nil }
            let n = Double((b.2 - b.0) * (b.3 - b.1))
            let m = total(sum, b) / n
            let v = max(0, total(sq, b) / n - m * m)
            return (m, v.squareRoot(), total(diag, b) / n, total(edge, b) / n)
        }

        /// Light and shadow: a real range of tones (not flat, not all hard black and white).
        func tone(_ r: CGRect) -> Double {
            guard let s = stats(r) else { return 0.5 }
            return min(1, max(0, (s.sd - 18) / 40)) * 0.8 + 0.2
        }

        /// Diagonals and leading lines: how much of the frame's edge energy runs on a slant.
        func lines(_ r: CGRect) -> Double {
            guard let s = stats(r), s.edge > 1 else { return 0.3 }
            let ratio = s.diag / s.edge
            return min(1, max(0, (ratio - 0.18) / 0.3))
        }

        /// Layers: near, middle and far look different (top, middle and bottom bands differ).
        func layers(_ r: CGRect) -> Double {
            let third = r.height / 3
            let bands = (0..<3).compactMap { stats(CGRect(x: r.minX, y: r.minY + third * CGFloat($0), width: r.width, height: third)) }
            guard bands.count == 3 else { return 0.4 }
            let means = bands.map(\.mean), edges = bands.map(\.edge)
            let spread = (means.max()! - means.min()!) / 50 + (edges.max()! - edges.min()!) / max(1, edges.max()!) * 0.5
            return min(1, spread)
        }

        /// How busy the frame is outside the subject (1 = clean).
        func clean(_ r: CGRect, subject: CGRect) -> Double {
            guard let all = stats(r) else { return 0.6 }
            let inner = subject.intersection(r)
            guard !inner.isNull, let s = stats(inner) else { return busy(all.edge) }
            let a = Double(r.area), b = Double(inner.area)
            let background = a - b > 1e-4 ? (all.edge * a - s.edge * b) / (a - b) : all.edge
            return busy(background)
        }

        func busyness(_ r: CGRect) -> Double { stats(r).map { busy($0.edge) } ?? 0.6 }

        private func busy(_ e: Double) -> Double { 1 - min(1, max(0, (e - 6) / 24)) }
    }
}
