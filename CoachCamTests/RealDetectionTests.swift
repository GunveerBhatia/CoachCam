import CoreGraphics
import ImageIO
import XCTest
@testable import CoachCam

private final class RealDetectionToken {}

/// The 34 free test photos (Fixtures/photos/color, see SOURCES.md) through the app's REAL
/// Vision detection (`FrameAnalyzer.analyzeStill`: same requests, same candidate building as a
/// live frame), then the stabilizer and ShotFinder the way FindCamera feeds them.
///
/// Prints, one line per photo (grep the test log):
///   DETECT <name> <json>
///   FIRSTPICK <name> <kind> <lens> [x,y,w,h] subject=<kind|none> score=<s>   (or FIRSTPICK <name> none)
///   DETECTERR <name> <what failed>
/// Detection on the Simulator may differ from a phone (CPU models, no Neural Engine), so this
/// only checks that every photo loads and is analysed, and that no first pick cuts a face.
final class RealDetectionTests: XCTestCase {
    /// FindCamera.lensChoices on a back camera with an ultra-wide (min zoom 0.5, max guide zoom ≥ 8).
    static let lenses: [CGFloat] = [0.5, 0.7, 1, 1.4, 2, 3, 4, 8]
    /// Analysed frames fed to the stabilizer: the phone held still for 0.375 s at 8 Hz, enough
    /// for LookSession's 0.35 s "steady" and the stabilizer's 3 hits.
    static let frames = 4
    static let frameInterval = 0.125

    func testRealVisionOnFreePhotos() throws {
        let bundle = Bundle(for: RealDetectionToken.self)
        let boxes = try XCTUnwrap(bundle.url(forResource: "photo-boxes", withExtension: "json"), "photo-boxes.json missing")
        let names = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: boxes)) as? [String: Any]).keys.sorted()
        XCTAssertGreaterThanOrEqual(names.count, 34)
        let started = Date()
        var analysed = 0

        for name in names {
            guard let url = bundle.url(forResource: name, withExtension: "jpg"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                XCTFail("\(name).jpg missing or unreadable")
                print("DETECTERR \(name) jpg missing or unreadable")
                continue
            }
            let still = FrameAnalyzer.analyzeStill(image)
            for e in still.errors { print("DETECTERR \(name) \(e)") }
            if !still.cpuFallbacks.isEmpty { print("DETECTERR \(name) cpu-only: \(still.cpuFallbacks.joined(separator: ","))") }
            XCTAssertNotNil(still.image, "\(name): no brightness picture")
            analysed += 1

            // As FindCamera.handle: every analysed frame goes through the stabilizer.
            var stabilizer = SubjectStabilizer()
            var subjects: [StableSubject] = []
            for i in 0..<Self.frames {
                var o = still.observation
                o.time = Double(i) * Self.frameInterval
                subjects = stabilizer.update(o)
            }
            // As FindCamera.finderInput (image = the small brightness picture, faces = face boxes).
            let input = ShotFinder.Input(subjects: subjects, landscape: subjects.contains(where: \.isScene) ? 0.8 : 0,
                                         image: still.image, zoom: 0.5, lenses: Self.lenses,
                                         faces: still.observation.faces.map(\.box))
            print("DETECT \(name) " + Self.json(still, subjects: subjects, size: CGSize(width: image.width, height: image.height)))

            // As FindCamera.find: score every frame, then choose.
            let picks = ShotFinder.choose(ShotFinder.candidates(input), input: input)
            guard let first = picks.first else {
                print("FIRSTPICK \(name) none")
                continue
            }
            print("FIRSTPICK \(name) \(first.kind.rawValue) \(ShotFinder.lensLabel(first.lens)) \(Self.rect(first.rect))"
                  + " subject=\(first.subjectKind.map(Self.kindName) ?? "none") score=\(Self.num(first.score))")
            let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
            for f in input.faces {
                let face = f.intersection(unit)
                guard !face.isNull, face.intersects(first.rect) else { continue }
                XCTAssertTrue(ShotFinder.inside(face, first.rect.insetBy(dx: -0.002, dy: -0.002)),
                              "\(name): the first pick cuts a detected face")
            }
        }
        XCTAssertEqual(analysed, names.count, "every photo is analysed")
        print("DETECT-TIME \(Self.num(Date().timeIntervalSince(started))) s for \(analysed) photos")
    }

    // MARK: - Printing (hand-written JSON: fixed 3 decimals, stable key order)

    static func kindName(_ k: SubjectKind) -> String {
        switch k {
        case .person: return "person"
        case .animal: return "animal"
        case .object: return "object"
        case .scene: return "scene"
        }
    }

    static func num(_ v: Double) -> String { v.isFinite ? String(format: "%.3f", v) : "null" }
    static func num(_ v: Double?) -> String { v.map { num($0) } ?? "null" }
    static func bool(_ v: Bool?) -> String { v.map { $0 ? "true" : "false" } ?? "null" }
    static func rect(_ r: CGRect) -> String {
        "[\(num(Double(r.minX))),\(num(Double(r.minY))),\(num(Double(r.width))),\(num(Double(r.height)))]"
    }
    static func string(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// `"key":value` pairs → one JSON object.
    static func object(_ pairs: [(String, String)]) -> String {
        "{" + pairs.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",") + "}"
    }

    static func list(_ items: [String]) -> String { "[" + items.joined(separator: ",") + "]" }

    static func json(_ still: FrameAnalyzer.StillAnalysis, subjects: [StableSubject], size: CGSize) -> String {
        let o = still.observation
        let candidates: [String] = o.candidates.map { c in
            object([("kind", string(kindName(c.kind))), ("box", rect(c.box)), ("confidence", num(c.confidence)),
                    ("contrast", num(c.contrast)), ("luma", num(c.luma)), ("eyesOpen", bool(c.eyesOpen))])
        }
        let stable: [String] = subjects.map { s in
            object([("id", String(s.id)), ("kind", string(kindName(s.kind))), ("box", rect(s.box)),
                    ("confidence", num(s.confidence)), ("eyesOpen", bool(s.eyesOpen)), ("speed", num(s.speed)),
                    ("contrast", num(s.contrast)), ("luma", num(s.luma)), ("importance", num(ShotFinder.importance(s)))])
        }
        let pairs: [(String, String)] = [
            ("size", list([String(Int(size.width)), String(Int(size.height))])),
            ("candidates", list(candidates)),
            ("faces", list(o.faces.map { rect($0.box) })),
            ("faceLuma", list(o.faces.map { num($0.luma) })),
            ("landscape", num(o.landscapeScore)),
            ("sceneLabels", list(o.sceneLabels.map { string($0) })),
            ("brightness", num(o.brightness)),
            ("subjects", list(stable)),
            ("errors", list(still.errors.map { string($0) }))
        ]
        return object(pairs)
    }
}
