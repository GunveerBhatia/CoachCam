import CoreGraphics
import Foundation

/// Auto: one press takes a set of 3–4 truly different shots of the place: the whole place,
/// the subject, a detail, the light (fewer when there's less to see). You only move the phone;
/// it guides you to each, zooms, shoots when lined up and steady, zooms back out and points to
/// the next. Press again to stop. Pure; tested.
enum AutoSweep {
    /// The shots in the order they're taken: wide, subject, detail, light; best of each kind.
    static func plan(_ options: [ShotOption], max count: Int = 4) -> [ShotOption] {
        let order: [ShotOption.Kind] = [.wide, .subject, .detail, .light]
        var picked: [ShotOption] = []
        for kind in order {
            if let best = options.filter({ $0.kind == kind }).max(by: { $0.score < $1.score }) { picked.append(best) }
        }
        // A second subject when there are fewer than 3 shots (two people, a person and a sign).
        if picked.count < 3 {
            let more = options.filter { o in !picked.contains { $0.id == o.id } && o.kind == .subject }
                .sorted { $0.score > $1.score }
            picked.append(contentsOf: more.prefix(3 - picked.count))
            picked.sort { order.firstIndex(of: $0.kind)! < order.firstIndex(of: $1.kind)! }
        }
        return Array(picked.prefix(count))
    }

    /// What the tip line says for shot `index` of `count`.
    static func words(for o: ShotOption, index: Int, count: Int) -> String {
        let what: String
        switch o.kind {
        case .wide: what = "the whole place"
        case .subject: what = o.subjectKind == .person ? "the person" : "the subject"
        case .detail: what = "the detail"
        case .light: what = "the best light"
        }
        if count == 1 { return "Now \(what)" }
        if index == 0 { return "First, \(what)" }
        if index == count - 1 { return "Last, \(what)" }
        return "Now \(what)"
    }

    /// Shoots by itself (Auto only) once lined up and steady for a moment (0.15 s: the gyro
    /// limit already proves it's still; a longer wait only felt like "hold still" for ages).
    struct Trigger {
        var steadyRate = 0.15
        var hold = 0.15
        private var since: Double?

        init() {}

        /// `subjectOK`: the person isn't moving fast and their eyes aren't closed. It waits for
        /// that up to `waitForSubject` more, then shoots anyway (a set never hangs).
        var waitForSubject = 0.7

        mutating func update(ready: Bool, rotationRate: Double, subjectOK: Bool = true, time: Double) -> Bool {
            guard ready, rotationRate < steadyRate else { since = nil; return false }
            if since == nil { since = time }
            let held = time - (since ?? time)
            return held >= hold && (subjectOK || held >= hold + waitForSubject)
        }

        mutating func reset() { since = nil }
    }
}

/// The photos of one Auto set, so they stay together and, with "Save only the best", only the
/// best one goes to Photos. Pure; tested.
struct AutoSet {
    struct Shot: Equatable {
        var tap: Double
        var score: Double
        var id: String?
        /// How sharp the photo really is (measured after the shot), if known.
        var sharpness: Double?
    }

    let saveBestOnly: Bool
    /// Keeps the set's photos together in the library.
    let groupID = UUID().uuidString
    private(set) var shots: [Shot] = []
    private(set) var ended = false

    init(saveBestOnly: Bool) { self.saveBestOnly = saveBestOnly }

    mutating func shot(tap: Double, score: Double) { shots.append(Shot(tap: tap, score: score)) }

    /// A photo arrived (kept in the app). Returns true if it belongs to this set.
    @discardableResult
    mutating func arrived(tap: Double, id: String, sharpness: Double? = nil) -> Bool {
        guard let i = shots.firstIndex(where: { abs($0.tap - tap) < 0.0005 }) else { return false }
        shots[i].id = id
        shots[i].sharpness = sharpness
        return true
    }

    /// A shot that never arrived (capture failed): forget it so the set can finish.
    mutating func failed(tap: Double) { shots.removeAll { abs($0.tap - tap) < 0.0005 && $0.id == nil } }

    mutating func end() { ended = true }

    /// Ended and every photo is in.
    var complete: Bool { ended && shots.allSatisfy { $0.id != nil } }

    var ids: [String] { shots.compactMap(\.id) }

    /// The best photo: the frame's score times how sharp the photo really came out (relative
    /// to the sharpest of the set), so a blurred shot doesn't win.
    var best: String? {
        let arrived = shots.filter { $0.id != nil }
        let sharpest = arrived.compactMap(\.sharpness).max() ?? 0
        func value(_ s: Shot) -> Double {
            guard sharpest > 0, let sh = s.sharpness else { return s.score }
            return s.score * (0.4 + 0.6 * sh / sharpest)
        }
        return arrived.max { value($0) < value($1) }?.id
    }

    /// What not to save (only with "Save only the best").
    var discard: [String] { saveBestOnly ? ids.filter { $0 != best } : [] }
}

/// How sharp a photo is: mean absolute Laplacian of a small grey copy (higher = sharper).
/// Only compared within one set, so the scale doesn't matter.
enum Sharpness {
    static func measure(_ image: CGImage, width: Int = 192, height: Int = 256) -> Double? {
        var px = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var total = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let lap = 4 * Int(px[i]) - Int(px[i - 1]) - Int(px[i + 1]) - Int(px[i - width]) - Int(px[i + width])
                total += Double(abs(lap))
            }
        }
        return total / Double((width - 2) * (height - 2))
    }
}
