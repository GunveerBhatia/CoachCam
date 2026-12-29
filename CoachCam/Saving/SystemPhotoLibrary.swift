import ImageIO
import Photos
import UIKit

/// Carries the new item's identifier out of Photos' change block.
private final class IDBox: @unchecked Sendable { var value: String? }

/// The real Photos app. Uses "add only" access, which is all the app needs.
final class SystemPhotoLibrary: PhotoLibraryWriting {
    var access: PhotoAccess {
        Self.access(from: PHPhotoLibrary.authorizationStatus(for: .addOnly))
    }

    /// Shows the iOS prompt (only the first time) and returns the answer.
    @MainActor
    func requestAccess() async -> PhotoAccess {
        Self.access(from: await PHPhotoLibrary.requestAuthorization(for: .addOnly))
    }

    func saveImage(at url: URL) async throws {
        _ = try await saveImageReturningID(at: url)
    }

    func saveImageReturningID(at url: URL) async throws -> String? {
        let id = IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false            // The store deletes its copy after this succeeds.
            options.originalFilename = url.lastPathComponent
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: url, options: options)
            id.value = request.placeholderForCreatedAsset?.localIdentifier
        }
        return id.value
    }

    func saveFramed(original url: URL, framed: Data, frame: CGRect) async throws {
        _ = try await saveFramedReturningID(original: url, framed: framed, frame: frame)
    }

    func saveFramedReturningID(original url: URL, framed: Data, frame: CGRect) async throws -> String? {
        guard let adjustment = FrameRenderer.adjustmentPlist(frame: frame, bundleID: Bundle.main.bundleIdentifier ?? "com.gunveer.coachcam") else {
            throw NSError(domain: "Klarity", code: 1, userInfo: [NSLocalizedDescriptionKey: "Couldn't describe the frame for Photos"])
        }
        let id = IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false            // The store deletes its copy after this succeeds.
            options.originalFilename = url.lastPathComponent
            // Original (what Revert returns to) + the framed version shown + the edit's description.
            request.addResource(with: .photo, fileURL: url, options: options)
            request.addResource(with: .fullSizePhoto, data: framed, options: nil)
            request.addResource(with: .adjustmentData, data: adjustment, options: nil)
            id.value = request.placeholderForCreatedAsset?.localIdentifier
        }
        return id.value
    }

    static func access(from status: PHAuthorizationStatus) -> PhotoAccess {
        switch status {
        case .authorized, .limited: return .allowed
        case .notDetermined: return .notAsked
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    /// Plain words for Settings.
    static var statusText: String {
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited: return "Allowed"
        case .notDetermined: return "Not asked yet"
        case .denied: return "Off"
        case .restricted: return "Blocked by Screen Time"
        @unknown default: return "Unknown"
        }
    }
}

enum ImageUtil {
    /// A small, correctly rotated preview of a photo file's data.
    static func thumbnail(from data: Data, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
