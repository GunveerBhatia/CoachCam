import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

/// Applies looks and Darkroom edits with Core Image (on the GPU when there is one).
/// The same code renders the quick preview and the full-size photo that gets saved.
enum PhotoRenderer {
    static let context = CIContext(options: [.cacheIntermediates: false])

    // MARK: Looks

    static func apply(_ p: LookParams, to input: CIImage) -> CIImage {
        var img = input
        let extent = input.extent
        if p.exposure != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = img
            f.ev = Float(p.exposure)
            img = f.outputImage ?? img
        }
        if p.highlights < 0.999 || p.shadows > 0.001 {
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = img
            f.highlightAmount = Float(p.highlights)
            f.shadowAmount = Float(p.shadows)
            img = f.outputImage ?? img
        }
        if p.warmth != 0 || p.tint != 0 {
            let f = CIFilter.colorMatrix()
            f.inputImage = img
            f.rVector = CIVector(x: CGFloat(1 + p.warmth + p.tint * 0.5), y: 0, z: 0, w: 0)
            f.gVector = CIVector(x: 0, y: CGFloat(1 - p.tint), z: 0, w: 0)
            f.bVector = CIVector(x: 0, y: 0, z: CGFloat(1 - p.warmth + p.tint * 0.5), w: 0)
            f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            f.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            img = f.outputImage ?? img
        }
        if p.vibrance != 0 {
            let f = CIFilter.vibrance()
            f.inputImage = img
            f.amount = Float(p.vibrance)
            img = f.outputImage ?? img
        }
        if p.saturation != 1 {
            let f = CIFilter.colorControls()
            f.inputImage = img
            f.contrast = 1
            f.saturation = Float(p.saturation)
            f.brightness = 0
            img = f.outputImage ?? img
        }
        // Curves and fade work on gamma-encoded values (as the eye sees them), not linear light:
        // a fade of 0.04 is a 4% lift of black, not 20%.
        if p.contrast != 1 || p.fade > 0 {
            let toGamma = CIFilter.linearToSRGBToneCurve()
            toGamma.inputImage = img
            img = toGamma.outputImage ?? img
            if p.contrast != 1 {
                // A gentle S-curve with fixed ends: more contrast without crushing black or
                // clipping white.
                let o = CGFloat(max(-0.08, min(0.08, (p.contrast - 1) * 0.4)))
                let f = CIFilter.toneCurve()
                f.inputImage = img
                f.point0 = CGPoint(x: 0, y: 0)
                f.point1 = CGPoint(x: 0.25, y: 0.25 - o)
                f.point2 = CGPoint(x: 0.5, y: 0.5)
                f.point3 = CGPoint(x: 0.75, y: 0.75 + o)
                f.point4 = CGPoint(x: 1, y: 1)
                img = f.outputImage ?? img
            }
            if p.fade > 0 {
                let fade = min(0.04, p.fade)
                let k = CGFloat(1 - fade), b = CGFloat(fade)
                let f = CIFilter.colorMatrix()
                f.inputImage = img
                f.rVector = CIVector(x: k, y: 0, z: 0, w: 0)
                f.gVector = CIVector(x: 0, y: k, z: 0, w: 0)
                f.bVector = CIVector(x: 0, y: 0, z: k, w: 0)
                f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
                f.biasVector = CIVector(x: b, y: b, z: b, w: 0)
                img = f.outputImage ?? img
            }
            let toLinear = CIFilter.sRGBToneCurveToLinear()
            toLinear.inputImage = img
            img = toLinear.outputImage ?? img
        }
        return img.cropped(to: extent)
    }

    // MARK: Darkroom

    /// The edits (upright 0–1 areas, top-left origin) on a picture of any size.
    static func apply(_ edits: [AreaEdit], to input: CIImage) -> CIImage {
        let extent = input.extent
        var img = input
        for e in edits {
            guard let mask = mask(for: e, extent: extent) else { continue }
            var adjusted = img
            if e.stops != 0 {
                let f = CIFilter.exposureAdjust()
                f.inputImage = adjusted
                f.ev = Float(e.stops)
                adjusted = f.outputImage ?? adjusted
            }
            if e.warmth != 0 {
                let f = CIFilter.colorMatrix()
                f.inputImage = adjusted
                f.rVector = CIVector(x: CGFloat(1 + e.warmth), y: 0, z: 0, w: 0)
                f.gVector = CIVector(x: 0, y: 1, z: 0, w: 0)
                f.bVector = CIVector(x: 0, y: 0, z: CGFloat(1 - e.warmth), w: 0)
                f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
                f.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
                adjusted = f.outputImage ?? adjusted
            }
            if e.clarity > 0 {
                let f = CIFilter.unsharpMask()
                f.inputImage = adjusted
                f.radius = Float(max(extent.width, extent.height) / 60)
                f.intensity = Float(e.clarity * 0.6)
                adjusted = f.outputImage ?? adjusted
            }
            let blend = CIFilter.blendWithMask()
            blend.inputImage = adjusted.cropped(to: extent)
            blend.backgroundImage = img
            blend.maskImage = mask
            img = (blend.outputImage ?? img).cropped(to: extent)
        }
        return img
    }

    /// The mask (white = edited) matching `AreaEdit.weight`: the real outline when the edit
    /// follows one, else a soft oval.
    static func mask(for e: AreaEdit, extent: CGRect) -> CIImage? {
        guard let shape = e.shape, let outline = shapeImage(shape, extent: extent) else { return ovalMask(for: e, extent: extent) }
        switch e.shapeUse {
        case .inside:
            // The outline, only within (a little around) the edit's box.
            let w = extent.width, h = extent.height
            let box = CGRect(x: extent.minX + e.area.minX * w, y: extent.minY + (1 - e.area.maxY) * h,
                             width: e.area.width * w, height: e.area.height * h)
            let soft = max(w, h) * 0.025
            let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: box.intersection(extent.insetBy(dx: -soft * 4, dy: -soft * 4)))
            let black = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: extent.insetBy(dx: -soft * 4, dy: -soft * 4))
            let boxMask = white.composited(over: black).applyingGaussianBlur(sigma: Double(soft)).cropped(to: extent)
            return multiply(outline, boxMask)?.cropped(to: extent)
        case .avoid:
            guard let oval = ovalMask(for: e, extent: extent) else { return nil }
            return multiply(oval, outline.applyingFilter("CIColorInvert"))?.cropped(to: extent)
        }
    }

    private static func multiply(_ a: CIImage, _ b: CIImage) -> CIImage? {
        let f = CIFilter.multiplyCompositing()
        f.inputImage = a
        f.backgroundImage = b
        return f.outputImage
    }

    /// The outline grid as a soft grey picture covering `extent`.
    static func shapeImage(_ shape: ShapeMask, extent: CGRect) -> CIImage? {
        var bytes = [UInt8](repeating: 0, count: shape.width * shape.height * 4)
        for i in 0..<(shape.width * shape.height) {
            let v = UInt8(max(0, min(255, shape.values[i] * 255)))
            bytes[i * 4] = v; bytes[i * 4 + 1] = v; bytes[i * 4 + 2] = v; bytes[i * 4 + 3] = 255
        }
        // CIImage(bitmapData:) reads the first row as the top of the picture.
        let small = CIImage(bitmapData: Data(bytes), bytesPerRow: shape.width * 4,
                            size: CGSize(width: shape.width, height: shape.height), format: .RGBA8, colorSpace: nil)
        let sx = extent.width / CGFloat(shape.width), sy = extent.height / CGFloat(shape.height)
        let scaled = small.clampedToExtent().samplingLinear()
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        // Soften the cell steps so the edit fades at the outline.
        return scaled.applyingGaussianBlur(sigma: Double(max(sx, sy) * 0.6)).cropped(to: extent)
    }

    /// A soft elliptical mask (white = edited).
    static func ovalMask(for e: AreaEdit, extent: CGRect) -> CIImage? {
        // Core Image's origin is bottom-left.
        let w = extent.width, h = extent.height
        let cx = extent.minX + e.area.midX * w
        let cy = extent.minY + (1 - e.area.midY) * h
        let rx = max(1, e.area.width / 2 * w), ry = max(1, e.area.height / 2 * h)
        let radial = CIFilter.radialGradient()
        radial.center = CGPoint(x: 0, y: 0)
        radial.radius0 = Float(rx * 0.5)
        radial.radius1 = Float(rx)
        radial.color0 = e.inverted ? CIColor(red: 0, green: 0, blue: 0) : CIColor(red: 1, green: 1, blue: 1)
        radial.color1 = e.inverted ? CIColor(red: 1, green: 1, blue: 1) : CIColor(red: 0, green: 0, blue: 0)
        guard let circle = radial.outputImage else { return nil }
        let ellipse = circle
            .transformed(by: CGAffineTransform(scaleX: 1, y: ry / rx))
            .transformed(by: CGAffineTransform(translationX: cx, y: cy))
        return ellipse.cropped(to: extent)
    }

    // MARK: Output

    static func cgImage(_ image: CIImage) -> CGImage? {
        context.createCGImage(image, from: image.extent)
    }

    /// Full-size JPEG of the edited photo (orientation applied).
    static func jpeg(_ image: CIImage) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return context.jpegRepresentation(of: image, colorSpace: space,
                                          options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.92])
    }

    /// The photo file, upright.
    static func image(from data: Data) -> CIImage? {
        CIImage(data: data, options: [.applyOrientationProperty: true])
    }

    /// A smaller copy for fast previews (longest side `maxSide`).
    static func scaled(_ image: CIImage, maxSide: CGFloat) -> CIImage {
        let side = max(image.extent.width, image.extent.height)
        guard side > maxSide else { return image }
        let k = maxSide / side
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = image
        f.scale = Float(k)
        f.aspectRatio = 1
        guard let out = f.outputImage else { return image }
        return out.transformed(by: CGAffineTransform(translationX: -out.extent.minX, y: -out.extent.minY))
    }
}
