import CoreGraphics
import Foundation

/// Turns how far the phone turned (gyro, radians about the phone's own x and y axes) into how
/// far the picture shifted (view units), so a subject can be followed through blur and brief
/// blocking.
///
/// The basic geometry: turning by an angle shifts the picture by about angle ÷ field of view.
/// Which way depends on how the phone is held and which camera is used, so the gain for each
/// axis also calibrates itself while tracking is good: it compares the shift the gyro predicts
/// with the shift the tracker actually saw (least squares, sign included). Until it has seen
/// enough motion it uses the geometry for portrait and nothing for other orientations.
///
/// Pure logic, covered by unit tests.
struct GyroShift {
    /// Least-squares sums for each axis: Σ(observed × predicted), Σ(predicted²).
    private var sumOP: (x: Double, y: Double) = (0, 0)
    private var sumPP: (x: Double, y: Double) = (0, 0)
    private var defaultGain: (x: Double, y: Double) = (1, 1)
    /// Calibrated once this much predicted motion has been seen.
    var enoughMotion = 0.02

    /// `angle`: the camera's rotation (90 = portrait). Portrait geometry is known; other
    /// orientations start at 0 and learn.
    init(angle: Int = 90) {
        switch angle {
        case 90: defaultGain = (1, 1)
        case 270: defaultGain = (-1, -1)
        default: defaultGain = (0, 0)
        }
    }

    /// The unscaled shift for a turn of (rx, ry) radians, given the view's field of view
    /// (radians, upright width and height). Before gain.
    static func raw(rx: Double, ry: Double, fovX: Double, fovY: Double, angle: Int) -> (dx: Double, dy: Double) {
        guard fovX > 0.01, fovY > 0.01 else { return (0, 0) }
        if angle % 180 == 0 {
            // Landscape: the phone's axes are swapped relative to the picture.
            return (rx / fovX, ry / fovY)
        }
        return (ry / fovX, rx / fovY)
    }

    var gain: (x: Double, y: Double) {
        (sumPP.x > enoughMotion * enoughMotion ? clamp(sumOP.x / sumPP.x) : defaultGain.x,
         sumPP.y > enoughMotion * enoughMotion ? clamp(sumOP.y / sumPP.y) : defaultGain.y)
    }

    func shift(raw: (dx: Double, dy: Double)) -> (dx: CGFloat, dy: CGFloat) {
        let g = gain
        return (CGFloat(raw.dx * g.x), CGFloat(raw.dy * g.y))
    }

    /// While tracking is good: the tracker saw the subject move by `observed`, the gyro
    /// predicted `raw`. Only clear turns count (small ones are mostly noise and subject motion).
    mutating func learn(raw: (dx: Double, dy: Double), observed: (dx: Double, dy: Double)) {
        if abs(raw.dx) > 0.004 {
            sumOP.x += observed.dx * raw.dx
            sumPP.x += raw.dx * raw.dx
        }
        if abs(raw.dy) > 0.004 {
            sumOP.y += observed.dy * raw.dy
            sumPP.y += raw.dy * raw.dy
        }
    }

    private func clamp(_ g: Double) -> Double { max(-1.6, min(1.6, g)) }
}
