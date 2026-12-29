import CoreGraphics
import Foundation

/// A target: a place in the scene plus a lens. Kept as the rectangle that lens would see,
/// in the current view (0–1, upright). It stays on its place while you move the phone:
/// - the gyro moves it every frame (fast, works through blur and blocking),
/// - image matching corrects it whenever the place is clearly visible,
/// - a zoom change scales it exactly (we know the zoom).
///
/// No object tracker. Pure; covered by unit tests with real panning video.
struct HeldPlace {
    enum Hold: String { case seen, gyroOnly, flat }

    /// Where the target is in the current view.
    private(set) var rect: CGRect
    /// The real lens this target is a view of (display zoom: 1, 2, 4, 8…).
    let lens: CGFloat
    private(set) var template: PlaceTemplate?
    /// The first good look of the place. Tried first every frame, so the small error each
    /// refresh of `template` makes can't add up (drift).
    private(set) var anchor: PlaceTemplate?
    private(set) var hold: Hold = .gyroOnly
    private(set) var lastScore = 0.0
    private(set) var lastSeen: Double
    private var templateTime: Double
    private var templateZoom: CGFloat
    private(set) var gyro: GyroShift

    /// Matching is trusted from this similarity up.
    var trusted = SceneMatcher.trusted

    init(rect: CGRect, lens: CGFloat, image: LumaImage?, zoom: CGFloat, time: Double, angle: Int = 90) {
        self.rect = rect
        self.lens = lens
        template = image.flatMap { PlaceTemplate.make(image: $0, target: rect) }
        if template?.textured == true { anchor = template }
        if template?.textured == false { hold = .flat }
        lastSeen = time
        templateTime = time
        templateZoom = zoom
        gyro = GyroShift(angle: angle)
    }

    /// The camera's zoom changed from `old` to `new` (display units): the view narrowed or
    /// widened about its centre.
    mutating func zoomChanged(from old: CGFloat, to new: CGFloat) {
        guard old > 0, new > 0, abs(new / old - 1) > 0.0005 else { return }
        rect = Self.scaled(rect, by: new / old)
    }

    static func scaled(_ r: CGRect, by f: CGFloat) -> CGRect {
        CGRect(x: 0.5 + (r.minX - 0.5) * f, y: 0.5 + (r.minY - 0.5) * f, width: r.width * f, height: r.height * f)
    }

    /// Moves it as the gyro says (view units).
    @discardableResult
    mutating func phoneTurned(raw: (dx: Double, dy: Double)) -> CGVector {
        let s = gyro.shift(raw: raw)
        rect = rect.offsetBy(dx: s.dx, dy: s.dy)
        return CGVector(dx: s.dx, dy: s.dy)
    }

    /// One analysed frame: corrects the place by image matching. Call after `zoomChanged` and
    /// `phoneTurned` for the same frame. `raw` is that frame's gyro turn (to calibrate the gyro).
    mutating func frame(image: LumaImage, zoom: CGFloat, time: Double, raw: (dx: Double, dy: Double) = (0, 0),
                        gyroShift: CGVector = .zero, radius fixedRadius: CGFloat? = nil) {
        guard let template, template.textured else {
            hold = template == nil ? .gyroOnly : .flat
            refreshTemplateIfNeeded(image: image, zoom: zoom, time: time, force: template == nil)
            return
        }
        let lostFor = time - lastSeen
        // Search wider when the gyro moved a lot or the place hasn't been seen for a while.
        let moved = hypot(gyroShift.dx, gyroShift.dy)
        let radius = fixedRadius ?? min(0.25, 0.05 + moved * 0.5 + (lostFor > 0.3 ? min(0.15, lostFor * 0.1) : 0))
        let before = rect
        func good(_ m: SceneMatcher.Match?) -> Bool {
            guard let m else { return false }
            return m.score >= trusted && !m.ambiguous && m.coverage >= 0.5
        }
        let fromAnchor = anchor.flatMap { SceneMatcher.find($0, in: image, near: rect, radius: radius) }
        let found = good(fromAnchor) ? fromAnchor : SceneMatcher.find(template, in: image, near: rect, radius: radius)
        guard let match = found else {
            hold = .gyroOnly
            return
        }
        lastScore = match.score
        if match.score >= trusted, !match.ambiguous, match.coverage >= 0.5 {
            let correction = CGVector(dx: match.target.minX - before.minX, dy: match.target.minY - before.minY)
            rect = match.target
            hold = .seen
            lastSeen = time
            // The gyro learns from what the picture really did (gyro shift + correction).
            gyro.learn(raw: raw, observed: (dx: Double(gyroShift.dx + correction.dx), dy: Double(gyroShift.dy + correction.dy)))
            if match.score > 0.75 { refreshTemplateIfNeeded(image: image, zoom: zoom, time: time, force: false) }
        } else {
            hold = .gyroOnly
        }
    }

    /// The look of a place changes slowly (light, people moving, a new zoom): refresh the
    /// template now and then, only while it's clearly matched.
    private mutating func refreshTemplateIfNeeded(image: LumaImage, zoom: CGFloat, time: Double, force: Bool) {
        let zoomedALot = max(zoom / templateZoom, templateZoom / zoom) > 1.3
        let contextOffScreen: Bool = {
            guard let t = template else { return true }
            let c = PlaceTemplate.context(of: rect, scale: t.scale)
            let visible = c.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            return visible.isNull || visible.width * visible.height < c.width * c.height * 0.6
        }()
        guard force || zoomedALot || contextOffScreen || time - templateTime > 1.0 else { return }
        guard let fresh = PlaceTemplate.make(image: image, target: rect) else { return }
        // A flat new look (blur, a hand over the lens) never replaces a good one.
        if !fresh.textured, template?.textured == true { return }
        template = fresh
        if anchor == nil, fresh.textured { anchor = fresh }
        templateTime = time
        templateZoom = zoom
        if !fresh.textured { hold = .flat }
    }

    /// Seconds since the place was last clearly seen.
    func unseenFor(at time: Double) -> Double { time - lastSeen }
}
