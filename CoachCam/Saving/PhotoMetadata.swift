import Foundation
import ImageIO

/// Carries a photo's details (location, date, camera, lens, exposure) over to an edited copy.
/// The copy's pixels are already upright, so its orientation is set to "up". The pixels
/// themselves are copied as they are (no second compression).
enum PhotoMetadata {
    /// `edited` with `original`'s details, or nil if either can't be read.
    static func copying(from original: Data, into edited: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let mutable = CGImageMetadataCreateMutableCopy(metadata),
              let editedSource = CGImageSourceCreateWithData(edited as CFData, nil),
              let type = CGImageSourceGetType(editedSource) else { return nil }
        CGImageMetadataSetValueMatchingImageProperty(mutable, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation,
                                                     NSNumber(value: 1))
        if let props = CGImageSourceCopyPropertiesAtIndex(editedSource, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            CGImageMetadataSetValueMatchingImageProperty(mutable, kCGImagePropertyExifDictionary, kCGImagePropertyExifPixelXDimension,
                                                         NSNumber(value: w))
            CGImageMetadataSetValueMatchingImageProperty(mutable, kCGImagePropertyExifDictionary, kCGImagePropertyExifPixelYDimension,
                                                         NSNumber(value: h))
        }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type, 1, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageDestinationMetadata: mutable,
            kCGImageDestinationMergeMetadata: true,
            kCGImageDestinationOrientation: NSNumber(value: 1)
        ]
        var error: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(destination, editedSource, options as CFDictionary, &error) else {
            if let e = error?.takeRetainedValue() { Log.warn("Edit: couldn't copy photo details: \(e.localizedDescription)") }
            return nil
        }
        return out as Data
    }
}
