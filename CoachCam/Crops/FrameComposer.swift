import CoreGraphics

/// Turns "what the shot is about" (one or more subject boxes) into the photo you get:
/// a 4:5 portrait frame with breathing room around the subject.
///
/// All rects are upright photo coordinates, 0–1, top-left origin. The full photo is 3:4
/// (portrait), so 1 unit of x is 0.75 of 1 unit of y in real pixels.
///
/// - The subject fills about 70% of the frame's height (and at most 80% of its width).
/// - People get headroom: the top of the person sits 12% below the top of the frame.
/// - If the subject already needs most of the photo, there is no crop: you get the full photo
///   (`rect == nil`).
/// - Never crops smaller than `minLinear` of the photo's height (quality). If the subject is
///   smaller than that, the frame stays at that size and `tooSmall` asks you to move closer.
///
/// Pure logic, covered by unit tests.
enum FrameComposer {
    struct Result: Equatable {
        /// What gets saved. nil = the full photo.
        var rect: CGRect?
        /// The subject is too small to frame well without losing quality: "Move closer".
        var tooSmall: Bool
    }

    struct Config {
        /// Full photo width ÷ height (portrait 3:4).
        var photoAspect: CGFloat = 3.0 / 4.0
        /// Frame width ÷ height (portrait 4:5).
        var frameAspect: CGFloat = 4.0 / 5.0
        var heightFill: CGFloat = 0.70
        var widthFill: CGFloat = 0.80
        var headroom: CGFloat = 0.12
        /// Smallest frame, as a fraction of the photo's height (0.55 ≈ 30% of the pixels).
        var minLinear: CGFloat = 0.55
        /// If the frame would need this much of the largest possible frame, use the full photo.
        var fullAbove: CGFloat = 0.90
    }

    static func compose(_ focus: CGRect, isPerson: Bool, config: Config = Config()) -> Result {
        let W = config.photoAspect, H: CGFloat = 1
        // Subject in real proportions (units where the photo is W × 1).
        let fx = focus.minX * W, fw = focus.width * W
        let fy = focus.minY, fh = focus.height

        let maxH = min(H, W / config.frameAspect)
        let needH = max(fh / config.heightFill, (fw / config.widthFill) / config.frameAspect)
        if needH >= config.fullAbove * maxH { return Result(rect: nil, tooSmall: false) }

        let tooSmall = needH < config.minLinear
        let h = min(max(needH, config.minLinear), maxH)
        let w = h * config.frameAspect

        var x = fx + fw / 2 - w / 2
        var y = isPerson ? fy - config.headroom * h : fy + fh / 2 - h / 2
        x = min(max(x, 0), W - w)
        y = min(max(y, 0), H - h)
        return Result(rect: CGRect(x: x / W, y: y / H, width: w / W, height: h / H), tooSmall: tooSmall)
    }

    /// The crop in pixels for an upright image of `size`.
    static func pixelRect(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: (rect.minX * size.width).rounded(), y: (rect.minY * size.height).rounded(),
               width: (rect.width * size.width).rounded(), height: (rect.height * size.height).rounded())
            .intersection(CGRect(origin: .zero, size: size))
    }
}
