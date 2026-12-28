import CoreGraphics

/// Turns "what the shot is about" (one or more subject boxes) into the photo you get:
/// a 4:5 portrait frame with breathing room, placed so it cuts nothing in half.
///
/// All rects are in the coordinates of the current camera view: 0–1, top-left origin. The
/// view is 3:4 (portrait), so 1 unit of x is 0.75 of 1 unit of y in real pixels.
///
/// - The subject fills about 70% of the frame's height (at most 80% of its width).
/// - People get headroom: the top of the person sits 12% below the top of the frame.
/// - The frame can be much smaller than the view: the camera zooms in with its real lenses
///   as you line up, so a distant sign or pole still makes a sharp photo.
/// - A big subject never means "the whole photo": the frame grows to the largest 4:5 frame
///   that fits (build 31 returned the full photo for any subject over ~59% of the height).
/// - Clean edges: it tries a few sizes and positions and keeps the one that cuts the fewest
///   other things in half and lets the fewest distractions in. `penalty` says how clean the
///   best one is (0 = clean).
///
/// Pure logic, covered by unit tests.
enum FrameComposer {
    struct Result: Equatable {
        /// What gets saved. nil only for "the whole scene".
        var rect: CGRect?
        /// The subject is so small that even the longest lens can't fill the frame: "Step closer".
        var tooSmall: Bool
        /// How much the frame cuts or lets in other things (0 = clean).
        var penalty: CGFloat = 0

        var isClean: Bool { penalty < FrameComposer.cleanBelow }
    }

    /// Something else in the picture the frame should avoid cutting.
    struct Obstacle: Equatable {
        var box: CGRect
        /// How much cutting it matters: a person 1, an animal 0.8, an object 0.5.
        var weight: CGFloat
    }

    struct Config {
        /// View width ÷ height (portrait 3:4).
        var photoAspect: CGFloat = 3.0 / 4.0
        /// Frame width ÷ height (portrait 4:5).
        var frameAspect: CGFloat = 4.0 / 5.0
        var heightFill: CGFloat = 0.70
        var widthFill: CGFloat = 0.80
        /// Other fills tried when the first one isn't clean (tighter or looser).
        var otherFills: [CGFloat] = [0.78, 0.62, 0.86]
        var headroom: CGFloat = 0.12
        /// Smallest frame, as a fraction of the view's height (smaller needs too much zoom).
        var minHeight: CGFloat = 0.04
        /// Penalty for each other thing cut in half (× its weight)…
        var cutPenalty: CGFloat = 0.5
        /// …and for each one fully inside the frame (a distraction).
        var insidePenalty: CGFloat = 0.12
    }

    static let cleanBelow: CGFloat = 0.25

    static func compose(_ focus: CGRect, isPerson: Bool, avoid: [Obstacle] = [],
                        config: Config = Config()) -> Result {
        let W = config.photoAspect
        let view = CGRect(x: 0, y: 0, width: W, height: 1)
        // Real proportions: the view is W × 1.
        let f = CGRect(x: focus.minX * W, y: focus.minY, width: focus.width * W, height: focus.height)
        let visibleFocus = f.intersection(view)
        guard !visibleFocus.isNull, visibleFocus.width > 0, visibleFocus.height > 0 else {
            return Result(rect: nil, tooSmall: false)
        }
        let obstacles = avoid.map { Obstacle(box: CGRect(x: $0.box.minX * W, y: $0.box.minY, width: $0.box.width * W,
                                                         height: $0.box.height), weight: $0.weight) }
        let maxH = min(1, W / config.frameAspect)

        var best: (rect: CGRect, cost: CGFloat, penalty: CGFloat)?
        for (index, fill) in ([config.heightFill] + config.otherFills).enumerated() {
            let widthFill = config.widthFill * fill / config.heightFill
            let needH = max(f.height / fill, (f.width / widthFill) / config.frameAspect)
            let h = min(max(needH, config.minHeight), maxH)
            let w = h * config.frameAspect
            for rect in placements(f, w: w, h: h, isPerson: isPerson, headroom: config.headroom, view: view) {
                let penalty = cost(rect, visibleFocus: visibleFocus, obstacles: obstacles, config: config)
                // Prefer the usual fill and a centred subject when everything else is equal.
                let shift = abs(rect.midX - f.midX) / max(w, 0.01)
                let cost = penalty + CGFloat(index) * 0.03 + shift * 0.05
                if best == nil || cost < best!.cost - 1e-6 { best = (rect, cost, penalty) }
            }
        }
        guard let pick = best else { return Result(rect: nil, tooSmall: false) }
        let r = pick.rect
        let tooSmall = max(f.height / config.heightFill, f.width / config.widthFill / config.frameAspect) < config.minHeight
        return Result(rect: CGRect(x: r.minX / W, y: r.minY, width: r.width / W, height: r.height),
                      tooSmall: tooSmall, penalty: pick.penalty)
    }

    /// How unclean a frame is (view coordinates): cuts and distractions. nil frame = 0.
    static func penalty(of frame: CGRect?, focus: CGRect, avoid: [Obstacle], config: Config = Config()) -> CGFloat {
        guard let frame else { return 0 }
        let W = config.photoAspect
        func real(_ r: CGRect) -> CGRect { CGRect(x: r.minX * W, y: r.minY, width: r.width * W, height: r.height) }
        let view = CGRect(x: 0, y: 0, width: W, height: 1)
        return cost(real(frame), visibleFocus: real(focus).intersection(view),
                    obstacles: avoid.map { Obstacle(box: real($0.box), weight: $0.weight) }, config: config)
    }

    private static func cost(_ rect: CGRect, visibleFocus: CGRect, obstacles: [Obstacle], config: Config) -> CGFloat {
        // The frame must hold the visible part of the subject (all of it when it fits).
        let holds = visibleFocus.isNull || rect.insetBy(dx: -0.002, dy: -0.002).contains(visibleFocus)
        var penalty: CGFloat = holds ? 0 : 0.6
        for o in obstacles {
            let inside = o.box.fractionInside(rect)
            if inside > 0.95 { penalty += config.insidePenalty * o.weight }
            else if inside > 0.04 { penalty += config.cutPenalty * o.weight * min(1, inside / 0.2) }
        }
        return penalty
    }

    /// Where a w × h frame can sit around the subject: centred, or pushed to either side or
    /// end, always inside the view.
    private static func placements(_ f: CGRect, w: CGFloat, h: CGFloat, isPerson: Bool, headroom: CGFloat,
                                   view: CGRect) -> [CGRect] {
        let margin = 0.06 * w
        let xs = [f.midX - w / 2, f.minX - margin, f.maxX + margin - w]
        let marginY = 0.06 * h
        let ys = isPerson
            ? [f.minY - headroom * h, f.minY - 0.06 * h]
            : [f.midY - h / 2, f.minY - marginY, f.maxY + marginY - h]
        var out: [CGRect] = []
        for y in ys {
            for x in xs {
                let cx = min(max(x, view.minX), view.maxX - w)
                let cy = min(max(y, view.minY), view.maxY - h)
                let rect = CGRect(x: cx, y: cy, width: w, height: h)
                if !out.contains(where: { abs($0.minX - rect.minX) < 1e-4 && abs($0.minY - rect.minY) < 1e-4 }) {
                    out.append(rect)
                }
            }
        }
        return out
    }

    /// The crop in pixels for an upright image of `size`.
    static func pixelRect(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: (rect.minX * size.width).rounded(), y: (rect.minY * size.height).rounded(),
               width: (rect.width * size.width).rounded(), height: (rect.height * size.height).rounded())
            .intersection(CGRect(origin: .zero, size: size))
    }
}
