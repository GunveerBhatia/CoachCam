import CoreGraphics
import CoreText
import Foundation

/// The picture the on-device model looks at: the camera view with each candidate frame drawn
/// as a box and a big number (1, 2, 3…). The model answers with a number, never coordinates.
enum ModelSketch {
    /// Where a frame's number badge goes (pixel centre, top-left origin): just inside its
    /// top-left corner, kept inside the picture and off the other badges.
    static func badgeCentres(for rects: [CGRect], size: CGSize, radius: CGFloat) -> [CGPoint] {
        var out: [CGPoint] = []
        for r in rects {
            var c = CGPoint(x: r.minX * size.width + radius * 1.3, y: r.minY * size.height + radius * 1.3)
            c.x = min(max(c.x, radius + 2), size.width - radius - 2)
            c.y = min(max(c.y, radius + 2), size.height - radius - 2)
            // Off the earlier badges (frames often share a corner): step down.
            var tries = 0
            while tries < 6, out.contains(where: { hypot($0.x - c.x, $0.y - c.y) < radius * 2.2 }) {
                c.y = min(size.height - radius - 2, c.y + radius * 2.4)
                if c.y >= size.height - radius - 2 { c.x = min(size.width - radius - 2, c.x + radius * 2.4) }
                tries += 1
            }
            out.append(c)
        }
        return out
    }

    /// The view with the frames numbered from 1 (rects upright 0–1). nil if it can't draw.
    static func numbered(_ image: CGImage, frames: [CGRect]) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 8, h > 8, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let size = CGSize(width: w, height: h)
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
        // Draw with a top-left origin, like the frames.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        let line = max(2, CGFloat(min(w, h)) / 160)
        let radius = max(10, CGFloat(min(w, h)) / 22)
        for r in frames {
            let box = CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
                .insetBy(dx: line, dy: line)
            ctx.setLineWidth(line * 2.2)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.8))
            ctx.stroke(box)
            ctx.setLineWidth(line)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0.85, blue: 0, alpha: 1))
            ctx.stroke(box)
        }
        for (i, c) in badgeCentres(for: frames, size: size, radius: radius).enumerated() {
            let disc = CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0.85, blue: 0, alpha: 1))
            ctx.fillEllipse(in: disc)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
            ctx.setLineWidth(line)
            ctx.strokeEllipse(in: disc)
            drawNumber(i + 1, at: c, size: radius * 1.3, in: ctx)
        }
        return ctx.makeImage()
    }

    private static func drawNumber(_ n: Int, at c: CGPoint, size: CGFloat, in ctx: CGContext) {
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attrs: [CFString: Any] = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 0, alpha: 1)]
        guard let text = CFAttributedStringCreate(nil, "\(n)" as CFString, attrs as CFDictionary) else { return }
        let ctLine = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(ctLine, .useGlyphPathBounds)
        ctx.saveGState()
        // Text draws upright in a bottom-left system: flip back around the badge.
        ctx.translateBy(x: c.x, y: c.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(ctLine, ctx)
        ctx.restoreGState()
    }
}
