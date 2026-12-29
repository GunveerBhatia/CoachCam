import Foundation
import ImageIO

/// Carries a photo's details (location, date, camera, lens, exposure) over to an edited copy.
/// The copy's pixels are already upright, so its orientation is set to "up".
enum PhotoMetadata {
    /// Details worth keeping from the original.
    private static let kept: [CFString] = [
        kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
        kCGImagePropertyExifAuxDictionary, kCGImagePropertyIPTCDictionary, kCGImagePropertyMakerAppleDictionary
    ]

    /// The properties to write on the copy: the original's details, upright, without its size.
    static func properties(from original: [CFString: Any]) -> [CFString: Any] {
        var out: [CFString: Any] = [:]
        for key in kept { if let v = original[key] { out[key] = v } }
        if var tiff = out[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            out[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = out[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif.removeValue(forKey: kCGImagePropertyExifPixelXDimension)
            exif.removeValue(forKey: kCGImagePropertyExifPixelYDimension)
            out[kCGImagePropertyExifDictionary] = exif
        }
        out[kCGImagePropertyOrientation] = 1
        return out
    }

    /// `edited` with `original`'s details, or nil (with a log line saying why).
    static func copying(from original: Data, into edited: Data, quality: Double = 0.92) -> Data? {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              let originalProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            Log.warn("Edit: couldn't read the original's details")
            return nil
        }
        guard let editedSource = CGImageSourceCreateWithData(edited as CFData, nil),
              let type = CGImageSourceGetType(editedSource) else {
            Log.warn("Edit: couldn't read the edited copy")
            return nil
        }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type, 1, nil) else {
            Log.warn("Edit: couldn't write the copy with details")
            return nil
        }
        var props = properties(from: originalProps)
        props[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImageFromSource(destination, editedSource, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            Log.warn("Edit: couldn't finish the copy with details")
            return nil
        }
        return out as Data
    }
}
