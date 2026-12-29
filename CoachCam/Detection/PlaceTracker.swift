import CoreMedia
import CoreVideo
import Foundation
import QuartzCore

/// Holds targets on their places frame by frame (gyro + image matching, see `HeldPlace`), on
/// its own queue, up to 30 times a second. Results go to the main thread. Nothing here can
/// slow the shutter: a frame that arrives while the last one is still being worked on is
/// simply skipped.
final class PlaceTracker {
    struct Update {
        var rects: [Int: CGRect]
        var holds: [Int: HeldPlace.Hold]
        var scores: [Int: Double]
        var zoom: CGFloat
        var time: Double
        var gyroGain: (x: Double, y: Double)
        var ms: Double
    }

    /// Called on the main thread after each worked frame.
    var onUpdate: ((Update) -> Void)?

    private let queue = DispatchQueue(label: "klarity.places", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false            // lock
    private var lastStart = 0.0         // lock
    private var maxRate = 30.0          // lock
    private var latest: LumaImage?      // lock
    private var latestZoom: CGFloat = 1 // lock

    // Only touched on `queue`.
    private var places: [Int: HeldPlace] = [:]
    private var lastZoom: CGFloat = 0
    private var lastTurn: (x: Double, y: Double)?
    private var generation = 0         // lock

    private let motion: MotionService

    init(motion: MotionService) {
        self.motion = motion
    }

    /// The newest small brightness picture (for scoring frames) and the zoom it was seen at.
    var latestImage: (image: LumaImage, zoom: CGFloat)? {
        lock.lock(); defer { lock.unlock() }
        return latest.map { ($0, latestZoom) }
    }

    func setMaxRate(_ hz: Double) {
        lock.lock(); maxRate = hz; lock.unlock()
    }

    /// Replaces everything held with these places (id, rect in the current view, lens).
    func hold(_ targets: [(id: Int, rect: CGRect, lens: CGFloat)]) {
        lock.lock(); generation += 1; lock.unlock()
        queue.async {
            let image = self.latestImageOnQueue()
            var next: [Int: HeldPlace] = [:]
            for t in targets {
                // Keep a place already held (same id): it is already on its spot.
                if let old = self.places[t.id], old.lens == t.lens {
                    next[t.id] = old
                } else {
                    next[t.id] = HeldPlace(rect: t.rect, lens: t.lens, image: image, zoom: self.lastZoom > 0 ? self.lastZoom : 1,
                                           time: CACurrentMediaTime())
                }
            }
            self.places = next
        }
    }

    func clear() {
        lock.lock(); generation += 1; lock.unlock()
        queue.async { self.places = [:] }
    }

    private var currentGeneration: Int {
        lock.lock(); defer { lock.unlock() }
        return generation
    }

    private func latestImageOnQueue() -> LumaImage? {
        lock.lock(); defer { lock.unlock() }
        return latest
    }

    /// Every camera frame (video queue).
    func consider(_ sampleBuffer: CMSampleBuffer, info: FrameInfo) {
        lock.lock()
        let due = !busy && info.time - lastStart >= 1 / maxRate * 0.9
        if due { busy = true; lastStart = info.time }
        lock.unlock()
        guard due, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let snapshot = motion.snapshot
        let generation = currentGeneration
        queue.async {
            let started = CACurrentMediaTime()
            defer { self.lock.lock(); self.busy = false; self.lock.unlock() }
            let geometry = FrameGeometry(rotationAngle: info.rotationAngle)
            guard let plane = LumaPlane(pixelBuffer), let image = plane.lumaImage(geometry: geometry) else { return }
            self.lock.lock(); self.latest = image; self.latestZoom = info.zoom; self.lock.unlock()

            let zoom = info.zoom
            let turn = (x: snapshot.turnX, y: snapshot.turnY)
            let last = self.lastTurn ?? turn
            self.lastTurn = turn
            let raw = GyroShift.raw(rx: turn.x - last.x, ry: turn.y - last.y, fovX: info.fovX, fovY: info.fovY,
                                    angle: geometry.angle)
            let previousZoom = self.lastZoom > 0 ? self.lastZoom : zoom
            self.lastZoom = zoom
            guard !self.places.isEmpty else { return }

            var rects: [Int: CGRect] = [:], holds: [Int: HeldPlace.Hold] = [:], scores: [Int: Double] = [:]
            var gain = (x: 1.0, y: 1.0)
            for (id, var place) in self.places {
                place.zoomChanged(from: previousZoom, to: zoom)
                let shift = place.phoneTurned(raw: raw)
                place.frame(image: image, zoom: zoom, time: info.time, raw: raw, gyroShift: shift)
                self.places[id] = place
                rects[id] = place.rect
                holds[id] = place.hold
                scores[id] = place.lastScore
                gain = place.gyro.gain
            }
            let update = Update(rects: rects, holds: holds, scores: scores, zoom: zoom, time: info.time,
                                gyroGain: gain, ms: (CACurrentMediaTime() - started) * 1000)
            DispatchQueue.main.async { [weak self] in
                // Ignore results for places that were replaced meanwhile.
                guard let self, generation == self.currentGeneration else { return }
                self.onUpdate?(update)
            }
        }
    }
}
