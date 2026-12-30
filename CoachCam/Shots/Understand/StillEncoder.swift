import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The one still sent to Gemini: long side 768 px, JPEG quality 0.7, in memory only.
/// It is drawn fresh from pixels (no source properties are copied), and any APP1/APP13
/// segment ImageIO might add is stripped, so it carries no EXIF, GPS, XMP or IPTC.
enum StillEncoder {
    static let longSide = 768
    static let quality = 0.7

    /// The image scaled so its long side is at most `longSide` (never enlarged), sRGB 8-bit.
    static func scaled(_ image: CGImage, longSide: Int = StillEncoder.longSide) -> CGImage? {
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return nil }
        let s = min(1, Double(longSide) / Double(max(w, h)))
        let tw = max(1, Int((Double(w) * s).rounded())), th = max(1, Int((Double(h) * s).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: tw, height: th, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: tw, height: th))
        return ctx.makeImage()
    }

    /// JPEG bytes of the scaled image, or nil if it can't be encoded.
    static func jpeg(_ image: CGImage, longSide: Int = StillEncoder.longSide) -> Data? {
        guard let small = scaled(image, longSide: longSide) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        // Only the compression quality: no properties dictionary from any source.
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return stripMetadata(out as Data)
    }

    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// A camera buffer turned upright (`orientation` as the camera reports it), then encoded.
    static func jpeg(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation = .right,
                     longSide: Int = StillEncoder.longSide) -> Data? {
        guard let cg = cgImage(buffer, orientation: orientation) else { return nil }
        return jpeg(cg, longSide: longSide)
    }

    static func cgImage(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation = .right) -> CGImage? {
        let ci = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        return ciContext.createCGImage(ci, from: ci.extent)
    }

    /// Drops APP1 (EXIF, XMP) and APP13 (IPTC) segments from a JPEG; everything else is kept.
    static func stripMetadata(_ data: Data) -> Data {
        let b = [UInt8](data)
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return data }
        var out: [UInt8] = [0xFF, 0xD8]
        var i = 2
        while i + 3 < b.count, b[i] == 0xFF {
            let marker = b[i + 1]
            if marker == 0xDA { break }   // Start of scan: the rest is image data.
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard len >= 2, i + 2 + len <= b.count else { return data }
            if marker != 0xE1, marker != 0xED { out.append(contentsOf: b[i ..< i + 2 + len]) }
            i += 2 + len
        }
        out.append(contentsOf: b[i...])
        return Data(out)
    }

    /// Marker bytes of every segment before the image data (tests).
    static func segmentMarkers(_ data: Data) -> [UInt8] {
        let b = [UInt8](data)
        var markers: [UInt8] = []
        var i = 2
        while i + 3 < b.count, b[i] == 0xFF {
            let marker = b[i + 1]
            markers.append(marker)
            if marker == 0xDA { break }
            i += 2 + (Int(b[i + 2]) << 8 | Int(b[i + 3]))
        }
        return markers
    }
}
