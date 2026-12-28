import CoreGraphics
import Foundation

/// Small, pure image measurements used by Auto. All take plain 8-bit grey pixels so they
/// can be unit-tested without a camera.
enum ImageMetrics {
    /// Sharpness: variance of the Laplacian (edge strength). Higher = sharper.
    /// Blur (from shake or motion) lowers it a lot; compare values from the same scene.
    static func sharpness(gray: [UInt8], width: Int, height: Int) -> Double {
        guard width >= 3, height >= 3, gray.count >= width * height else { return 0 }
        var sum = 0.0
        var sumSquares = 0.0
        var count = 0.0
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let center = Int(gray[row + x]) * 4
                let around = Int(gray[row + x - 1]) + Int(gray[row + x + 1])
                    + Int(gray[row - width + x]) + Int(gray[row + width + x])
                let laplacian = Double(around - center)
                sum += laplacian
                sumSquares += laplacian * laplacian
                count += 1
            }
        }
        let mean = sum / count
        return sumSquares / count - mean * mean
    }

    /// "Difference hash": a 64-bit fingerprint of a 9×8 grey thumbnail. Similar pictures
    /// give fingerprints that differ in only a few bits.
    static func fingerprint(gray9x8: [UInt8]) -> UInt64 {
        guard gray9x8.count >= 72 else { return 0 }
        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 where gray9x8[y * 9 + x] < gray9x8[y * 9 + x + 1] {
                hash |= UInt64(1) << UInt64(y * 8 + x)
            }
        }
        return hash
    }

    /// Number of differing bits (0 = same picture, 64 = opposite).
    static func distance(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    /// Eye openness from one eye's outline points: height ÷ width. Open eyes are roughly
    /// 0.25–0.4, closed eyes under about 0.15.
    static func eyeOpenness(_ points: [CGPoint]) -> Double? {
        guard points.count >= 4,
              let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX - minX > 0 else { return nil }
        return Double((maxY - minY) / (maxX - minX))
    }

    /// Open if the average of both eyes is above the threshold; nil if unknown.
    static func eyesOpen(left: [CGPoint], right: [CGPoint], threshold: Double = 0.2) -> Bool? {
        let values = [eyeOpenness(left), eyeOpenness(right)].compactMap { $0 }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count) >= threshold
    }

    /// How far the phone is from level, in degrees, using gravity (x, y in the device frame).
    /// 0 = perfectly level in portrait or landscape, whichever is closer.
    static func levelError(gravityX: Double, gravityY: Double) -> Double {
        guard abs(gravityX) + abs(gravityY) > 0.2 else { return 0 }   // Pointing up/down: no horizon.
        let roll = atan2(gravityX, -gravityY) * 180 / .pi
        let nearest = (roll / 90).rounded() * 90
        return abs(roll - nearest)
    }
}
