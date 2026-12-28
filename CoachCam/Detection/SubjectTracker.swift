import AVFoundation
import QuartzCore
import Vision

/// Follows one box from camera frame to camera frame with Apple's object tracker, as often as
/// it can keep up (every frame on a recent iPhone). Never blocks the camera or the shutter:
/// frames that arrive while it's busy are skipped.
///
/// - Zoom: the camera reports its zoom for every frame. When it changes, the box is grown
///   about the centre by the same amount before tracking the next frame, so the tracker never
///   has to "discover" a zoom (or a lens change) by itself.
/// - Each result says how much the box still looks like the subject (`Appearance`), so the
///   lock can refuse a box that slid onto something walking in front.
///
/// The decisions (refuse, unsure, lost, found again) are in `TargetLock`, which is pure.
final class SubjectTracker {
    struct Result {
        var time: Double
        /// Upright view coordinates, 0–1. nil = nothing tracked this frame.
        var box: CGRect?
        var confidence: Double
        /// What the box looks like now, and how much that matches the subject.
        var appearance: [Float]?
        var similarity: Double?
        /// Display zoom of this frame, and of the previous tracked frame.
        var zoom: CGFloat
        var previousZoom: CGFloat
        var angle: Int
        /// Field of view (radians, upright width and height); 0 = unknown.
        var fovX: Double
        var fovY: Double
        var ms: Double
        /// The tracker restarted from a seed on this frame.
        var seeded: Bool
        /// Which start/reseed this result belongs to (older ones are dropped).
        var generation = 0
    }

    /// Called on the main thread.
    var onResult: ((Result) -> Void)?

    private let queue = DispatchQueue(label: "coachcam.tracker", qos: .userInteractive)
    private let lock = NSLock()
    private var active = false
    private var busy = false
    private var pendingSeed: CGRect?
    private var subjectAppearance: [Float]?
    private var minInterval = 0.0
    private var lastStart = 0.0
    /// Bumped on every start, reseed and stop, so a frame already being tracked for the old
    /// subject (or the old seed) never reaches the app.
    private var generation = 0

    // Only touched on `queue`.
    private let downscaler = FrameDownscaler()
    private var sequence = VNSequenceRequestHandler()
    private var request: VNTrackObjectRequest?
    private var lastBox: CGRect?
    private var lastZoom: CGFloat = 0
    private var lastAngle = -1

    /// Start following `box` (upright, 0–1).
    func start(box: CGRect) {
        lock.lock()
        active = true
        pendingSeed = box
        subjectAppearance = nil
        generation += 1
        lock.unlock()
    }

    /// Restart from `box` (it was found again after being lost).
    func reseed(box: CGRect) {
        lock.lock(); pendingSeed = box; generation += 1; lock.unlock()
    }

    /// At most this many tracked frames per second (0 = every frame). Lowered when the phone is hot.
    func setMaxRate(_ hz: Double) {
        lock.lock(); minInterval = hz > 0 ? 1 / hz : 0; lock.unlock()
    }

    /// What the subject looks like (set by the lock as it learns). Thread-safe.
    func setSubjectAppearance(_ a: [Float]?) {
        lock.lock(); subjectAppearance = a; lock.unlock()
    }

    func stop() {
        lock.lock()
        active = false
        pendingSeed = nil
        generation += 1
        lock.unlock()
        queue.async {
            self.request = nil
            self.lastBox = nil
        }
    }

    /// Called on the camera's video queue for every frame. Returns immediately.
    func consider(_ sampleBuffer: CMSampleBuffer, info: FrameInfo, zoom: CGFloat) {
        lock.lock()
        let go = active && !busy && info.time - lastStart >= minInterval - 0.002
        if go { busy = true; lastStart = info.time }
        let seed = go ? pendingSeed : nil
        if seed != nil { pendingSeed = nil }
        let reference = subjectAppearance
        let myGeneration = generation
        lock.unlock()
        guard go, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        queue.async {
            let started = CACurrentMediaTime()
            let result = self.track(pixelBuffer, info: info, zoom: zoom, seed: seed, reference: reference)
            let ms = (CACurrentMediaTime() - started) * 1000
            self.lock.lock(); self.busy = false; let stillActive = self.active; self.lock.unlock()
            guard stillActive, var result else { return }
            result.ms = ms
            result.generation = myGeneration
            DispatchQueue.main.async {
                // Checked again on arrival: a start, reseed or stop may have happened meanwhile.
                self.lock.lock(); let current = self.generation; self.lock.unlock()
                guard result.generation == current else { return }
                self.onResult?(result)
            }
        }
    }

    // MARK: - On `queue`

    private func track(_ pixelBuffer: CVPixelBuffer, info: FrameInfo, zoom: CGFloat, seed: CGRect?,
                       reference: [Float]?) -> Result? {
        let geometry = FrameGeometry(rotationAngle: info.rotationAngle)
        let luma = LumaPlane(pixelBuffer)
        let previousZoom = lastZoom > 0 ? lastZoom : zoom
        var seeded = false

        if let seed {
            sequence = VNSequenceRequestHandler()
            request = makeRequest(seed)
            lastBox = seed
            seeded = true
            lastAngle = geometry.angle   // A new seed belongs to the current orientation.
        } else if let box = lastBox, request != nil, lastZoom > 0, abs(zoom / lastZoom - 1) > 0.002 {
            // The camera zoomed since the last frame: grow the box with it and restart from there.
            let grown = TargetLock.zoomed(box, by: zoom / lastZoom)
            request = makeRequest(grown)
            lastBox = grown
        }
        var turned = false
        if lastAngle >= 0, lastAngle != geometry.angle {
            // You turned the phone sideways: the old box means nothing now. Report it (with no
            // box) so the guide ends instead of freezing on a stale box.
            request = nil
            lastBox = nil
            turned = true
        }
        lastAngle = geometry.angle
        lastZoom = zoom

        guard let request else {
            return turned ? Result(time: info.time, box: nil, confidence: 0, appearance: nil, similarity: nil,
                                   zoom: zoom, previousZoom: previousZoom, angle: geometry.angle,
                                   fovX: info.fovX, fovY: info.fovY, ms: 0, seeded: false) : nil
        }
        if seeded {
            let a = luma.flatMap { appearance(of: request.inputObservation.boundingBox, luma: $0, geometry: geometry) }
            return Result(time: info.time, box: lastBox, confidence: 1, appearance: a, similarity: 1,
                          zoom: zoom, previousZoom: previousZoom, angle: geometry.angle, fovX: info.fovX, fovY: info.fovY, ms: 0, seeded: true)
        }

        let small = downscaler.scaled(pixelBuffer, maxDimension: 480)
        do {
            try sequence.perform([request], on: small, orientation: geometry.visionOrientation)
        } catch {
            Log.warn("Tracker failed: \(error.localizedDescription)")
            return Result(time: info.time, box: nil, confidence: 0, appearance: nil, similarity: nil,
                          zoom: zoom, previousZoom: previousZoom, angle: geometry.angle, fovX: info.fovX, fovY: info.fovY, ms: 0, seeded: false)
        }
        guard let observation = request.results?.first as? VNDetectedObjectObservation else {
            return Result(time: info.time, box: nil, confidence: 0, appearance: nil, similarity: nil,
                          zoom: zoom, previousZoom: previousZoom, angle: geometry.angle, fovX: info.fovX, fovY: info.fovY, ms: 0, seeded: false)
        }
        request.inputObservation = observation
        let box = FrameGeometry.upright(fromVision: observation.boundingBox)
        lastBox = box
        let a = luma.flatMap { appearance(of: observation.boundingBox, luma: $0, geometry: geometry) }
        let similarity = a.flatMap { mine in reference.flatMap { Appearance.similarity($0, mine) } }
        return Result(time: info.time, box: box, confidence: Double(observation.confidence), appearance: a,
                      similarity: similarity, zoom: zoom, previousZoom: previousZoom, angle: geometry.angle,
                      fovX: info.fovX, fovY: info.fovY, ms: 0, seeded: false)
    }

    private func makeRequest(_ upright: CGRect) -> VNTrackObjectRequest {
        let clamped = upright.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let safe = clamped.isNull || clamped.width < 0.005 || clamped.height < 0.005
            ? CGRect(x: 0.45, y: 0.45, width: 0.1, height: 0.1) : clamped
        let vision = CGRect(x: safe.minX, y: 1 - safe.maxY, width: safe.width, height: safe.height)
        let r = VNTrackObjectRequest(detectedObjectObservation: VNDetectedObjectObservation(boundingBox: vision))
        r.trackingLevel = .accurate
        return r
    }

    private func appearance(of visionBox: CGRect, luma: LumaPlane, geometry: FrameGeometry) -> [Float]? {
        let upright = FrameGeometry.upright(fromVision: visionBox)
        return Appearance.signature(cells: luma.cells(inSensorRect: geometry.sensorRect(fromUpright: upright),
                                                      side: Appearance.side))
    }
}

extension FrameGeometry {
    /// An upright rect → the same rect in sensor coordinates.
    func sensorRect(fromUpright upright: CGRect) -> CGRect {
        let a = sensor(fromUpright: CGPoint(x: upright.minX, y: upright.minY))
        let b = sensor(fromUpright: CGPoint(x: upright.maxX, y: upright.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

extension LumaPlane {
    /// Average brightness (0–255) of `side` × `side` cells covering `rect` (sensor, 0–1).
    func cells(inSensorRect rect: CGRect, side: Int) -> [Double] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return [] }
        return Self.cells(pixels: base.assumingMemoryBound(to: UInt8.self),
                          width: CVPixelBufferGetWidthOfPlane(buffer, 0),
                          height: CVPixelBufferGetHeightOfPlane(buffer, 0),
                          rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), rect: rect, side: side)
    }

    /// Pure version for tests: `side` × `side` cell averages (row-major, 0–255).
    static func cells(pixels: UnsafePointer<UInt8>, width: Int, height: Int, rowBytes: Int, rect: CGRect,
                      side: Int) -> [Double] {
        let r = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !r.isNull, r.width > 0, r.height > 0, side > 0 else { return [] }
        var out: [Double] = []
        out.reserveCapacity(side * side)
        for row in 0..<side {
            for column in 0..<side {
                let cell = CGRect(x: r.minX + r.width * CGFloat(column) / CGFloat(side),
                                  y: r.minY + r.height * CGFloat(row) / CGFloat(side),
                                  width: r.width / CGFloat(side), height: r.height / CGFloat(side))
                out.append(mean(pixels: pixels, width: width, height: height, rowBytes: rowBytes, rect: cell) * 255)
            }
        }
        return out
    }
}
