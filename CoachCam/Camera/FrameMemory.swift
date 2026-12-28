import AVFoundation
import CoreImage
import QuartzCore

/// Keeps about the last second of camera frames in memory only (never on disk), so a
/// late tap can be rescued with an earlier, sharper moment.
///
/// - Stores about 8 frames a second, shrunk to 1600 pixels on the long side (≈ 2 MP; the
///   real photo is ≈ 24 MP, so an earlier frame is always lower resolution, and the app says so).
/// - Each stored frame gets a sharpness score of the subject area.
/// - Old frames are dropped as new ones arrive; the whole memory is cleared when Auto is
///   turned off, when the app goes to the background, or when the phone is hot.
final class FrameMemory {
    struct Frame {
        let time: Double
        let buffer: CVPixelBuffer
        let sharpness: Double
        let rotationAngle: CGFloat
        var width: Int { CVPixelBufferGetWidth(buffer) }
        var height: Int { CVPixelBufferGetHeight(buffer) }
    }

    private let queue = DispatchQueue(label: "coachcam.framememory", qos: .utility)
    private let lock = NSLock()
    private var frames: [Frame] = []        // Protected by `lock`. Oldest first.
    private var enabled = false
    private var lastStored: Double = 0
    private var busy = false
    private let downscaler = FrameDownscaler()   // Only used on `queue`.
    private let region: SubjectRegion
    private let interval = 0.12
    private let keep = 1.1                         // Seconds of frames kept.
    private var loggedSmallFrames = false          // Only used on `queue`.

    init(region: SubjectRegion) {
        self.region = region
    }

    func setEnabled(_ on: Bool) {
        lock.lock()
        enabled = on
        if !on { frames.removeAll() }
        lock.unlock()
    }

    func clear() {
        lock.lock(); frames.removeAll(); lock.unlock()
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return frames.count
    }

    /// Called on the video queue for every frame; returns immediately.
    func consider(_ sampleBuffer: CMSampleBuffer, info: FrameInfo) {
        lock.lock()
        let due = enabled && !busy && info.time - lastStored >= interval
        if due { busy = true; lastStored = info.time }
        lock.unlock()
        guard due, let source = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        queue.async {
            let geometry = FrameGeometry(rotationAngle: info.rotationAngle)
            var sharpness = 0.0
            if let luma = LumaPlane(source) {
                let rect: CGRect
                if let box = self.region.box {
                    let a = geometry.sensor(fromUpright: CGPoint(x: box.minX, y: box.minY))
                    let b = geometry.sensor(fromUpright: CGPoint(x: box.maxX, y: box.maxY))
                    rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                } else {
                    rect = CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
                }
                sharpness = luma.sharpness(inSensorRect: rect)
            }
            // The downscaler renders into its own buffers, so the camera's buffer is released now.
            let copy = self.downscaler.scaled(source, maxDimension: 1600)
            let stored = copy === source ? nil : copy     // Never hold on to the camera's own buffer.
            if stored == nil, !self.loggedSmallFrames {
                self.loggedSmallFrames = true
                Log.warn("Frame memory off: camera frames are already small (\(CVPixelBufferGetWidth(source))x\(CVPixelBufferGetHeight(source)))")
            }
            self.lock.lock()
            if let stored, self.enabled {
                self.frames.append(Frame(time: info.time, buffer: stored, sharpness: sharpness,
                                         rotationAngle: info.rotationAngle))
                self.frames.removeAll { info.time - $0.time > self.keep }
            }
            self.busy = false
            self.lock.unlock()
        }
    }

    /// A clearly sharper frame from just before `tapTime`, if there is one.
    func sharperEarlierFrame(than tapTime: Double) -> Frame? {
        lock.lock()
        let snapshot = frames
        lock.unlock()
        let index = SharperFramePicker.pick(snapshot.map { SharperFramePicker.Frame(time: $0.time, sharpness: $0.sharpness) },
                                            tapTime: tapTime)
        return index.map { snapshot[$0] }
    }

    /// Encodes a stored frame as an upright HEIC (or JPEG) photo.
    static func encode(_ frame: Frame) -> (data: Data, fileExtension: String)? {
        let orientation = FrameGeometry(rotationAngle: frame.rotationAngle).visionOrientation
        let image = CIImage(cvPixelBuffer: frame.buffer).oriented(orientation)
        let context = CIContext()
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let quality = [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.92]
        if let heic = context.heifRepresentation(of: image, format: .RGBA8, colorSpace: space, options: quality) {
            return (heic, "heic")
        }
        if let jpeg = context.jpegRepresentation(of: image, colorSpace: space, options: quality) {
            return (jpeg, "jpg")
        }
        return nil
    }
}
