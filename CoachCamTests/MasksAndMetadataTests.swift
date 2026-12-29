import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import CoachCam

/// A person-shaped outline: a head and a body, on a 48 × 64 grid.
func personShape() -> ShapeMask {
    var v = [Float](repeating: 0, count: 48 * 64)
    for y in 0..<64 {
        for x in 0..<48 {
            let u = (CGFloat(x) + 0.5) / 48, w = (CGFloat(y) + 0.5) / 64
            let head = hypot((u - 0.45) / 0.1, (w - 0.38) / 0.08) <= 1
            let body = abs(u - 0.45) < 0.14 && w >= 0.46 && w < 0.86
            if head || body { v[y * 48 + x] = 1 }
        }
    }
    return ShapeMask(width: 48, height: 64, values: v)!
}

final class ShapeMaskTests: XCTestCase {
    func testBoundsValueAndSpan() throws {
        let m = personShape()
        XCTAssertTrue(m.isUsable)
        let b = try XCTUnwrap(m.bounds)
        XCTAssertEqual(b.midX, 0.45, accuracy: 0.03)
        XCTAssertEqual(b.minY, 0.30, accuracy: 0.03)
        XCTAssertEqual(b.maxY, 0.86, accuracy: 0.03)
        XCTAssertGreaterThan(m.value(at: CGPoint(x: 0.45, y: 0.6)), 0.9)
        XCTAssertLessThan(m.value(at: CGPoint(x: 0.1, y: 0.6)), 0.1)
        XCTAssertEqual(m.value(at: CGPoint(x: 1.5, y: 0.5)), 0)
        let span = try XCTUnwrap(m.span(atY: 0.6, within: 0...1))
        XCTAssertEqual(span.lowerBound, 0.31, accuracy: 0.03)
        XCTAssertEqual(span.upperBound, 0.59, accuracy: 0.03)
        XCTAssertNil(m.span(atY: 0.1, within: 0...1), "nothing above the head")
    }

    func testNothingOrEverythingIsNotASubject() {
        XCTAssertFalse(ShapeMask(width: 4, height: 4, values: [Float](repeating: 0, count: 16))!.isUsable)
        XCTAssertFalse(ShapeMask(width: 4, height: 4, values: [Float](repeating: 1, count: 16))!.isUsable)
        XCTAssertNil(ShapeMask(width: 4, height: 4, values: [1, 2]))
    }

    func testFeatheringSoftensTheOutlineOnly() {
        let m = personShape(), f = m.feathered()
        XCTAssertEqual(f.value(at: CGPoint(x: 0.45, y: 0.65)), 1, accuracy: 0.01, "inside stays full")
        XCTAssertEqual(f.value(at: CGPoint(x: 0.05, y: 0.65)), 0, accuracy: 0.01, "far outside stays empty")
    }
}

final class DarkroomOutlineTests: XCTestCase {
    private func scene(person: ShapeMask?) -> DarkroomScene {
        let grid = testPhoto(skin: skinTones[2], width: 48, height: 64)
        return DarkroomPlan.scene(grid, subject: CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.55),
                                  faces: [CGRect(x: 0.37, y: 0.31, width: 0.16, height: 0.14)], personMask: person)
    }

    func testEditsFollowThePersonNotAnOval() throws {
        let s = scene(person: personShape())
        XCTAssertNotNil(s.personMask)
        for variant in 0..<4 {
            let plan = DarkroomPlan.plan(s, variant: variant)
            for e in plan {
                switch e.kind {
                case .liftSubject, .liftBody, .clarity:
                    XCTAssertTrue(e.followsShape, "\(e.kind) follows the person")
                    // Beside the person (inside the old oval) gets nothing.
                    XCTAssertLessThan(e.weight(at: CGPoint(x: 0.25, y: 0.7)), 0.05, "\(e.kind) spills off the person")
                case .deepenEdges, .deepenShadows:
                    XCTAssertTrue(e.followsShape, "\(e.kind) avoids the person")
                    XCTAssertLessThan(e.weight(at: CGPoint(x: 0.45, y: 0.75)), 0.05, "\(e.kind) darkens the person")
                default:
                    break
                }
            }
        }
    }

    func testWithoutOutlinesTheOvalsStay() {
        let plan = DarkroomPlan.plan(scene(person: nil), variant: 0)
        XCTAssertFalse(plan.isEmpty)
        XCTAssertTrue(plan.allSatisfy { !$0.followsShape })
    }

    func testScribblesStayOnTheShape() throws {
        let s = scene(person: personShape())
        let plan = DarkroomPlan.plan(s, variant: 0)
        let lift = try XCTUnwrap(plan.first { $0.kind == .liftBody || $0.kind == .liftSubject })
        let pts = Scribble.points(for: lift)
        XCTAssertGreaterThanOrEqual(pts.count, 4)
        let mask = try XCTUnwrap(s.personMask)
        let on = pts.filter { mask.value(at: $0) > 0.4 }.count
        XCTAssertGreaterThanOrEqual(Double(on) / Double(pts.count), 0.9, "scribble leaves the person")
    }

    func testTheRenderedMaskIsUprightAndFollowsTheShape() throws {
        // Top half in, bottom half out.
        var v = [Float](repeating: 0, count: 48 * 64)
        for i in 0..<(48 * 32) { v[i] = 1 }
        let half = try XCTUnwrap(ShapeMask(width: 48, height: 64, values: v))
        let extent = CGRect(x: 0, y: 0, width: 96, height: 128)
        let img = try XCTUnwrap(PhotoRenderer.shapeImage(half, extent: extent))
        let cg = try XCTUnwrap(PhotoRenderer.cgImage(img))
        let grid = try XCTUnwrap(ColorGrid.from(cg, width: 12, height: 16))
        XCTAssertGreaterThan(grid.luma(2 * 12 + 6), 0.9, "top is white")
        XCTAssertLessThan(grid.luma(13 * 12 + 6), 0.1, "bottom is black")
    }
}

final class PhotoMetadataTests: XCTestCase {
    private func jpeg(_ properties: [CFString: Any]) throws -> Data {
        let grid = testPhoto(skin: skinTones[1], width: 48, height: 64)
        let ci = try XCTUnwrap(ciImage(grid))
        let cg = try XCTUnwrap(PhotoRenderer.cgImage(ci))
        let out = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cg, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    func testEditedCopyKeepsLocationAndCameraUpright() throws {
        let original = try jpeg([
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "TestMake", kCGImagePropertyTIFFModel: "TestModel",
                                             kCGImagePropertyTIFFOrientation: 6],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N",
                                            kCGImagePropertyGPSLongitude: 0.12, kCGImagePropertyGPSLongitudeRef: "W"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:29 10:00:00",
                                             kCGImagePropertyExifLensModel: "Test Lens"]
        ])
        let edited = try jpeg([:])
        let out = try XCTUnwrap(PhotoMetadata.copying(from: original, into: edited))
        let src = try XCTUnwrap(CGImageSourceCreateWithData(out as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertEqual(tiff?[kCGImagePropertyTIFFMake] as? String, "TestMake")
        XCTAssertEqual(tiff?[kCGImagePropertyTIFFModel] as? String, "TestModel")
        XCTAssertEqual((gps?[kCGImagePropertyGPSLatitude] as? Double) ?? 0, 51.5, accuracy: 0.001)
        XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:12:29 10:00:00")
        XCTAssertEqual(exif?[kCGImagePropertyExifLensModel] as? String, "Test Lens")
        XCTAssertEqual(props[kCGImagePropertyOrientation] as? Int ?? 1, 1, "the edited pixels are already upright")
        XCTAssertEqual(props[kCGImagePropertyPixelWidth] as? Int, 48)
    }

    func testUnreadableOriginalGivesNil() throws {
        XCTAssertNil(PhotoMetadata.copying(from: Data([1, 2, 3]), into: try jpeg([:])))
    }
}

final class ModelSketchTests: XCTestCase {
    func testBadgesStayInsideAndApart() {
        let size = CGSize(width: 576, height: 768)
        let rects = [CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                     CGRect(x: 0.6, y: 0.3, width: 0.3, height: 0.3), CGRect(x: 0.98, y: 0.98, width: 0.1, height: 0.1)]
        let r: CGFloat = 26
        let c = ModelSketch.badgeCentres(for: rects, size: size, radius: r)
        XCTAssertEqual(c.count, 4)
        for (i, p) in c.enumerated() {
            XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: r, dy: r).contains(p), "badge \(i) leaves the picture")
            for q in c[..<i] { XCTAssertGreaterThanOrEqual(hypot(p.x - q.x, p.y - q.y), r * 2, "badges overlap") }
        }
    }

    func testDrawsTheFramesOnTheView() throws {
        let grid = testPhoto(skin: skinTones[2], width: 96, height: 128)
        let view = try XCTUnwrap(PhotoRenderer.cgImage(try XCTUnwrap(ciImage(grid))))
        let sketch = try XCTUnwrap(ModelSketch.numbered(view, frames: [CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)]))
        XCTAssertEqual(sketch.width, 96)
        XCTAssertEqual(sketch.height, 128)
        let g = try XCTUnwrap(ColorGrid.from(sketch, width: 96, height: 128))
        // The box's bottom edge (yellow) is drawn where the frame is, upright.
        var yellow = 0
        for x in 30...66 {
            for y in 93...97 {
                let i = y * 96 + x
                if g.r[i] > 0.8, g.g[i] > 0.6, g.b[i] < 0.3 { yellow += 1 }
            }
        }
        XCTAssertGreaterThan(yellow, 10, "the frame's edge is drawn at the bottom of the box")
    }
}
