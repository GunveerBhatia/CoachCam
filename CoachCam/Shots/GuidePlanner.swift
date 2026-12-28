import CoreGraphics

/// After you pick a shot: where to zoom, which one cue to show, and when it's lined up.
///
/// Everything is in the current camera view (0–1, top-left origin); `zoom` is display zoom
/// (0.5, 1, 2…).
///
/// Zoom
/// - Aims to make the target frame fill `fill` of the view, so the photo needs little cropping.
/// - Never zooms so far that the target would leave the view (`margin` from every edge): as you
///   centre it, it zooms further. If the target slips off the view, it zooms back out.
/// - At most `zoomInRate` (doublings per second) in, faster out.
/// - Lens changes: crossing a point where the camera swaps lenses can jump a little. It waits
///   for a moment when you're turning the phone (the jump hides in the motion), or crosses
///   after `holdAtSwitch` seconds if you're holding still.
/// - Never below the zoom you picked at, never above `maxZoom`.
///
/// Cues (only what it can measure): left, right, up, down, closer (the longest lens isn't
/// enough), back (the target is bigger than the view). One at a time. Words only after you've
/// made no progress for `wordsAfter` seconds.
///
/// Lock: the target's centre within `lockOffset` of the view's centre and the frame full
/// enough. It stays locked until you drift past `unlockOffset` (so a little hand shake never
/// loses it).
///
/// Pure logic, covered by unit tests.
struct GuidePlanner {
    enum Cue: String {
        case left, right, up, down, closer, back

        var words: String {
            switch self {
            case .left: return "Turn left"
            case .right: return "Turn right"
            case .up: return "Tilt up"
            case .down: return "Tilt down"
            case .closer: return "Step closer"
            case .back: return "Step back"
            }
        }
    }

    struct Config {
        /// 0.86 leaves room at the edges for hand shake at long zoom.
        var fill: CGFloat = 0.86
        /// The frame must be at least this full to lock (unless the zoom is at its limit).
        var lockFill: CGFloat = 0.7
        var margin: CGFloat = 0.04
        var lockOffset: CGFloat = 0.06
        var unlockOffset: CGFloat = 0.11
        var zoomInRate: CGFloat = 1.6
        var zoomOutRate: CGFloat = 2.0
        var holdAtSwitch = 0.4
        /// Turning faster than this (rad/s) hides a lens change.
        var movingRate = 0.35
        var wordsAfter = 2.0
        /// Getting this much closer counts as progress.
        var progress: CGFloat = 0.85
    }

    struct Input {
        var time: Double
        /// The target frame, where it is in the view now.
        var frame: CGRect
        var zoom: CGFloat
        var floorZoom: CGFloat
        var maxZoom: CGFloat
        /// Display zooms where the camera swaps lenses.
        var lensSwitches: [CGFloat] = []
        var rotationRate: Double = 0
        /// The subject is being tracked (not unsure or lost).
        var tracking = true
        /// Unsure for a second or more. A brief wobble (unsure, not lost) keeps the lock and the
        /// zoom where they are; only a loss releases the lock and zooms out to look again.
        var lost = false
    }

    struct Output: Equatable {
        var zoom: CGFloat
        var cue: Cue?
        var showWords: Bool
        var locked: Bool
        /// Just locked on this update (haptic + sound).
        var justLocked: Bool
        /// The whole target is on screen (an early shot can save that framing).
        var wholeTargetInView: Bool
    }

    var config = Config()
    private(set) var locked = false
    private var lastTime: Double?
    private var lastCue: Cue?
    private var bestDistance: CGFloat = .greatestFiniteMagnitude
    private var progressTime: Double = 0
    private var beyondSwitchSince: Double?

    init(config: Config = Config()) {
        self.config = config
    }

    mutating func update(_ input: Input) -> Output {
        let f = input.frame
        let dt = CGFloat(min(0.25, max(0, input.time - (lastTime ?? input.time))))
        lastTime = input.time

        // Where the target is relative to the centre, in real proportions (x units are 0.75 of y).
        let dx = f.midX - 0.5, dy = f.midY - 0.5
        let distance = hypot(dx * 0.75, dy)
        let size = max(f.width, f.height)
        let whole = Self.whole(f)

        // MARK: Zoom
        var target = input.zoom * config.fill / max(size, 0.01)
        target = min(target, input.zoom * fitFactor(f))
        target = min(max(target, input.floorZoom), input.maxZoom)
        // Once lined up, hold the zoom (a photo mid-zoom would be framed off); zooming out to
        // keep it on screen is still allowed.
        if locked { target = min(target, input.zoom) }
        if input.lost { target = max(input.floorZoom, input.zoom / 1.3) }        // Lost: widen the view to find it.
        else if !input.tracking { target = input.zoom }                         // Unsure: hold still.
        var next = input.zoom
        if target > input.zoom {
            next = min(target, input.zoom * pow(2, config.zoomInRate * dt))
            // Hold just short of a lens change until it can hide in your motion.
            if let s = input.lensSwitches.first(where: { $0 > input.zoom * 1.001 && $0 <= next }) {
                let since = beyondSwitchSince ?? input.time
                beyondSwitchSince = since
                let moving = input.rotationRate > config.movingRate
                if !moving, input.time - since < config.holdAtSwitch { next = s * 0.995 }
            } else if !input.lensSwitches.contains(where: { $0 > input.zoom * 1.001 && $0 <= target }) {
                beyondSwitchSince = nil
            }
        } else if target < input.zoom {
            next = max(target, input.zoom / pow(2, config.zoomOutRate * dt))
            beyondSwitchSince = nil
        }
        next = min(max(next, input.floorZoom), input.maxZoom)

        // MARK: Lock
        let atLimit = input.zoom >= input.maxZoom * 0.98
        let fullEnough = size >= config.lockFill || atLimit
        let centred = abs(dx) <= config.lockOffset && abs(dy) <= config.lockOffset
        let stillClose = abs(dx) <= config.unlockOffset && abs(dy) <= config.unlockOffset
        let wasLocked = locked
        if locked {
            if input.lost || !stillClose || !Self.nearlyWhole(f) { locked = false }
        } else if input.tracking, centred, fullEnough, whole {
            locked = true
        }

        // MARK: Cue
        var cue: Cue?
        if input.tracking && !locked {
            if f.width > 1.001 || f.height > 1.001, input.zoom <= input.floorZoom * 1.01 {
                cue = .back
            } else if !centred {
                if abs(dx) * 0.75 >= abs(dy) { cue = dx > 0 ? .right : .left } else { cue = dy > 0 ? .down : .up }
            } else if atLimit, size < config.lockFill {
                cue = .closer
            }
        }
        if cue != lastCue {
            lastCue = cue
            bestDistance = distance
            progressTime = input.time
        } else if distance < bestDistance * config.progress {
            bestDistance = distance
            progressTime = input.time
        }
        let words = cue != nil && input.time - progressTime >= config.wordsAfter

        return Output(zoom: next, cue: cue, showWords: words, locked: locked,
                      justLocked: locked && !wasLocked, wholeTargetInView: whole)
    }

    mutating func reset() {
        locked = false
        lastTime = nil
        lastCue = nil
        bestDistance = .greatestFiniteMagnitude
        beyondSwitchSince = nil
    }

    /// The whole frame is inside the view (a hair of tolerance).
    static func whole(_ f: CGRect) -> Bool {
        f.minX >= -0.005 && f.minY >= -0.005 && f.maxX <= 1.005 && f.maxY <= 1.005
    }

    /// Overhangs the view by at most `slack` of its own size on any side (hand shake while
    /// locked; the photo slides it back inside, see `inside`).
    static func nearlyWhole(_ f: CGRect, slack: CGFloat = 0.08) -> Bool {
        let sx = f.width * slack, sy = f.height * slack
        return f.minX >= -sx && f.minY >= -sy && f.maxX <= 1 + sx && f.maxY <= 1 + sy
    }

    /// The frame slid back inside the view (same size, if it fits). Used for the photo when
    /// the frame only just overhangs: you get the framing you lined up, a hair shifted.
    static func inside(_ f: CGRect) -> CGRect {
        let w = min(f.width, 1), h = min(f.height, 1)
        let x = min(max(f.minX, 0), 1 - w), y = min(max(f.minY, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// How much more zoom keeps the frame `margin` inside every edge (below 1 = zoom out).
    func fitFactor(_ f: CGRect) -> CGFloat {
        let half = 0.5 - config.margin
        var k = CGFloat.greatestFiniteMagnitude
        if f.minX < 0.5 { k = min(k, half / max(0.5 - f.minX, 1e-4)) }
        if f.maxX > 0.5 { k = min(k, half / max(f.maxX - 0.5, 1e-4)) }
        if f.minY < 0.5 { k = min(k, half / max(0.5 - f.minY, 1e-4)) }
        if f.maxY > 0.5 { k = min(k, half / max(f.maxY - 0.5, 1e-4)) }
        return k
    }
}

/// Smooths a moving value without lag when it moves fast and without jitter when it's still
/// (the "1€ filter", Casiez et al. 2012). Pure; tested.
struct OneEuroFilter {
    var minCutoff: Double = 1.0
    var beta: Double = 0.02
    var derivativeCutoff: Double = 1.0
    private var value: Double?
    private var derivative: Double = 0
    private var lastTime: Double?

    init(minCutoff: Double = 1.0, beta: Double = 0.02) {
        self.minCutoff = minCutoff
        self.beta = beta
    }

    mutating func filter(_ x: Double, time: Double) -> Double {
        guard let previous = value, let t0 = lastTime, time > t0 else {
            value = x
            lastTime = time
            return x
        }
        let dt = time - t0
        lastTime = time
        let dx = (x - previous) / dt
        derivative += alpha(derivativeCutoff, dt) * (dx - derivative)
        let cutoff = minCutoff + beta * abs(derivative)
        let next = previous + alpha(cutoff, dt) * (x - previous)
        value = next
        return next
    }

    mutating func reset() {
        value = nil
        lastTime = nil
        derivative = 0
    }

    /// Moves the filter's memory along with a known change (e.g. a zoom), so it doesn't lag.
    mutating func transform(scale: Double, _ f: (Double) -> Double) {
        guard let v = value else { return }
        value = f(v)
        derivative *= scale
    }

    private func alpha(_ cutoff: Double, _ dt: Double) -> Double {
        let tau = 1 / (2 * .pi * cutoff)
        return 1 / (1 + tau / dt)
    }
}

/// A rect smoothed with four 1€ filters (centre and size, in view units). When the camera
/// zooms, the filters' memory is zoomed too, so the frame neither lags nor jumps on a zoom.
struct SmoothedRect {
    private var filters = [OneEuroFilter](repeating: OneEuroFilter(minCutoff: 1.2, beta: 4), count: 4)

    mutating func filter(_ r: CGRect, time: Double) -> CGRect {
        let x = filters[0].filter(Double(r.midX), time: time)
        let y = filters[1].filter(Double(r.midY), time: time)
        let w = filters[2].filter(Double(r.width), time: time)
        let h = filters[3].filter(Double(r.height), time: time)
        return CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
    }

    /// The camera zoomed by `factor` about the centre of the view.
    mutating func zoom(by factor: CGFloat) {
        let k = Double(factor)
        filters[0].transform(scale: k) { 0.5 + ($0 - 0.5) * k }
        filters[1].transform(scale: k) { 0.5 + ($0 - 0.5) * k }
        filters[2].transform(scale: k) { $0 * k }
        filters[3].transform(scale: k) { $0 * k }
    }

    /// The phone turned: everything shifted by (dx, dy).
    mutating func shift(dx: CGFloat, dy: CGFloat) {
        filters[0].transform(scale: 1) { $0 + Double(dx) }
        filters[1].transform(scale: 1) { $0 + Double(dy) }
    }

    mutating func reset() {
        for i in filters.indices { filters[i].reset() }
    }
}

/// Where the guide's dashed line goes on screen: from the centre of the view toward the target
/// frame, stopping just before the subject so it never covers it. Pure; tested.
enum GuideLine {
    /// nil = no line (the centre is already on the subject, or the line would be too short).
    static func segment(from start: CGPoint, toward target: CGPoint, avoiding subject: CGRect,
                        gap: CGFloat = 10, minLength: CGFloat = 28) -> (start: CGPoint, end: CGPoint)? {
        let padded = subject.insetBy(dx: -gap, dy: -gap)
        guard !padded.contains(start) else { return nil }
        let dx = target.x - start.x, dy = target.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return nil }
        // Where the ray from `start` toward `target` first enters the padded subject box.
        var t = CGFloat(1)
        if let hit = entry(start, dx, dy, padded) { t = min(t, hit) }
        let end = CGPoint(x: start.x + dx * t, y: start.y + dy * t)
        guard hypot(end.x - start.x, end.y - start.y) >= minLength else { return nil }
        return (start, end)
    }

    /// Slab method: the smallest t in [0, 1] where start + t·(dx, dy) is inside `box`.
    private static func entry(_ p: CGPoint, _ dx: CGFloat, _ dy: CGFloat, _ box: CGRect) -> CGFloat? {
        var tMin: CGFloat = 0, tMax: CGFloat = 1
        for (origin, d, lo, hi) in [(p.x, dx, box.minX, box.maxX), (p.y, dy, box.minY, box.maxY)] {
            if abs(d) < 1e-9 {
                if origin < lo || origin > hi { return nil }
            } else {
                var t1 = (lo - origin) / d, t2 = (hi - origin) / d
                if t1 > t2 { swap(&t1, &t2) }
                tMin = max(tMin, t1)
                tMax = min(tMax, t2)
                if tMin > tMax { return nil }
            }
        }
        return tMin
    }
}
