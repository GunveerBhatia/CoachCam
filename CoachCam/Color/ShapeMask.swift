import CoreGraphics
import Foundation

/// The real outline of a person or subject in a photo: a small coverage grid (0–1, upright,
/// top-left origin, row-major), taken from Vision's person or subject mask. Darkroom edits
/// and their scribbles follow it, so a lift lands on the person, not on an oval around them.
/// Pure; tested.
struct ShapeMask: Equatable {
    let width: Int
    let height: Int
    private(set) var values: [Float]

    init?(width: Int, height: Int, values: [Float]) {
        guard width > 1, height > 1, values.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.values = values.map { min(1, max(0, $0)) }
    }

    /// Share of the photo it covers (cells at least half in).
    var coverage: Double {
        Double(values.filter { $0 >= 0.5 }.count) / Double(values.count)
    }

    /// Too small or too big to be a subject (nothing found, or everything).
    var isUsable: Bool { coverage >= 0.01 && coverage <= 0.7 }

    /// The box around the cells at least half in (upright, 0–1). nil if there are none.
    var bounds: CGRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where values[y * width + x] >= 0.5 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return CGRect(x: CGFloat(minX) / CGFloat(width), y: CGFloat(minY) / CGFloat(height),
                      width: CGFloat(maxX - minX + 1) / CGFloat(width), height: CGFloat(maxY - minY + 1) / CGFloat(height))
    }

    /// Coverage at an upright point (smooth between cells, 0 outside the photo).
    func value(at p: CGPoint) -> Float {
        guard p.x >= 0, p.y >= 0, p.x <= 1, p.y <= 1 else { return 0 }
        let fx = min(CGFloat(width - 1), max(0, p.x * CGFloat(width) - 0.5))
        let fy = min(CGFloat(height - 1), max(0, p.y * CGFloat(height) - 0.5))
        let x0 = Int(fx), y0 = Int(fy)
        let x1 = min(width - 1, x0 + 1), y1 = min(height - 1, y0 + 1)
        let tx = Float(fx - CGFloat(x0)), ty = Float(fy - CGFloat(y0))
        let a = values[y0 * width + x0] * (1 - tx) + values[y0 * width + x1] * tx
        let b = values[y1 * width + x0] * (1 - tx) + values[y1 * width + x1] * tx
        return a * (1 - ty) + b * ty
    }

    /// A softened copy (box blur `radius` cells), so edits fade at the outline instead of
    /// cutting along it.
    func feathered(radius: Int = 1) -> ShapeMask {
        guard radius > 0 else { return self }
        var out = values
        for y in 0..<height {
            for x in 0..<width {
                var sum: Float = 0, n: Float = 0
                for dy in -radius...radius {
                    for dx in -radius...radius {
                        let xx = x + dx, yy = y + dy
                        guard xx >= 0, yy >= 0, xx < width, yy < height else { continue }
                        sum += values[yy * width + xx]; n += 1
                    }
                }
                out[y * width + x] = sum / n
            }
        }
        var copy = self
        copy.values = out
        return copy
    }

    /// Where the shape is along the row at height `y`, limited to `xs` (upright 0–1).
    /// nil if the row has nothing in it there.
    func span(atY y: CGFloat, within xs: ClosedRange<CGFloat>) -> ClosedRange<CGFloat>? {
        guard y >= 0, y <= 1 else { return nil }
        let row = min(height - 1, max(0, Int(y * CGFloat(height))))
        var lo: Int?, hi: Int?
        for x in 0..<width {
            let cx = (CGFloat(x) + 0.5) / CGFloat(width)
            guard xs.contains(cx), values[row * width + x] >= 0.5 else { continue }
            if lo == nil { lo = x }
            hi = x
        }
        guard let lo, let hi else { return nil }
        return (CGFloat(lo) + 0.5) / CGFloat(width)...(CGFloat(hi) + 0.5) / CGFloat(width)
    }
}
