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

    /// Shoots by itself (Auto only) once lined up and steady for a moment.
    struct Trigger {
        var steadyRate = 0.15
        var hold = 0.3
        private var since: Double?

        init() {}

        mutating func update(ready: Bool, rotationRate: Double, time: Double) -> Bool {
            guard ready, rotationRate < steadyRate else { since = nil; return false }
            if since == nil { since = time }
            return time - (since ?? time) >= hold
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
    }

    let saveBestOnly: Bool
    private(set) var shots: [Shot] = []
    private(set) var ended = false

    init(saveBestOnly: Bool) { self.saveBestOnly = saveBestOnly }

    mutating func shot(tap: Double, score: Double) { shots.append(Shot(tap: tap, score: score)) }

    /// A photo arrived (kept in the app). Returns true if it belongs to this set.
    @discardableResult
    mutating func arrived(tap: Double, id: String) -> Bool {
        guard let i = shots.firstIndex(where: { abs($0.tap - tap) < 0.0005 }) else { return false }
        shots[i].id = id
        return true
    }

    /// A shot that never arrived (capture failed): forget it so the set can finish.
    mutating func failed(tap: Double) { shots.removeAll { abs($0.tap - tap) < 0.0005 && $0.id == nil } }

    mutating func end() { ended = true }

    /// Ended and every photo is in.
    var complete: Bool { ended && shots.allSatisfy { $0.id != nil } }

    var ids: [String] { shots.compactMap(\.id) }

    var best: String? { shots.filter { $0.id != nil }.max { $0.score < $1.score }?.id }

    /// What not to save (only with "Save only the best").
    var discard: [String] { saveBestOnly ? ids.filter { $0 != best } : [] }
}
