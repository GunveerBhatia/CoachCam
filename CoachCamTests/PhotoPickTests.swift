import CoreGraphics
import XCTest
@testable import CoachCam

private final class PhotoToken {}

/// Freely licensed photos (Fixtures/photos/README.md) through the real ShotFinder, as if each
/// were the 0.5× camera view. The first pick must show the subject's whole shape with its
/// surroundings, never a close-up or an accidental cut (the owner's blanket test, build 53).
final class PhotoPickTests: XCTestCase {
    static let lenses: [CGFloat] = [0.5, 1, 1.4, 2, 3, 4, 8]

    struct Scene {
        var name: String
        var image: LumaImage
        var subjects: [StableSubject]
        var faces: [CGRect]
        var landscape: Double
    }

    static func scenes() throws -> [Scene] {
        let bundle = Bundle(for: PhotoToken.self)
        let url = try XCTUnwrap(bundle.url(forResource: "photo-boxes", withExtension: "json"), "photo-boxes.json missing")
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: [[Any]]])
        return try all.keys.sorted().map { name in
            let pgm = try XCTUnwrap(bundle.url(forResource: name, withExtension: "pgm"), "\(name).pgm missing")
            var subjects: [StableSubject] = [], faces: [CGRect] = [], landscape = 0.0
            for (i, b) in all[name]!.enumerated() {
                let kind = b[0] as! String
                if kind == "scene" { landscape = 0.8; subjects.append(.scene(confidence: 0.8)); continue }
                let n = b.dropFirst().map { ($0 as! NSNumber).doubleValue }
                let r = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
                if kind == "face" { faces.append(r); continue }
                let k: SubjectKind = kind == "person" ? .person : (kind == "animal" ? .animal : .object)
                subjects.append(StableSubject(id: i + 1, kind: k, box: r, confidence: n[4], eyesOpen: nil, speed: 0))
            }
            return Scene(name: name, image: try readPGM(pgm), subjects: subjects, faces: faces, landscape: landscape)
        }
    }

    static func readPGM(_ url: URL) throws -> LumaImage {
        let d = try Data(contentsOf: url)
        var fields: [String] = [], cur = "", i = 0
        while fields.count < 4, i < d.count {
            let c = Character(UnicodeScalar(d[i])); i += 1
            if c.isWhitespace { if !cur.isEmpty { fields.append(cur); cur = "" } } else { cur.append(c) }
        }
        let w = Int(fields[1]) ?? 0, h = Int(fields[2]) ?? 0
        return LumaImage(width: w, height: h, pixels: d[i..<(i + w * h)].map { Float($0) })
    }

    static func input(_ s: Scene) -> ShotFinder.Input {
        ShotFinder.Input(subjects: s.subjects, landscape: s.landscape, image: s.image, zoom: 0.5, lenses: lenses, faces: s.faces)
    }

    func testFirstPickShowsTheWholeShapeAndNeverCutsByAccident() throws {
        let scenes = try Self.scenes()
        XCTAssertGreaterThanOrEqual(scenes.count, 20)
        for s in scenes {
            let picks = ShotFinder.options(Self.input(s))
            let first = try XCTUnwrap(picks.first, "\(s.name): no shot")
            for line in ShotFinder.explain(picks) { print("PICK-PHOTO \(s.name) \(line)") }
            XCTAssertNotEqual(first.kind, .detail, "\(s.name): a close-up is never the first pick")
            XCTAssertNotEqual(first.kind, .light, "\(s.name): the light is another option, not the first")
            for o in s.subjects where !o.isScene && o.kind != .person {
                let fits = o.box.width <= first.rect.width && o.box.height <= first.rect.height
                if fits, case .cut = ShotFinder.fit(o.box, in: first.rect) {
                    XCTFail("\(s.name): the first pick cuts off part of a \(o.kind) that would fit")
                }
            }
        }
    }

    /// Rooms and things bigger than a 1× frame: the first pick shows all of the main thing.
    func testBigThingsAreShownWhole() throws {
        let main = ["bed": 1, "messyroom": 1, "livingroom": 1, "dog": 1, "desk": 3, "nightstreet": 1, "bench": 2]
        for s in try Self.scenes() where main[s.name] != nil {
            let first = try XCTUnwrap(ShotFinder.options(Self.input(s)).first)
            let thing = try XCTUnwrap(s.subjects.first { $0.id == main[s.name] })
            XCTAssertEqual(ShotFinder.fit(thing.box, in: first.rect), .whole, "\(s.name): whole \(thing.kind) in the first pick")
        }
    }

    /// The blanket: a big thing spilling off the bed, sunlight on the floor beside it. Build 53
    /// cropped into it; the first pick now shows its whole shape, the floor and the light.
    /// A lamp or a blown window is the light, never the subject (photographer, Build A).
    func testALightSourceIsNeverTheSubject() throws {
        for s in try Self.scenes() where s.name == "night" || s.name == "bed2" {
            let first = try XCTUnwrap(ShotFinder.options(Self.input(s)).first)
            if let id = first.subjectID, let subject = s.subjects.first(where: { $0.id == id }) {
                XCTAssertFalse(ShotFinder.isLightSource(subject, input: Self.input(s)), "\(s.name): the lamp/window was the subject")
            }
        }
    }

    /// Never only a fragment of a pet: the dog photo isn't a frame of the frisbee with half a dog.
    func testAPetIsNeverCutToAFragment() throws {
        for s in try Self.scenes() where s.name == "dog" {
            let first = try XCTUnwrap(ShotFinder.options(Self.input(s)).first)
            XCTAssertFalse(first.notes.contains("cuts animal"), first.notes)
        }
    }

    func testABlanketSpillingOffTheBedIsShownWhole() {
        var px = [Float](repeating: 70, count: 96 * 128)
        for y in 58..<120 { for x in 8..<90 { px[y * 96 + x] = Float(120 + ((x * 7 + y * 3) % 23)) } }   // blanket
        for y in 100..<126 { for x in 60..<92 { px[y * 96 + x] = max(px[y * 96 + x], 215) } }            // sun on the floor
        let image = LumaImage(width: 96, height: 128, pixels: px)
        let blanket = subject(1, .object, x: 0.08, y: 0.45, w: 0.85, h: 0.48)
        let input = ShotFinder.Input(subjects: [blanket], image: image, zoom: 0.5, lenses: Self.lenses)
        let first = ShotFinder.options(input).first
        XCTAssertNotNil(first)
        if let first { XCTAssertEqual(ShotFinder.fit(blanket.box, in: first.rect), .whole, "the whole blanket") }
    }

    /// Wider and shifted frames are scored, not only ones centred on the thing.
    func testFramesAreTriedShiftedAndWider() {
        let thing = subject(1, .object, x: 0.4, y: 0.4, w: 0.1, h: 0.1)
        let input = ShotFinder.Input(subjects: [thing], zoom: 0.5, lenses: Self.lenses)
        let frames = ShotFinder.positions(side: 0.5, input: input)
        let offCentre = frames.filter { abs($0.midX - thing.box.midX) > 0.1 || abs($0.midY - thing.box.midY) > 0.1 }
        XCTAssertGreaterThan(offCentre.count, 4)
        XCTAssertTrue(ShotFinder.candidates(input).contains { $0.rect.width >= 0.999 }, "the whole view is scored too")
    }
}
