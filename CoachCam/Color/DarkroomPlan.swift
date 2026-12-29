import CoreGraphics
import Foundation

/// One local edit: a soft area of the photo made a little brighter, darker or warmer.
struct AreaEdit: Equatable, Identifiable {
    enum Kind: String { case calmHighlights, liftSubject, liftBody, glow, deepenEdges, deepenShadows, clarity }

    var id: Int
    var kind: Kind
    /// The area, upright, 0–1 (an ellipse inside this box; for `deepenEdges`, everything outside it).
    var area: CGRect
    /// Stops (always under 0.7 either way).
    var stops: Double
    /// Warmth added inside the area (glow only).
    var warmth: Double = 0
    /// Local contrast (clarity only), 0–1.
    var clarity: Double = 0

    var label: String {
        switch kind {
        case .calmHighlights: return "− Highlights"
        case .liftSubject: return "+ Light"
        case .liftBody: return "+ Exposure"
        case .glow: return "+ Glow"
        case .deepenEdges: return "− Exposure"
        case .deepenShadows: return "− Shadows"
        case .clarity: return "+ Clarity"
        }
    }

    var inverted: Bool { kind == .deepenEdges }

    /// How strongly this edit touches point p (0–1), with a soft edge.
    func weight(at p: CGPoint) -> Double {
        let rx = max(0.001, area.width / 2), ry = max(0.001, area.height / 2)
        let dx = (p.x - area.midX) / rx, dy = (p.y - area.midY) / ry
        let d = Double((dx * dx + dy * dy).squareRoot())
        // Full inside half the radius, fading to nothing at the edge.
        let inside = d <= 0.5 ? 1 : (d >= 1 ? 0 : 1 - smooth((d - 0.5) / 0.5))
        return inverted ? 1 - inside : inside
    }

    private func smooth(_ t: Double) -> Double { t * t * (3 - 2 * t) }
}

/// What the Darkroom found in the photo.
struct DarkroomScene: Equatable {
    /// Where the light comes from (a point, maybe at the edge), 0–1.
    var light: CGPoint?
    var subject: CGRect?
    /// The main face (if any), so the lift lands on the face, not the middle of the body.
    var face: CGRect?
    /// Brightest area, if it's close to clipping.
    var hotspot: CGRect?
    /// A dark, busy band at the bottom.
    var foreground: CGRect?
    var stats: PhotoStats
}

/// Plans 3–5 local edits the way a printer works in a darkroom: calm bright spots, lift the
/// subject, a little glow toward the light, deepen the edges. Each Refresh gives a clearly
/// different plan. Then a check pulls back anything that would look fake. Pure; tested.
enum DarkroomPlan {
    static let maxStops = 0.65

    static func scene(_ grid: ColorGrid, subject: CGRect?, faces: [CGRect]) -> DarkroomScene {
        let stats = PhotoStats(grid)
        // The light: centroid of the brightest 4% of cells.
        let order = (0..<grid.count).sorted { grid.luma($0) > grid.luma($1) }
        let top = order.prefix(max(1, grid.count / 25))
        var light: CGPoint?
        var hotspot: CGRect?
        if let first = top.first, grid.luma(first) > Float(stats.meanLuma) + 0.18 {
            let pts = top.map { grid.point($0) }
            let cx = pts.map(\.x).reduce(0, +) / CGFloat(pts.count)
            let cy = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
            light = CGPoint(x: cx, y: cy)
            if grid.luma(first) > 0.9 {
                let minX = pts.map(\.x).min()!, maxX = pts.map(\.x).max()!
                let minY = pts.map(\.y).min()!, maxY = pts.map(\.y).max()!
                // Only a compact bright area (a window, the sky's brightest part), not scattered sparkle.
                if (maxX - minX) < 0.6, (maxY - minY) < 0.6 {
                    hotspot = CGRect(x: minX - 0.06, y: minY - 0.06, width: maxX - minX + 0.12, height: maxY - minY + 0.12)
                }
            }
        }
        // The subject: given (person, saliency), else the biggest face area.
        var subj = subject
        if subj == nil, let f = faces.max(by: { $0.width * $0.height < $1.width * $1.height }) {
            subj = f.insetBy(dx: -f.width * 0.8, dy: -f.height * 0.8)
        }
        // Foreground: the bottom fifth, if it's darker than the rest and has detail.
        var fg: CGRect?
        let bottomRows = grid.height / 5
        var bottom = 0.0, bn = 0
        for y in (grid.height - bottomRows)..<grid.height { for x in 0..<grid.width { bottom += Double(grid.luma(y * grid.width + x)); bn += 1 } }
        if bn > 0, bottom / Double(bn) < stats.meanLuma - 0.06 {
            fg = CGRect(x: -0.1, y: 0.78, width: 1.2, height: 0.3)
        }
        let face = faces.filter { f in subj.map { $0.intersects(f) } ?? true }
            .max(by: { $0.width * $0.height < $1.width * $1.height })
        return DarkroomScene(light: light, subject: subj, face: face, hotspot: hotspot, foreground: fg, stats: stats)
    }

    /// The styles Refresh goes through, so each one is clearly different.
    enum Style: Int, CaseIterable { case natural, glowing, moody, airy }

    static func plan(_ scene: DarkroomScene, variant: Int, grid: ColorGrid? = nil) -> [AreaEdit] {
        let style = Style.allCases[((variant % Style.allCases.count) + Style.allCases.count) % Style.allCases.count]
        let s = scene.stats
        var edits: [AreaEdit] = []
        func add(_ kind: AreaEdit.Kind, _ area: CGRect, _ stops: Double, warmth: Double = 0, clarity: Double = 0) {
            edits.append(AreaEdit(id: edits.count, kind: kind, area: area,
                                  stops: max(-maxStops, min(maxStops, stops)), warmth: warmth, clarity: clarity))
        }
        let w: (calm: Double, lift: Double, glow: Double, edges: Double, shadows: Double)
        switch style {
        case .natural: w = (1, 1, 0.6, 0.7, 0.6)
        case .glowing: w = (0.8, 0.8, 1.4, 0.5, 0)
        case .moody: w = (1.2, 0.9, 0, 1.4, 1.2)
        case .airy: w = (1, 1.3, 0.8, 0, 0)
        }
        if let hot = scene.hotspot, w.calm > 0 {
            add(.calmHighlights, hot, -0.35 * w.calm - min(0.2, s.clipped * 3))
        }
        if let face = scene.face, w.lift > 0 {
            // The face gets the light; the body a little.
            add(.liftSubject, face.insetBy(dx: -face.width * 0.8, dy: -face.height * 0.8), 0.3 * w.lift)
            if let subject = scene.subject, subject.height > face.height * 2.5 {
                add(.liftBody, subject.insetBy(dx: -subject.width * 0.1, dy: -subject.height * 0.05), 0.15 * w.lift)
            }
        } else if let subject = scene.subject, w.lift > 0 {
            add(.liftSubject, subject.insetBy(dx: -subject.width * 0.15, dy: -subject.height * 0.1), 0.32 * w.lift)
        }
        if let light = scene.light, w.glow > 0 {
            // Between the light and the middle (or the subject): where light would spill.
            let to = scene.subject.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
            let c = CGPoint(x: light.x * 0.6 + to.x * 0.4, y: light.y * 0.6 + to.y * 0.4)
            add(.glow, CGRect(x: c.x - 0.3, y: c.y - 0.3, width: 0.6, height: 0.6), 0.2 * w.glow, warmth: 0.025 * w.glow)
        }
        if w.edges > 0 {
            add(.deepenEdges, CGRect(x: -0.12, y: -0.1, width: 1.24, height: 1.2), -0.32 * w.edges)
        }
        if let fg = scene.foreground, w.shadows > 0 {
            add(.deepenShadows, fg, -0.25 * w.shadows)
        }
        if style == .moody || style == .natural, let subject = scene.subject, edits.count < 5 {
            add(.clarity, subject, 0, clarity: style == .moody ? 0.5 : 0.3)
        }
        // At least 3: a gentle lift in the middle when nothing else was found.
        if edits.count < 3 {
            add(.liftSubject, CGRect(x: 0.2, y: 0.25, width: 0.6, height: 0.5), 0.25)
        }
        if edits.count < 3 {
            add(.deepenEdges, CGRect(x: -0.1, y: -0.1, width: 1.2, height: 1.2), style == .airy ? -0.15 : -0.3)
        }
        var planned = Array(edits.prefix(5))
        for i in planned.indices { planned[i].id = i }
        if let grid { planned = pullBack(planned, grid: grid) }
        return planned
    }

    /// Simulates the edits on the small picture and pulls back anything that looks fake:
    /// crushed blacks, blown highlights, skin pushed off its colour.
    static func pullBack(_ edits: [AreaEdit], grid: ColorGrid) -> [AreaEdit] {
        var out = edits
        for _ in 0..<4 {
            let before = PhotoStats(grid)
            let after = PhotoStats(apply(out, to: grid))
            var changed = false
            if after.crushed > before.crushed + 0.02 {
                for i in out.indices where out[i].stops < 0 { out[i].stops *= 0.6 }
                changed = true
            }
            if after.clipped > before.clipped + 0.01 {
                for i in out.indices where out[i].stops > 0 { out[i].stops *= 0.6 }
                changed = true
            }
            if skinShift(out, grid: grid) > 2 {
                // Skin pushed off its colour (warmed, or bright skin blown out): pull back.
                for i in out.indices where out[i].warmth != 0 { out[i].warmth *= 0.5 }
                for i in out.indices where out[i].stops > 0 { out[i].stops *= 0.7 }
                changed = true
            }
            if !changed { break }
        }
        return out
    }

    /// The edits applied to the small picture (stops as gain, warmth on red/blue).
    static func apply(_ edits: [AreaEdit], to grid: ColorGrid) -> ColorGrid {
        var g = grid
        for i in 0..<g.count {
            let p = g.point(i)
            var gain = 1.0, warm = 0.0
            for e in edits {
                let wgt = e.weight(at: p)
                guard wgt > 0 else { continue }
                gain *= pow(2, e.stops * wgt)
                warm += e.warmth * wgt
            }
            g.r[i] = Float(min(1, Double(g.r[i]) * gain * (1 + warm)))
            g.g[i] = Float(min(1, Double(g.g[i]) * gain))
            g.b[i] = Float(min(1, Double(g.b[i]) * gain * (1 - warm)))
        }
        return g
    }

    /// Mean change of skin cells' hue, in degrees (0 if no skin).
    static func skinShift(_ edits: [AreaEdit], grid: ColorGrid) -> Double {
        let after = apply(edits, to: grid)
        var total = 0.0, n = 0
        for i in 0..<grid.count where grid.isSkin(i) {
            total += abs(hue(after, i) - hue(grid, i))
            n += 1
        }
        return n == 0 ? 0 : total / Double(n)
    }

    static func hue(_ g: ColorGrid, _ i: Int) -> Double {
        let r = Double(g.r[i]), gg = Double(g.g[i]), b = Double(g.b[i])
        let mx = max(r, gg, b), mn = min(r, gg, b)
        guard mx - mn > 0.001 else { return 0 }
        if mx == r { return 60 * ((gg - b) / (mx - mn)) }
        if mx == gg { return 60 * (2 + (b - r) / (mx - mn)) }
        return 60 * (4 + (r - gg) / (mx - mn))
    }
}

/// A hand-drawn-looking scribble filling an edit's real area (zig-zag hatching inside the
/// ellipse, a little wobble). Points are upright 0–1. Pure; tested.
enum Scribble {
    static func points(for edit: AreaEdit, seed: Int = 0) -> [CGPoint] {
        var rng = Wobble(seed: UInt64(bitPattern: Int64(edit.id * 7919 + seed * 104_729 + 17)))
        if edit.inverted {
            // Edges: a loose loop just inside the frame.
            let n = 48
            return (0...n).map { k in
                let a = Double(k) / Double(n) * 2 * .pi
                let wob = 0.012 * (rng.next() - 0.5)
                return CGPoint(x: 0.5 + (0.47 + wob) * cos(a), y: 0.5 + (0.48 + wob) * sin(a))
            }
        }
        let a = edit.area
        guard a.width > 0.01, a.height > 0.01 else { return [] }
        // Zig-zag hatching over the core of the ellipse (within 0.6 of its radius, where the
        // edit is at full strength), kept on screen.
        let rows = max(3, min(7, Int(a.height / 0.05)))
        let rx = Double(a.width / 2), ry = Double(a.height / 2)
        var pts: [CGPoint] = []
        for k in 0..<rows {
            let v = -0.55 + 1.1 * (Double(k) + 0.5) / Double(rows)
            let u = max(0.12, (max(0, 0.36 - v * v)).squareRoot())
            let y = Double(a.midY) + v * ry + 0.01 * (rng.next() - 0.5)
            let left = Double(a.midX) - u * rx, right = Double(a.midX) + u * rx
            let row = k % 2 == 0 ? [left, right] : [right, left]
            for x in row {
                let jx = 0.01 * (rng.next() - 0.5)
                pts.append(CGPoint(x: min(0.99, max(0.01, x + jx)), y: min(0.99, max(0.01, y))))
            }
        }
        return pts
    }
}

/// Small repeatable random numbers for the scribbles' wobble.
private struct Wobble {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(UInt64(1) << 53)
    }
}
