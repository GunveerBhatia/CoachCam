import CoreGraphics
import Foundation

/// What a place in the scene looks like: a small brightness pattern (12 × 16 cells, zero mean,
/// unit spread, so a change in exposure doesn't matter). Taken over the target plus some
/// context around it, because a 4× or 8× target seen from the wide view is only a few pixels.
///
/// Pure; covered by unit tests, including real panning video.
struct PlaceTemplate {
    static let columns = 12
    static let rows = 16

    /// Normalised cells; nil = that cell was off the picture.
    let cells: [Float?]
    /// The template covers the target scaled by this much about its centre (≥ 1).
    let scale: CGFloat
    /// false = too flat to match (plain wall, sky): only the gyro can hold it.
    let textured: Bool

    /// The area the template covers for a target at `target`.
    static func context(of target: CGRect, scale: CGFloat) -> CGRect {
        target.insetBy(dx: -target.width * (scale - 1) / 2, dy: -target.height * (scale - 1) / 2)
    }

    /// The template for `target` in `image`. The context is at least `minContext` of the view
    /// wide. nil if too little of it is on the picture.
    static func make(image: LumaImage, target: CGRect, minContext: CGFloat = 0.3) -> PlaceTemplate? {
        guard target.width > 0, target.height > 0 else { return nil }
        let scale = max(1, minContext / target.width)
        let raw = image.cells(context(of: target, scale: scale), columns: columns, rows: rows)
        let valid = raw.compactMap { $0 }
        guard Double(valid.count) >= Double(raw.count) * 0.5 else { return nil }
        let (mean, spread) = stats(valid)
        return PlaceTemplate(cells: raw.map { $0.map { ($0 - mean) / max(spread, 1) } },
                             scale: scale, textured: spread >= 4)
    }

    static func stats(_ v: [Float]) -> (mean: Float, spread: Float) {
        guard !v.isEmpty else { return (0, 0) }
        let mean = v.reduce(0, +) / Float(v.count)
        let variance = v.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(v.count)
        return (mean, variance.squareRoot())
    }
}

/// Finds a place again: searches around where the gyro says it should be for the spot that
/// looks most like its template (normalised cross-correlation).
enum SceneMatcher {
    struct Match: Equatable {
        /// Where the target is now (view coordinates).
        var target: CGRect
        /// Similarity, −1…1. Trusted from `trusted` up.
        var score: Double
        /// Share of the template that was on the picture.
        var coverage: Double
        /// Another, different spot looked almost as good (repeating pattern): don't trust it.
        var ambiguous: Bool
    }

    static let trusted = 0.6

    /// Similarity of a template and the cells seen now, over the cells both have.
    static func similarity(_ template: [Float?], _ seen: [Float?]) -> (score: Double, coverage: Double) {
        var a: [Float] = [], b: [Float] = []
        a.reserveCapacity(template.count); b.reserveCapacity(template.count)
        for (t, s) in zip(template, seen) {
            if let t, let s { a.append(t); b.append(s) }
        }
        let coverage = Double(a.count) / Double(max(1, template.count))
        guard a.count >= 8 else { return (0, coverage) }
        let (ma, sa) = PlaceTemplate.stats(a)
        let (mb, sb) = PlaceTemplate.stats(b)
        guard sa > 1e-3, sb > 0.5 else { return (0, coverage) }
        var dot: Float = 0
        for i in 0..<a.count { dot += (a[i] - ma) * (b[i] - mb) }
        return (Double(dot / (Float(a.count) * sa * sb)), coverage)
    }

    /// Searches `radius` (view units) around `predicted` for the best match.
    static func find(_ template: PlaceTemplate, in image: LumaImage, near predicted: CGRect,
                     radius: CGFloat) -> Match? {
        let context = PlaceTemplate.context(of: predicted, scale: template.scale)
        let cell = context.width / CGFloat(PlaceTemplate.columns)
        // Coarse: half a cell (never finer than a pixel), at most 10 steps each way.
        let pixel = 1 / CGFloat(image.width)
        var step = max(pixel, cell / 2)
        let reach = max(1, min(10, Int((radius / step).rounded(.up))))
        if CGFloat(reach) * step < radius { step = radius / CGFloat(reach) }

        func score(_ dx: CGFloat, _ dy: CGFloat) -> (Double, Double) {
            let seen = image.cells(context.offsetBy(dx: dx, dy: dy), columns: PlaceTemplate.columns, rows: PlaceTemplate.rows)
            return similarity(template.cells, seen)
        }

        var results: [(dx: CGFloat, dy: CGFloat, s: Double, c: Double)] = []
        for j in -reach...reach {
            for i in -reach...reach {
                let dx = CGFloat(i) * step, dy = CGFloat(j) * step
                let (s, c) = score(dx, dy)
                if c >= 0.4 { results.append((dx, dy, s, c)) }
            }
        }
        guard let top = results.max(by: { $0.s < $1.s }) else { return nil }
        // A flat peak (soft or low-detail picture): many spots score almost the same. Of
        // those, take the one nearest where it was expected, so it doesn't wander.
        let tie = 0.003
        var best = results.filter { $0.s >= top.s - tie }
            .min(by: { $0.dx * $0.dx + $0.dy * $0.dy < $1.dx * $1.dx + $1.dy * $1.dy }) ?? top
        // A clearly different spot (more than 1.5 cells away) almost as good = ambiguous.
        let apart = cell * 1.5
        let rival = results.filter { abs($0.dx - best.dx) > apart || abs($0.dy - best.dy) > apart }.map(\.s).max() ?? -1
        // Fine: a third of a step around it; the middle of the spots scoring (almost) the
        // best, so a flat peak gives its centre.
        let fine = step / 3
        var near: [(dx: CGFloat, dy: CGFloat, s: Double, c: Double)] = [best]
        for j in -2...2 {
            for i in -2...2 where i != 0 || j != 0 {
                let dx = best.dx + CGFloat(i) * fine, dy = best.dy + CGFloat(j) * fine
                let (s, c) = score(dx, dy)
                if c >= 0.4 { near.append((dx, dy, s, c)) }
            }
        }
        if let peak = near.max(by: { $0.s < $1.s }) {
            let flat = near.filter { $0.s >= peak.s - tie }
            let n = CGFloat(flat.count)
            best = (flat.map(\.dx).reduce(0, +) / n, flat.map(\.dy).reduce(0, +) / n, peak.s, peak.c)
        }
        return Match(target: predicted.offsetBy(dx: best.dx, dy: best.dy), score: best.s, coverage: best.c,
                     ambiguous: rival > best.s - 0.04 && best.s < 0.9)
    }
}
