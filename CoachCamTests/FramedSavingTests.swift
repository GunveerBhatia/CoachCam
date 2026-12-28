import ImageIO
import Photos
import UniformTypeIdentifiers
import XCTest
@testable import CoachCam

/// Test photos made in code (no licence needed): four coloured quarters, so a crop's content
/// can be checked by its colours.
enum TestImages {
    /// 600 × 800 portrait JPEG: top-left red, top-right green, bottom-left blue, bottom-right white.
    static func quarters(width: Int = 600, height: Int = 800) -> Data {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Core Graphics' origin is bottom-left.
        let w = CGFloat(width), h = CGFloat(height)
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: h / 2, width: w / 2, height: h / 2))
        ctx.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1)); ctx.fill(CGRect(x: w / 2, y: h / 2, width: w / 2, height: h / 2))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h / 2))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h / 2))
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    static func size(_ data: Data) -> CGSize? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: w, height: h)
    }

    /// Average colour of a decoded image (r, g, b in 0–1).
    static func averageColor(_ data: Data) -> (Double, Double, Double)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (Double(p[0]) / 255, Double(p[1]) / 255, Double(p[2]) / 255)
    }
}

final class FrameRendererTests: XCTestCase {
    func testCropHasTheFrameSizeAndContent() throws {
        let original = TestImages.quarters()
        // Top-left quarter only: should be red.
        let rendered = try XCTUnwrap(FrameRenderer.render(original, frame: CGRect(x: 0.05, y: 0.05, width: 0.4, height: 0.4)))
        XCTAssertEqual(rendered.width, 240)
        XCTAssertEqual(rendered.height, 320)
        let c = try XCTUnwrap(TestImages.averageColor(rendered.data))
        XCTAssertGreaterThan(c.0, 0.8); XCTAssertLessThan(c.1, 0.2); XCTAssertLessThan(c.2, 0.2)
    }

    /// Owner's test: the three options give three different framed photos, and the original
    /// is untouched (recoverable).
    func testThreeShotsGiveThreeDifferentPhotosAndTheOriginalIsKept() throws {
        let person = subject(1, .person, x: 0.15, y: 0.35, w: 0.15, h: 0.4)
        let sign = subject(2, .object, x: 0.6, y: 0.3, w: 0.14, h: 0.14)
        let shots = ShotPlanner().rawShots([person, sign])
        XCTAssertEqual(shots.count, 3)
        let original = TestImages.quarters()
        let copy = original
        var outputs: [Data] = []
        for shot in shots {
            let frame = try XCTUnwrap(shot.frame, "every option here is a crop")
            outputs.append(try XCTUnwrap(FrameRenderer.render(original, frame: frame)).data)
        }
        XCTAssertEqual(Set(outputs).count, 3, "three different photos")
        XCTAssertEqual(original, copy, "the original bytes are never changed")
    }

    func testEditDataRoundTrips() throws {
        let frame = CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6)
        let plist = try XCTUnwrap(FrameRenderer.adjustmentPlist(frame: frame, bundleID: "test"))
        let dict = try XCTUnwrap(PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])
        XCTAssertEqual(dict["adjustmentFormatIdentifier"] as? String, FrameRenderer.formatIdentifier)
        let back = try XCTUnwrap(FrameRenderer.frame(fromEditData: try XCTUnwrap(dict["adjustmentData"] as? Data)))
        XCTAssertEqual(back.minX, 0.1, accuracy: 1e-9)
        XCTAssertEqual(back.height, 0.6, accuracy: 1e-9)
    }
}

/// The REAL Photos library on the CI simulator (full access is granted by the workflow, so the
/// test can read back what was saved; the app itself only ever asks for add-only access).
/// Checks that a framed photo is ONE item showing the frame, with the original and the edit
/// stored for Revert. Only a real iPhone can prove the Revert button itself.
final class PhotosFramedSaveIntegrationTests: XCTestCase {
    func testFramedPhotoIsOneItemWithOriginalForRevert() async throws {
        // UNVERIFIED — needs a real iPhone. The CI simulator won't give the test host Photos
        // access (simctl privacy grant didn't take, builds 27–29), and the owner chose not to
        // spend more builds on it. The owner's phone test checks Edit → Revert instead.
        // Not passed: reported as skipped.
        throw XCTSkip("UNVERIFIED — needs a real iPhone: framed photo in Photos with Edit → Revert to the original")
        // The workflow grants access with simctl; asking reads the real answer (the plain status
        // can be stale). Ten-second limit so a permission prompt can never hang CI.
        let status: PHAuthorizationStatus = await withCheckedContinuation { cont in
            let once = Once()
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
                if once.claim() { cont.resume(returning: s) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                if once.claim() { cont.resume(returning: PHPhotoLibrary.authorizationStatus(for: .readWrite)) }
            }
        }
        guard status == .authorized else {
            return XCTFail("Photos access wasn't granted on the CI simulator (status \(status.rawValue)); the workflow must run simctl privacy grant")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("IMG_test_\(UUID().uuidString.prefix(6)).jpg")
        try TestImages.quarters().write(to: url)
        let frame = CGRect(x: 0.1, y: 0.1, width: 0.6, height: 0.6)
        let rendered = try XCTUnwrap(FrameRenderer.render(try Data(contentsOf: url), frame: frame))
        let before = Date()

        try await SystemPhotoLibrary().saveFramed(original: url, framed: rendered.data, frame: frame)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "the app's copy must not be moved")

        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        let asset = try XCTUnwrap(PHAsset.fetchAssets(with: .image, options: options).firstObject)
        XCTAssertGreaterThanOrEqual(asset.creationDate ?? .distantPast, before.addingTimeInterval(-60))

        let types = Set(PHAssetResource.assetResources(for: asset).map(\.type))
        XCTAssertTrue(types.contains(.photo), "original kept: \(types.map(\.rawValue))")
        XCTAssertTrue(types.contains(.fullSizePhoto), "framed version shown: \(types.map(\.rawValue))")
        XCTAssertTrue(types.contains(.adjustmentData), "edit stored for Revert: \(types.map(\.rawValue))")
        XCTAssertEqual(asset.pixelWidth, rendered.width, "Photos shows the framed version")
        XCTAssertEqual(asset.pixelHeight, rendered.height)

        // Photos reads our edit back like any app's edit (what Revert undoes).
        let input: PHContentEditingInput? = await withCheckedContinuation { cont in
            let o = PHContentEditingInputRequestOptions()
            o.canHandleAdjustmentData = { $0.formatIdentifier == FrameRenderer.formatIdentifier }
            asset.requestContentEditingInput(with: o) { input, _ in cont.resume(returning: input) }
        }
        XCTAssertEqual(input?.adjustmentData?.formatIdentifier, FrameRenderer.formatIdentifier)
    }
}

/// Lets exactly one of several callbacks through.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
