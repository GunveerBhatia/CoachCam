import CoreImage
import CoreMedia
import Foundation

/// One small colour picture of the camera view, on request (for the on-device model). Made
/// from the next camera frame on its own queue: nothing here waits on, or slows, the shutter.
final class FrameSnapshot {
    private let queue = DispatchQueue(label: "klarity.snapshot", qos: .utility)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private var pending: ((CGImage?) -> Void)?   // lock

    /// The next frame, upright, longest side `maxSide`. `done` runs on the main thread.
    func request(maxSide: CGFloat = 768, _ done: @escaping (CGImage?) -> Void) {
        lock.lock()
        pending = { image in DispatchQueue.main.async { done(image) } }
        self.maxSide = maxSide
        lock.unlock()
    }

    private var maxSide: CGFloat = 768   // lock

    /// Every camera frame (video queue). Does nothing unless a picture was asked for.
    func consider(_ sampleBuffer: CMSampleBuffer, info: FrameInfo) {
        lock.lock()
        let done = pending
        pending = nil
        let side = maxSide
        lock.unlock()
        guard let done else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { done(nil); return }
        let context = context
        queue.async {
            let geometry = FrameGeometry(rotationAngle: info.rotationAngle)
            var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(geometry.visionOrientation)
            image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
            let k = min(1, side / max(image.extent.width, image.extent.height))
            if k < 1 { image = image.transformed(by: CGAffineTransform(scaleX: k, y: k)) }
            done(context.createCGImage(image, from: image.extent.integral))
        }
    }
}
