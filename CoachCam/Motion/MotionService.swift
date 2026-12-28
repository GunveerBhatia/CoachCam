import CoreMotion
import Foundation

/// Reads the gyro and gravity: how fast the phone is turning (for "steady") and how far it
/// is from level (for landscapes). Thread-safe snapshot; nothing is published to SwiftUI.
final class MotionService {
    struct Snapshot {
        /// Smoothed rotation speed, rad/s. Below ~0.1 = steady.
        var rotationRate: Double = 0
        /// Degrees away from level (portrait or landscape, whichever is closer).
        var levelError: Double = 0
        var isAvailable = false
        /// Total turn since start, radians, about the phone's own x and y axes (unsmoothed).
        /// Take the difference between two snapshots to know how far it turned in between.
        var turnX: Double = 0
        var turnY: Double = 0
    }

    private var lastTimestamp: TimeInterval?

    private let manager = CMMotionManager()
    private let queue = OperationQueue()
    private let lock = NSLock()
    private var current = Snapshot()

    var snapshot: Snapshot {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        queue.maxConcurrentOperationCount = 1
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard let self else { return }
            if let error {
                Log.warn("Motion error: \(error.localizedDescription)")
                return
            }
            guard let motion else { return }
            let r = motion.rotationRate
            let rate = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
            let level = ImageMetrics.levelError(gravityX: motion.gravity.x, gravityY: motion.gravity.y)
            self.lock.lock()
            if let last = self.lastTimestamp {
                let dt = min(0.1, max(0, motion.timestamp - last))
                self.current.turnX += r.x * dt
                self.current.turnY += r.y * dt
            }
            self.lastTimestamp = motion.timestamp
            self.current.rotationRate += (rate - self.current.rotationRate) * 0.16   // Same smoothing as 0.3 at 30 Hz.
            self.current.levelError += (level - self.current.levelError) * 0.16
            self.current.isAvailable = true
            self.lock.unlock()
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        lock.lock(); lastTimestamp = nil; lock.unlock()
    }
}
