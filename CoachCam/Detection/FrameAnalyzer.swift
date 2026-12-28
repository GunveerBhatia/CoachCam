import AVFoundation
import CoreImage
import Vision

/// Looks at camera frames quietly, a few times a second, and turns each into a
/// `FrameObservation` (pure data) for Auto. Never touches the UI and never blocks the shutter:
/// frames that arrive while it's busy are simply skipped.
///
/// Per analysed frame (on a 640-pixel copy, using Apple's built-in Vision):
/// people (body rectangles + faces with eye landmarks), cats and dogs, the most "object-like"
/// regions (saliency), and every few frames the scene type (for landscapes).
/// On the full-size frame: brightness, a fingerprint, how much the picture changed, and
/// the sharpness of the current subject.
final class FrameAnalyzer {
    /// Called on the main thread with each result.
    var onObservation: ((FrameObservation, Double) -> Void)?
    /// Called on the main thread with fresh preview pictures, by shot id.
    var onPreviews: (([String: CGImage]) -> Void)?

    /// Shared with the frame memory: where the current subject is (upright 0–1), for sharpness.
    let subjectRegion = SubjectRegion()

    private let queue = DispatchQueue(label: "coachcam.analysis", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false
    private var lastStart: Double = 0
    private var rate: Double = 8
    private var vision = true
    private var previewRects: [String: CGRect] = [:]
    private var wantAppearance = false
    private let previewContext = CIContext(options: [.cacheIntermediates: false])

    // Only touched on `queue`.
    private let downscaler = FrameDownscaler()
    private var tick = 0
    private var landscapeScore = 0.0
    private var previousGrid: [UInt8] = []
    private var previousTime: Double = 0
    private let humanRequest: VNDetectHumanRectanglesRequest = {
        let r = VNDetectHumanRectanglesRequest()
        r.upperBodyOnly = false
        return r
    }()
    private let faceRequest = VNDetectFaceLandmarksRequest()
    private let animalRequest = VNRecognizeAnimalsRequest()
    private let saliencyRequest = VNGenerateObjectnessBasedSaliencyImageRequest()
    /// Text (signs, posters): "something interesting" next to a person.
    private let textRequest: VNDetectTextRectanglesRequest = {
        let r = VNDetectTextRectanglesRequest()
        r.reportCharacterBoxes = false
        return r
    }()
    private let sceneRequest = VNClassifyImageRequest()

    /// Words in Apple's scene labels that mean "landscape".
    private static let landscapeWords = [
        "mountain", "landscape", "sunset", "sunrise", "beach", "shore", "coast", "ocean", "sea", "lake",
        "river", "waterfall", "forest", "field", "meadow", "hill", "canyon", "cliff", "valley", "desert",
        "glacier", "volcano", "sky", "cloud", "horizon", "snow"
    ]

    /// Analyses per second (0 = stopped). Thread-safe.
    func setRate(_ hz: Double) {
        lock.lock(); rate = hz; lock.unlock()
    }

    /// The frames to show as live previews (upright 0–1, by shot id). Empty = none. Thread-safe.
    func setPreviewRects(_ rects: [String: CGRect]) {
        lock.lock(); previewRects = rects; lock.unlock()
    }

    /// Measure what each detection looks like (only while following a picked shot). Thread-safe.
    func setWantAppearance(_ on: Bool) {
        lock.lock(); wantAppearance = on; lock.unlock()
    }

    /// Off = only brightness, fingerprint and motion (cheap); no Vision. Thread-safe.
    func setVisionEnabled(_ on: Bool) {
        lock.lock(); vision = on; lock.unlock()
    }

    /// Called on the camera's video queue for every frame. Returns immediately.
    func consider(_ sampleBuffer: CMSampleBuffer, info: FrameInfo) {
        let now = info.time
        lock.lock()
        let due = rate > 0 && !busy && now - lastStart >= 1 / rate
        if due { busy = true; lastStart = now }
        let useVision = vision
        let rects = previewRects
        let appearance = wantAppearance
        lock.unlock()
        guard due, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        queue.async {
            let started = CACurrentMediaTime()
            let observation = self.analyze(pixelBuffer, info: info, useVision: useVision, appearance: appearance)
            let previews = rects.isEmpty || self.tick % 2 == 0 ? [:] : self.makePreviews(pixelBuffer, rects: rects, info: info)
            let ms = (CACurrentMediaTime() - started) * 1000
            self.lock.lock(); self.busy = false; self.lock.unlock()
            DispatchQueue.main.async {
                self.onObservation?(observation, ms)
                if !previews.isEmpty { self.onPreviews?(previews) }
            }
        }
    }

    // MARK: - Analysis (on `queue`)

    private func analyze(_ pixelBuffer: CVPixelBuffer, info: FrameInfo, useVision: Bool, appearance: Bool) -> FrameObservation {
        tick += 1
        let geometry = FrameGeometry(rotationAngle: info.rotationAngle)
        var observation = FrameObservation(time: info.time, candidates: [], landscapeScore: landscapeScore)

        // Cheap measurements on the full frame (luma plane).
        let luma = LumaPlane(pixelBuffer)
        if let luma {
            observation.fingerprint = ImageMetrics.fingerprint(gray9x8: luma.grid(columns: 9, rows: 8))
            let grid = luma.grid(columns: 16, rows: 12)
            observation.brightness = Double(grid.reduce(0) { $0 + Int($1) }) / Double(grid.count) / 255
            if previousGrid.count == grid.count, info.time > previousTime {
                let diff = zip(grid, previousGrid).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
                observation.frameChange = Double(diff) / Double(grid.count) / 255 / (info.time - previousTime)
            }
            previousGrid = grid
            previousTime = info.time
            observation.subjectSharpness = luma.sharpness(inSensorRect: sensorRect(subjectRegion.box, geometry))
        }

        guard useVision else {
            landscapeScore = 0
            observation.landscapeScore = 0
            return observation
        }

        let small = downscaler.scaled(pixelBuffer, maxDimension: 640)
        let handler = VNImageRequestHandler(cvPixelBuffer: small, orientation: geometry.visionOrientation, options: [:])
        var requests: [VNRequest] = [humanRequest, faceRequest, animalRequest, saliencyRequest, textRequest]
        let classifyNow = tick % 4 == 1
        if classifyNow { requests.append(sceneRequest) }
        do {
            try handler.perform(requests)
        } catch {
            Log.warn("Analysis failed: \(error.localizedDescription)")
            return observation
        }

        // Upright size of the analysed image (for face landmark proportions).
        let w = CVPixelBufferGetWidth(small), h = CVPixelBufferGetHeight(small)
        let uprightSize = geometry.angle % 180 == 0 ? CGSize(width: w, height: h) : CGSize(width: h, height: w)

        var candidates: [Candidate] = []
        let faces = faceRequest.results ?? []
        var usedFaces = Set<Int>()
        for human in humanRequest.results ?? [] {
            let box = FrameGeometry.upright(fromVision: human.boundingBox)
            var eyes: Bool?
            for (i, face) in faces.enumerated() where !usedFaces.contains(i) {
                let faceBox = FrameGeometry.upright(fromVision: face.boundingBox)
                if box.contains(faceBox.center) {
                    usedFaces.insert(i)
                    eyes = Self.eyesOpen(face, imageSize: uprightSize)
                    break
                }
            }
            candidates.append(Candidate(kind: .person, box: box, confidence: Double(human.confidence), eyesOpen: eyes))
        }
        // How bright each face is, for face exposure (preview luma of the inner face).
        if let luma {
            observation.faces = faces.map { face in
                let box = FrameGeometry.upright(fromVision: face.boundingBox)
                return FaceSample(box: box, luma: luma.mean(inSensorRect: sensorRect(Self.innerFace(box), geometry)))
            }
        }
        // A face with no body found (close-ups): the person is roughly the face, widened.
        for (i, face) in faces.enumerated() where !usedFaces.contains(i) {
            let f = FrameGeometry.upright(fromVision: face.boundingBox)
            let box = CGRect(x: f.minX - f.width * 0.6, y: f.minY - f.height * 0.3,
                             width: f.width * 2.2, height: f.height * 2.6)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            candidates.append(Candidate(kind: .person, box: box, confidence: Double(face.confidence),
                                        eyesOpen: Self.eyesOpen(face, imageSize: uprightSize)))
        }
        for animal in animalRequest.results ?? [] {
            candidates.append(Candidate(kind: .animal, box: FrameGeometry.upright(fromVision: animal.boundingBox),
                                        confidence: Double(animal.confidence)))
        }
        if let saliency = saliencyRequest.results?.first {
            for object in saliency.salientObjects ?? [] {
                let box = FrameGeometry.upright(fromVision: object.boundingBox)
                guard box.area < 0.6 else { continue }     // "Everything" isn't an object.
                candidates.append(Candidate(kind: .object, box: box, confidence: Double(object.confidence)))
            }
        }
        let textBoxes = (textRequest.results ?? []).map { FrameGeometry.upright(fromVision: $0.boundingBox) }
        for sign in Self.textClusters(textBoxes) {
            candidates.append(Candidate(kind: .object, box: sign, confidence: 0.85))
        }
        // How much each thing stands out from what's right around it, how bright it is, and
        // (while following a shot) what it looks like.
        if let luma {
            for i in candidates.indices {
                let box = candidates[i].box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                guard !box.isNull, box.width > 0, box.height > 0 else { continue }
                let around = box.insetBy(dx: -box.width * 0.35, dy: -box.height * 0.35)
                    .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                let inner = luma.mean(inSensorRect: geometry.sensorRect(fromUpright: box))
                let outer = luma.mean(inSensorRect: geometry.sensorRect(fromUpright: around))
                let ringArea = Double(around.area - box.area)
                if ringArea > 1e-5 {
                    let ring = (outer * Double(around.area) - inner * Double(box.area)) / ringArea
                    candidates[i].contrast = abs(inner - ring)
                }
                candidates[i].luma = inner
                if appearance {
                    candidates[i].appearance = Appearance.signature(
                        cells: luma.cells(inSensorRect: geometry.sensorRect(fromUpright: box), side: Appearance.side))
                }
            }
        }
        observation.candidates = candidates

        if classifyNow {
            let labels = sceneRequest.results ?? []
            landscapeScore = labels
                .filter { label in Self.landscapeWords.contains { label.identifier.lowercased().contains($0) } }
                .map { Double($0.confidence) }
                .max() ?? 0
        }
        observation.landscapeScore = landscapeScore
        return observation
    }

    /// Small pictures of each preview frame, cut from this camera frame (about 200 px tall).
    private func makePreviews(_ pixelBuffer: CVPixelBuffer, rects: [String: CGRect], info: FrameInfo) -> [String: CGImage] {
        let geometry = FrameGeometry(rotationAngle: info.rotationAngle)
        let upright = CIImage(cvPixelBuffer: pixelBuffer).oriented(geometry.visionOrientation)
        let extent = upright.extent
        var out: [String: CGImage] = [:]
        for (id, r) in rects {
            let crop = CGRect(x: extent.minX + r.minX * extent.width, y: extent.minY + (1 - r.maxY) * extent.height,
                              width: r.width * extent.width, height: r.height * extent.height)
                .intersection(extent)
            guard !crop.isNull, crop.width >= 8, crop.height >= 8 else { continue }
            let scale = min(1, 220 / crop.height)
            let image = upright.cropped(to: crop)
                .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            if let cg = previewContext.createCGImage(image, from: image.extent) { out[id] = cg }
        }
        return out
    }

    /// Groups nearby lines of text into one box each (a sign), padded a little because the
    /// sign is bigger than its letters. Tiny text is ignored.
    static func textClusters(_ boxes: [CGRect]) -> [CGRect] {
        var clusters: [CGRect] = []
        for box in boxes {
            let grown = box.insetBy(dx: -box.height, dy: -box.height)
            if let i = clusters.firstIndex(where: { $0.intersects(grown) }) {
                clusters[i] = clusters[i].union(box)
            } else {
                clusters.append(box)
            }
        }
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        return clusters
            .filter { $0.area >= 0.002 }
            .map { $0.insetBy(dx: -$0.width * 0.15, dy: -$0.height * 0.25).intersection(unit) }
    }

    private func sensorRect(_ upright: CGRect?, _ geometry: FrameGeometry) -> CGRect {
        guard let upright else { return CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4) }
        let a = geometry.sensor(fromUpright: CGPoint(x: upright.minX, y: upright.minY))
        let b = geometry.sensor(fromUpright: CGPoint(x: upright.maxX, y: upright.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The middle of a face box (cheeks, nose, eyes): no hair, no background.
    static func innerFace(_ box: CGRect) -> CGRect {
        box.insetBy(dx: box.width * 0.2, dy: box.height * 0.2)
    }

    private static func eyesOpen(_ face: VNFaceObservation, imageSize: CGSize) -> Bool? {
        guard let landmarks = face.landmarks,
              let left = landmarks.leftEye, let right = landmarks.rightEye else { return nil }
        return ImageMetrics.eyesOpen(left: left.pointsInImage(imageSize: imageSize),
                                     right: right.pointsInImage(imageSize: imageSize))
    }
}

/// Thread-safe "where is the subject" (upright 0–1), set by Auto, read by the analyzer and
/// the frame memory for sharpness. nil = use the middle of the frame.
final class SubjectRegion {
    private let lock = NSLock()
    private var value: CGRect?

    var box: CGRect? {
        get { lock.lock(); defer { lock.unlock() }; return value }
        set { lock.lock(); value = newValue; lock.unlock() }
    }
}

/// Reads the brightness (Y) plane of a camera frame directly, without copying the frame.
struct LumaPlane {
    let buffer: CVPixelBuffer

    init?(_ buffer: CVPixelBuffer) {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange else { return nil }
        self.buffer = buffer
    }

    /// Average brightness of a `columns` × `rows` grid of cells (row-major, sensor orientation).
    func grid(columns: Int, rows: Int) -> [UInt8] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return [] }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        var out = [UInt8](repeating: 0, count: columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                // Average 4×4 samples spread over the cell.
                var sum = 0
                for sy in 0..<4 {
                    let y = min(height - 1, (r * height + (sy * 2 + 1) * height / 8) / rows)
                    for sx in 0..<4 {
                        let x = min(width - 1, (c * width + (sx * 2 + 1) * width / 8) / columns)
                        sum += Int(pixels[y * rowBytes + x])
                    }
                }
                out[r * columns + c] = UInt8(sum / 16)
            }
        }
        return out
    }

    /// Average brightness (0–1) inside `rect` (sensor coordinates, 0–1).
    func mean(inSensorRect rect: CGRect) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return 0 }
        return Self.mean(pixels: base.assumingMemoryBound(to: UInt8.self),
                         width: CVPixelBufferGetWidthOfPlane(buffer, 0),
                         height: CVPixelBufferGetHeightOfPlane(buffer, 0),
                         rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), rect: rect)
    }

    /// Average of up to 32×32 samples spread over `rect` (0–1) of an 8-bit plane. Pure; tested.
    static func mean(pixels: UnsafePointer<UInt8>, width: Int, height: Int, rowBytes: Int, rect: CGRect) -> Double {
        let r = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !r.isNull, r.width > 0, r.height > 0, width > 0, height > 0 else { return 0 }
        let x0 = Int(r.minX * CGFloat(width)), x1 = max(x0 + 1, min(width, Int(r.maxX * CGFloat(width))))
        let y0 = Int(r.minY * CGFloat(height)), y1 = max(y0 + 1, min(height, Int(r.maxY * CGFloat(height))))
        let stepX = max(1, (x1 - x0) / 32), stepY = max(1, (y1 - y0) / 32)
        var sum = 0, count = 0
        var y = y0
        while y < y1 {
            var x = x0
            while x < x1 {
                sum += Int(pixels[y * rowBytes + x])
                count += 1
                x += stepX
            }
            y += stepY
        }
        return count == 0 ? 0 : Double(sum) / Double(count) / 255
    }

    /// Sharpness of a contiguous patch (up to 256×256 pixels, full resolution) at the centre
    /// of `rect` (sensor coordinates, 0–1).
    func sharpness(inSensorRect rect: CGRect) -> Double {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return 0 }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let pixels = base.assumingMemoryBound(to: UInt8.self)

        let side = max(16, min(256, Int(rect.width * CGFloat(width)), Int(rect.height * CGFloat(height))))
        let cx = Int(rect.midX * CGFloat(width)), cy = Int(rect.midY * CGFloat(height))
        let x0 = max(0, min(width - side, cx - side / 2))
        let y0 = max(0, min(height - side, cy - side / 2))
        guard side <= width, side <= height else { return 0 }
        var patch = [UInt8](repeating: 0, count: side * side)
        for y in 0..<side {
            let row = pixels + (y0 + y) * rowBytes + x0
            for x in 0..<side { patch[y * side + x] = row[x] }
        }
        return ImageMetrics.sharpness(gray: patch, width: side, height: side)
    }
}
