import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes the framed photo from the original photo file: turns it upright, crops it to the
/// frame and encodes a high-quality JPEG, keeping the original's metadata (date, camera,
/// location if any). The original file is never changed.
enum FrameRenderer {
    /// Identifies Klarity's frame edit inside Photos (used for Revert).
    static let formatIdentifier = "com.gunveer.coachcam.frame"
    static let formatVersion = "1"

    struct Rendered {
        let data: Data
        let width: Int
        let height: Int
    }

    static func render(_ original: Data, frame: CGRect, quality: CGFloat = 0.93) -> Rendered? {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }

        // Full-size, upright (orientation applied) copy of the photo.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let pixels = FrameComposer.pixelRect(frame, in: CGSize(width: upright.width, height: upright.height))
        guard pixels.width >= 16, pixels.height >= 16, let cropped = upright.cropping(to: pixels) else { return nil }

        var metadata = properties
        metadata[kCGImagePropertyOrientation] = 1
        metadata.removeValue(forKey: kCGImagePropertyPixelWidth)
        metadata.removeValue(forKey: kCGImagePropertyPixelHeight)
        if var tiff = metadata[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            metadata[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = metadata[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = cropped.width
            exif[kCGImagePropertyExifPixelYDimension] = cropped.height
            metadata[kCGImagePropertyExifDictionary] = exif
        }
        metadata[kCGImageDestinationLossyCompressionQuality] = quality

        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cropped, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return Rendered(data: out as Data, width: cropped.width, height: cropped.height)
    }

    /// What Photos stores with the edit so Revert can bring back the original.
    /// Same layout Photos itself uses for an edit's adjustment data.
    static func adjustmentPlist(frame: CGRect, bundleID: String, date: Date = Date()) -> Data? {
        let edit: [String: Any] = ["frame": [frame.minX, frame.minY, frame.width, frame.height]]
        guard let editData = try? JSONSerialization.data(withJSONObject: edit) else { return nil }
        let plist: [String: Any] = [
            "adjustmentBaseVersion": 0,
            "adjustmentData": editData,
            "adjustmentEditorBundleID": bundleID,
            "adjustmentFormatIdentifier": formatIdentifier,
            "adjustmentFormatVersion": formatVersion,
            "adjustmentRenderTypes": 0,
            "adjustmentTimestamp": date
        ]
        return try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }

    /// Reads a frame back from the edit data (for tests and the debug screen).
    static func frame(fromEditData data: Data) -> CGRect? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = object["frame"] as? [Double], values.count == 4 else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
}
