import CoreGraphics
import Foundation

/// A small upright colour picture (about 48 × 64), values 0–1, for judging a photo: how bright,
/// how warm, how much skin, where the light is. Pure; tested.
struct ColorGrid: Equatable {
    let width: Int
    let height: Int
    var r: [Float]
    var g: [Float]
    var b: [Float]

    init(width: Int, height: Int, r: [Float], g: [Float], b: [Float]) {
        self.width = width
        self.height = height
        self.r = r
        self.g = g
        self.b = b
    }

    /// One colour everywhere.
    init(width: Int, height: Int, color: (Float, Float, Float)) {
        self.init(width: width, height: height, r: Array(repeating: color.0, count: width * height),
                  g: Array(repeating: color.1, count: width * height), b: Array(repeating: color.2, count: width * height))
    }

    var count: Int { width * height }

    func luma(_ i: Int) -> Float { 0.2126 * r[i] + 0.7152 * g[i] + 0.0722 * b[i] }

    /// Cell centre, 0–1.
    func point(_ i: Int) -> CGPoint {
        CGPoint(x: (CGFloat(i % width) + 0.5) / CGFloat(width), y: (CGFloat(i / width) + 0.5) / CGFloat(height))
    }

    /// Skin-like colour (any skin tone: hue between red and yellow, moderately saturated,
    /// not too dark). Used to protect skin, never to judge it.
    func isSkin(_ i: Int) -> Bool {
        let (rr, gg, bb) = (r[i], g[i], b[i])
        guard rr > gg, gg > bb, rr > 0.12 else { return false }
        let maxC = rr, minC = bb
        let sat = (maxC - minC) / maxC
        guard sat > 0.2, sat < 0.7 else { return false }
        let hue = 60 * (gg - bb) / (maxC - minC)   // 0 = red, 60 = yellow.
        return hue > 8 && hue < 50
    }

    /// From a picture (drawn small; sRGB).
    static func from(_ image: CGImage, width: Int = 48, height: Int = 64) -> ColorGrid? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn: Bool = bytes.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var r = [Float](), g = [Float](), b = [Float]()
        r.reserveCapacity(width * height); g.reserveCapacity(width * height); b.reserveCapacity(width * height)
        // CGContext rows start at the top in memory.
        for i in 0..<(width * height) {
            r.append(Float(bytes[i * 4]) / 255)
            g.append(Float(bytes[i * 4 + 1]) / 255)
            b.append(Float(bytes[i * 4 + 2]) / 255)
        }
        return ColorGrid(width: width, height: height, r: r, g: g, b: b)
    }
}

/// What a photo is like, in numbers.
struct PhotoStats: Equatable {
    var meanLuma: Double
    var low: Double          // 2nd percentile.
    var high: Double         // 98th percentile.
    var contrast: Double     // 90th − 10th percentile.
    var clipped: Double      // Share of near-white.
    var crushed: Double      // Share of near-black.
    var warmth: Double       // Mean red − blue.
    var greenMagenta: Double // Mean green − (red + blue) / 2.
    var saturation: Double   // Mean (max − min).
    var skin: Double         // Share of skin-like cells.

    init(_ grid: ColorGrid) {
        let n = max(1, grid.count)
        var lumas = [Float](), sumL = 0.0, warm = 0.0, gm = 0.0, sat = 0.0, skin = 0
        lumas.reserveCapacity(n)
        for i in 0..<grid.count {
            let l = grid.luma(i)
            lumas.append(l)
            sumL += Double(l)
            warm += Double(grid.r[i] - grid.b[i])
            gm += Double(grid.g[i] - (grid.r[i] + grid.b[i]) / 2)
            sat += Double(max(grid.r[i], grid.g[i], grid.b[i]) - min(grid.r[i], grid.g[i], grid.b[i]))
            if grid.isSkin(i) { skin += 1 }
        }
        lumas.sort()
        func pct(_ p: Double) -> Double {
            lumas.isEmpty ? 0 : Double(lumas[min(lumas.count - 1, Int(p * Double(lumas.count - 1)))])
        }
        meanLuma = sumL / Double(n)
        low = pct(0.02)
        high = pct(0.98)
        contrast = pct(0.9) - pct(0.1)
        clipped = Double(lumas.filter { $0 > 0.97 }.count) / Double(n)
        crushed = Double(lumas.filter { $0 < 0.03 }.count) / Double(n)
        warmth = warm / Double(n)
        greenMagenta = gm / Double(n)
        saturation = sat / Double(n)
        self.skin = Double(skin) / Double(n)
    }
}
