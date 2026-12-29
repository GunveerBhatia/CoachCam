import CoreGraphics
import XCTest
@testable import CoachCam

private final class PhotoToken {}

/// Freely licensed photos (Fixtures/photos/SOURCES.md) through the real ShotFinder, as if each
/// were the 0.5× camera view. The first pick must show the subject's whole shape with its
/// surroundings, never a close-up or an accidental cut (the owner's blanket test, build 53).
final class PhotoPickTests: XCTestCase {
    static let lenses: [CGFloat] = [0.5, 0.7, 1, 1.4, 2, 3, 4, 8]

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
            XCTAssertNotEqual(first.kind, .light, "\(s.name): the light is another option, not the first")
            if first.kind == .detail {
                // Only a clearly better (intentional) close-up comes first.
                let others = picks.filter { $0.kind != .detail && $0.kind != .light }
                let bestOther = others.map { $0.score - (ShotFinder.isWholeView($0) ? ShotFinder.wholeViewMargin : 0) }.max() ?? 0
                XCTAssertGreaterThanOrEqual(first.score - ShotFinder.closeUpMargin, bestOther - 0.001, "\(s.name): close-up first only when clearly better")
            }
            for f in s.faces where f.intersects(first.rect) {
                XCTAssertTrue(first.rect.contains(f), "\(s.name): the first pick cuts a face")
            }
            // Someone close to the camera comes first; framing them may crop the table in front.
            let portrait = first.subjectKind == .person && !ShotFinder.bigFaces(Self.input(s)).isEmpty
            for o in s.subjects where !o.isScene && o.kind != .person && !portrait {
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

    /// The owner's notes on the build A sheets: the child's face whole with her shoulders (not a
    /// window-topped headshot); the woman facing the camera is the pizza photo's subject.
    func testOwnerNotesKitchenAndPizza() throws {
        for s in try Self.scenes() where s.name == "kitchen" || s.name == "pizza" {
            let first = try XCTUnwrap(ShotFinder.options(Self.input(s)).first)
            let face = try XCTUnwrap(s.faces.first)
            XCTAssertTrue(first.rect.contains(face), "\(s.name): the face is whole")
            let eyes = (face.minY + face.height * 0.4 - first.rect.minY) / first.rect.height
            XCTAssertLessThan(eyes, 0.5, "\(s.name): eyes in the upper half")
            XCTAssertEqual(first.subjectKind, .person, "\(s.name): the person is the subject")
        }
    }

    /// The whole view only wins when it's clearly the best: on hurried, unframed views (each
    /// photo inside a wider view, off-centre, with more of the place around it) a framed shot
    /// wins almost every time, and never cuts a face.
    func testOnHurriedViewsTheWholeViewRarelyWins() throws {
        var whole = 0, total = 0
        for s in try Self.scenes() {
            for v in Self.hurried(s) {
                let picks = ShotFinder.options(ShotFinder.Input(subjects: v.subjects, landscape: s.landscape, image: v.image,
                                                                zoom: 0.5, lenses: Self.lenses, faces: v.faces))
                guard let first = picks.first else { continue }
                total += 1
                if ShotFinder.isWholeView(first) { whole += 1 }
                for f in v.faces where f.intersects(first.rect) {
                    XCTAssertTrue(first.rect.contains(f), "\(s.name) hurried: cuts a face")
                }
                print("PICK-HURRIED \(s.name)-\(v.tag) " + (ShotFinder.explain(Array(picks.prefix(1))).first ?? ""))
            }
        }
        XCTAssertGreaterThan(total, 80)
        XCTAssertLessThanOrEqual(Double(whole) / Double(total), 0.15, "whole view first in \(whole) of \(total)")
    }

    /// Each photo placed inside a wider, hurried view: it fills 65% of it, off-centre, and the
    /// rest is more of the same place (mirrored from its edges: real clutter, nothing marked).
    static func hurried(_ s: Scene) -> [(tag: String, image: LumaImage, subjects: [StableSubject], faces: [CGRect])] {
        let k: CGFloat = 0.65
        let image = s.image
        return [("tl", 0.04, 0.06), ("br", 0.31, 0.29), ("tr", 0.30, 0.03), ("ml", 0.02, 0.18)].map { (tag: String, ox: CGFloat, oy: CGFloat) in
            let W = Int(CGFloat(image.width) / k), H = Int(CGFloat(image.height) / k)
            let X0 = Int(ox * CGFloat(W)), Y0 = Int(oy * CGFloat(H))
            func reflect(_ v: Int, _ n: Int) -> Int {
                let p = 2 * n, u = ((v % p) + p) % p
                return u < n ? u : p - 1 - u
            }
            var px = [Float](repeating: 0, count: W * H)
            for y in 0..<H { for x in 0..<W { px[y * W + x] = image.pixels[reflect(y - Y0, image.height) * image.width + reflect(x - X0, image.width)] } }
            let fx = CGFloat(X0) / CGFloat(W), fy = CGFloat(Y0) / CGFloat(H)
            func map(_ r: CGRect) -> CGRect { CGRect(x: fx + r.minX * k, y: fy + r.minY * k, width: r.width * k, height: r.height * k) }
            // Someone cut by the photo's edge carries on into their mirror image (one odd body, one box);
            // a thing's mirror image reads as a second thing.
            func spill(_ r: CGRect) -> CGRect {
                var a = r
                if r.minX < 0.01 { a = a.union(CGRect(x: -r.maxX, y: r.minY, width: r.maxX, height: r.height)) }
                if r.maxX > 0.99 { a = a.union(CGRect(x: 1, y: r.minY, width: 1 - r.minX, height: r.height)) }
                if r.minY < 0.01 { a = a.union(CGRect(x: a.minX, y: -r.maxY, width: a.width, height: r.maxY)) }
                if r.maxY > 0.99 { a = a.union(CGRect(x: a.minX, y: 1, width: a.width, height: 1 - r.minY)) }
                return a
            }
            func mapBox(_ r: CGRect) -> CGRect { map(spill(r)).intersection(CGRect(x: 0, y: 0, width: 1, height: 1)) }
            let subs = s.subjects.map { o in o.isScene ? o : StableSubject(id: o.id, kind: o.kind, box: o.kind == .person ? mapBox(o.box) : map(o.box), confidence: o.confidence, eyesOpen: nil, speed: 0) }
            return (tag, LumaImage(width: W, height: H, pixels: px), subs, s.faces.map(map))
        }
    }

    /// Unposed photos with people close to the camera: they're the photo. The baby with the
    /// cake isn't a cake close-up; two people at a table aren't one of them alone.
    func testPeopleCloseToTheCameraAreTheFirstPick() throws {
        for s in try Self.scenes() where s.name == "messy_baby_cake" || s.name == "messy_two_men" {
            let first = try XCTUnwrap(ShotFinder.options(Self.input(s)).first)
            for f in s.faces { XCTAssertTrue(first.rect.contains(f), "\(s.name): every close face is in the first pick") }
            XCTAssertEqual(first.subjectKind, .person, s.name)
        }
    }

    /// A strong close-up is offered as another option (the owner liked build 53's bus close-up).
    func testAStrongCloseUpIsOffered() throws {
        for s in try Self.scenes() where s.name == "nightstreet" {
            XCTAssertTrue(ShotFinder.options(Self.input(s)).contains { $0.kind == .detail }, "the bus close-up is on offer")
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
