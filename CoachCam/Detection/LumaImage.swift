import CoreGraphics
import CoreVideo
import Foundation

/// A small upright brightness picture of the current view (for example 96 × 128 in portrait),
/// with summed-area tables so the average brightness or detail of any rectangle costs four
/// lookups. Used to hold a target on its place in the scene (image matching) and to judge
/// light and clutter. Pure; built from the camera frame in `LumaPlane.lumaImage`.
///
/// Coordinates are the usual upright view coordinates: 0–1, top-left origin.
struct LumaImage {
    let width: Int
    let height: Int
    /// Brightness 0–255, row-major, upright.
    let pixels: [Float]
    private let sum: [Double]        // (width+1) × (height+1)
    private let detailSum: [Double]  // Same for |dx| + |dy|.

    init(width: Int, height: Int, pixels: [Float]) {
        precondition(width > 1 && height > 1 && pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
        let w1 = width + 1
        var s = [Double](repeating: 0, count: w1 * (height + 1))
        var d = s
        for y in 0..<height {
            var row = 0.0, drow = 0.0
            for x in 0..<width {
                let v = pixels[y * width + x]
                let gx = x + 1 < width ? abs(pixels[y * width + x + 1] - v) : 0
                let gy = y + 1 < height ? abs(pixels[(y + 1) * width + x] - v) : 0
                row += Double(v)
                drow += Double(gx + gy)
                s[(y + 1) * w1 + x + 1] = s[y * w1 + x + 1] + row
                d[(y + 1) * w1 + x + 1] = d[y * w1 + x + 1] + drow
            }
        }
        sum = s
        detailSum = d
    }

    /// Pixel bounds of a normalized rect, clipped to the picture. nil if nothing is left.
    private func bounds(_ r: CGRect) -> (x0: Int, y0: Int, x1: Int, y1: Int)? {
        guard !r.isNull, r.minX.isFinite, r.minY.isFinite, r.maxX.isFinite, r.maxY.isFinite,
              r.maxX > -1, r.maxY > -1, r.minX < 2, r.minY < 2 else { return nil }
        let x0 = max(0, Int((r.minX * CGFloat(width)).rounded()))
        let y0 = max(0, Int((r.minY * CGFloat(height)).rounded()))
        var x1 = min(width, Int((r.maxX * CGFloat(width)).rounded()))
        var y1 = min(height, Int((r.maxY * CGFloat(height)).rounded()))
        // Very small rects still cover at least one pixel.
        if x1 <= x0, x0 < width, r.maxX > 0 { x1 = x0 + 1 }
        if y1 <= y0, y0 < height, r.maxY > 0 { y1 = y0 + 1 }
        guard x1 > x0, y1 > y0 else { return nil }
        return (x0, y0, x1, y1)
    }

    private func boxSum(_ table: [Double], _ b: (x0: Int, y0: Int, x1: Int, y1: Int)) -> Double {
        let w1 = width + 1
        return table[b.y1 * w1 + b.x1] - table[b.y0 * w1 + b.x1] - table[b.y1 * w1 + b.x0] + table[b.y0 * w1 + b.x0]
    }

    /// Average brightness (0–255) of `rect`. nil if the rect is off the picture.
    func mean(_ rect: CGRect) -> Double? {
        guard let b = bounds(rect) else { return nil }
        return boxSum(sum, b) / Double((b.x1 - b.x0) * (b.y1 - b.y0))
    }

    /// Average detail (brightness change between neighbouring pixels, 0–510) inside `rect`.
    func detail(_ rect: CGRect) -> Double? {
        guard let b = bounds(rect) else { return nil }
        return boxSum(detailSum, b) / Double((b.x1 - b.x0) * (b.y1 - b.y0))
    }

    /// `columns` × `rows` cell averages over `rect` (row-major). A cell whose centre is off the
    /// picture is nil.
    func cells(_ rect: CGRect, columns: Int, rows: Int) -> [Float?] {
        var out: [Float?] = []
        out.reserveCapacity(columns * rows)
        let cw = rect.width / CGFloat(columns), ch = rect.height / CGFloat(rows)
        for r in 0..<rows {
            for c in 0..<columns {
                let cell = CGRect(x: rect.minX + CGFloat(c) * cw, y: rect.minY + CGFloat(r) * ch, width: cw, height: ch)
                if cell.midX < 0 || cell.midX > 1 || cell.midY < 0 || cell.midY > 1 {
                    out.append(nil)
                } else {
                    out.append(mean(cell).map(Float.init))
                }
            }
        }
        return out
    }

    /// Builds an upright picture from a grid sampled in sensor orientation (row-major,
    /// `columns` × `rows`), turning it with `geometry`.
    static func upright(fromSensorGrid grid: [UInt8], columns: Int, rows: Int, geometry: FrameGeometry,
                        width: Int, height: Int) -> LumaImage {
        var pixels = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let u = CGPoint(x: (CGFloat(x) + 0.5) / CGFloat(width), y: (CGFloat(y) + 0.5) / CGFloat(height))
                let s = geometry.sensor(fromUpright: u)
                let sx = min(columns - 1, max(0, Int(s.x * CGFloat(columns))))
                let sy = min(rows - 1, max(0, Int(s.y * CGFloat(rows))))
                pixels[y * width + x] = Float(grid[sy * columns + sx])
            }
        }
        return LumaImage(width: width, height: height, pixels: pixels)
    }
}

extension LumaPlane {
    /// A small upright brightness picture of the frame: 96 × 128 in portrait (128 × 96 in
    /// landscape). Each pixel averages 2 × 2 samples of the full-resolution plane.
    func lumaImage(geometry: FrameGeometry, short: Int = 96, long: Int = 128) -> LumaImage? {
        let portrait = geometry.angle % 180 != 0
        // The sensor is landscape: its columns run along the long side.
        let columns = long, rows = short
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(buffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(buffer, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let p = base.assumingMemoryBound(to: UInt8.self)
        var grid = [UInt8](repeating: 0, count: columns * rows)
        for r in 0..<rows {
            let ya = min(height - 1, (r * 4 + 1) * height / (rows * 4))
            let yb = min(height - 1, (r * 4 + 3) * height / (rows * 4))
            for c in 0..<columns {
                let xa = min(width - 1, (c * 4 + 1) * width / (columns * 4))
                let xb = min(width - 1, (c * 4 + 3) * width / (columns * 4))
                let s = Int(p[ya * rowBytes + xa]) + Int(p[ya * rowBytes + xb]) + Int(p[yb * rowBytes + xa]) + Int(p[yb * rowBytes + xb])
                grid[r * columns + c] = UInt8(s / 4)
            }
        }
        return LumaImage.upright(fromSensorGrid: grid, columns: columns, rows: rows, geometry: geometry,
                                 width: portrait ? short : long, height: portrait ? long : short)
    }
}
