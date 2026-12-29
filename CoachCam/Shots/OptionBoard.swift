import CoreGraphics
import Foundation

/// The frames on offer, kept steady: a frame that's still good keeps its id and its place
/// (it doesn't jump by a few pixels each time it's re-scored), and the best only changes when
/// something is clearly better (hysteresis). Pure; tested.
struct OptionBoard {
    /// A new best must beat the current one by this much.
    var switchMargin = 0.12

    private(set) var options: [ShotOption] = []
    private var nextID = 1

    /// Offers freshly scored options (best first). Returns true if what's shown changed
    /// (ids or order).
    @discardableResult
    mutating func offer(_ fresh: [ShotOption]) -> Bool {
        let before = options.map(\.id)
        var merged: [ShotOption] = []
        for var o in fresh {
            if let old = options.first(where: { candidate in
                matches(candidate, o) && !merged.contains(where: { $0.id == candidate.id })
            }) {
                o.id = old.id
                o.rect = old.rect      // Stays pinned to its place.
            } else {
                o.id = nextID
                nextID += 1
            }
            merged.append(o)
        }
        // Keep the current best first unless the new best is clearly better.
        if let currentBest = options.first, let kept = merged.firstIndex(where: { $0.id == currentBest.id }), kept != 0 {
            if merged[0].score < merged[kept].score * (1 + switchMargin) {
                let k = merged.remove(at: kept)
                merged.insert(k, at: 0)
            }
        }
        options = merged
        return options.map(\.id) != before
    }

    /// The tracker moved the options (the phone moved).
    /// `smoothing` (0–1) glides each frame toward where the tracker puts it, so hand shake
    /// doesn't make it jitter (1 = jump straight there).
    mutating func move(_ rects: [Int: CGRect], smoothing: CGFloat = 1) {
        let k = min(max(smoothing, 0.01), 1)
        for i in options.indices {
            guard let r = rects[options[i].id] else { continue }
            let o = options[i].rect
            options[i].rect = CGRect(x: o.minX + (r.minX - o.minX) * k, y: o.minY + (r.minY - o.minY) * k,
                                     width: o.width + (r.width - o.width) * k, height: o.height + (r.height - o.height) * k)
        }
    }

    /// Puts this option first (a picker chose it, or you tapped its dot).
    mutating func promote(id: Int) {
        guard let i = options.firstIndex(where: { $0.id == id }), i != 0 else { return }
        let o = options.remove(at: i)
        options.insert(o, at: 0)
    }

    mutating func clear() { options = [] }

    private func matches(_ old: ShotOption, _ new: ShotOption) -> Bool {
        abs(old.lens - new.lens) < 0.01 && old.rect.iou(new.rect) > 0.5
    }
}
