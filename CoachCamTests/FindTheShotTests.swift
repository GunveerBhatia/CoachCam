import CoreGraphics
import XCTest
@testable import CoachCam

// MARK: - Helpers

private final class FixtureToken {}

enum Fixture {
    /// Frames from a `.gray` stack in Fixtures/ (see Fixtures/README.md for sources and licenses).
    static func frames(_ name: String, width: Int, height: Int) throws -> [LumaImage] {
        let bundle = Bundle(for: FixtureToken.self)
        guard let url = bundle.url(forResource: name, withExtension: "gray") else {
            XCTFail("Missing test video \(name).gray in the test bundle")
            return []
        }
        let data = try Data(contentsOf: url)
        let size = width * height
        return stride(from: 0, to: data.count - size + 1, by: size).map { start in
            LumaImage(width: width, height: height, pixels: data[start..<(start + size)].map { Float($0) })
        }
    }

    /// A view of a still: `1/zoom` of its width, centred at (cx, cy) (0–1 of the still),
    /// rendered at 96 × 128 by averaging (like the camera's small picture).
    static func view(of still: LumaImage, cx: CGFloat, cy: CGFloat, zoom: CGFloat) -> LumaImage {
        let w = 1 / zoom
        var pixels = [Float](repeating: 0, count: 96 * 128)
        for y in 0..<128 {
            for x in 0..<96 {
                let r = CGRect(x: cx - w / 2 + CGFloat(x) / 96 * w, y: cy - w / 2 + CGFloat(y) / 128 * w,
                               width: w / 96, height: w / 128)
                pixels[y * 96 + x] = Float(still.mean(r) ?? 0)
            }
        }
        return LumaImage(width: 96, height: 128, pixels: pixels)
    }
}

/// A picture with texture everywhere (a smooth random pattern).
func texturedImage(seed: UInt64, width: Int = 96, height: Int = 128, shift: (Int, Int) = (0, 0)) -> LumaImage {
    var rng = SeededRandom(seed: seed)
    let gw = 40, gh = 50
    let grid = (0..<(gw * gh)).map { _ in Float(rng.next() * 200 + 20) }
    var px = [Float](repeating: 0, count: width * height)
    for y in 0..<height {
        for x in 0..<width {
            let sx = (x + shift.0 + 200) / 6 % gw, sy = (y + shift.1 + 200) / 6 % gh
            px[y * width + x] = grid[sy * gw + sx]
        }
    }
    return LumaImage(width: width, height: height, pixels: px)
}

// MARK: - The small picture

final class LumaImageTests: XCTestCase {
    func testMeanAndDetail() {
        var px = [Float](repeating: 0, count: 8 * 8)
        for y in 0..<8 { for x in 4..<8 { px[y * 8 + x] = 200 } }
        let img = LumaImage(width: 8, height: 8, pixels: px)
        XCTAssertEqual(img.mean(CGRect(x: 0, y: 0, width: 0.5, height: 1))!, 0, accuracy: 0.01)
        XCTAssertEqual(img.mean(CGRect(x: 0.5, y: 0, width: 0.5, height: 1))!, 200, accuracy: 0.01)
        XCTAssertEqual(img.mean(CGRect(x: 0, y: 0, width: 1, height: 1))!, 100, accuracy: 0.01)
        XCTAssertGreaterThan(img.detail(CGRect(x: 0.25, y: 0, width: 0.5, height: 1))!, 10, "an edge is detail")
        XCTAssertEqual(img.detail(CGRect(x: 0, y: 0, width: 0.25, height: 1))!, 0, accuracy: 0.01, "flat is no detail")
        XCTAssertNil(img.mean(CGRect(x: 1.5, y: 0, width: 0.2, height: 0.2)), "off the picture")
        XCTAssertNil(img.mean(.null))
    }

    func testCellsOffThePictureAreNil() {
        let img = texturedImage(seed: 1)
        let cells = img.cells(CGRect(x: -0.5, y: 0, width: 1, height: 1), columns: 4, rows: 2)
        XCTAssertNil(cells[0])
        XCTAssertNil(cells[1])
        XCTAssertNotNil(cells[2])
    }

    /// Portrait: the sensor's top-left is the picture's top-right.
    func testUprightFromSensorGridInPortrait() {
        var grid = [UInt8](repeating: 0, count: 4 * 3)
        grid[0] = 255   // Sensor top-left.
        let img = LumaImage.upright(fromSensorGrid: grid, columns: 4, rows: 3, geometry: FrameGeometry(rotationAngle: 90),
                                    width: 3, height: 4)
        XCTAssertEqual(img.pixels[2], 255, "upright top-right")
        XCTAssertEqual(img.pixels.filter { $0 > 0 }.count, 1)
    }
}

// MARK: - Image matching

final class SceneMatcherTests: XCTestCase {
    func testFindsAShiftedPlace() throws {
        let a = texturedImage(seed: 7)
        let b = texturedImage(seed: 7, shift: (5, -4))   // The picture moved 5 px left, 4 px down.
        let target = CGRect(x: 0.35, y: 0.35, width: 0.25, height: 0.25)
        let template = try XCTUnwrap(PlaceTemplate.make(image: a, target: target))
        XCTAssertTrue(template.textured)
        let m = try XCTUnwrap(SceneMatcher.find(template, in: b, near: target, radius: 0.1))
        XCTAssertGreaterThan(m.score, 0.9)
        XCTAssertEqual(m.target.minX, target.minX - 5 / 96, accuracy: 0.012)
        XCTAssertEqual(m.target.minY, target.minY + 4 / 128, accuracy: 0.012)
    }

    func testAPlainWallIsNotTextured() throws {
        let flat = LumaImage(width: 96, height: 128, pixels: [Float](repeating: 120, count: 96 * 128))
        let t = try XCTUnwrap(PlaceTemplate.make(image: flat, target: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)))
        XCTAssertFalse(t.textured)
    }

    func testSmallTargetsUseContext() throws {
        let t = try XCTUnwrap(PlaceTemplate.make(image: texturedImage(seed: 3), target: CGRect(x: 0.45, y: 0.45, width: 0.0625, height: 0.0625)))
        XCTAssertEqual(t.scale, 0.3 / 0.0625, accuracy: 0.001)
    }

    /// Real handheld video (see Fixtures/README.md): hold a place forward through 2 s of
    /// video, then backward; it should come back where it started.
    private func roundTrip(_ frames: [LumaImage], radius: CGFloat) -> (ok: Int, total: Int, trusted: Double) {
        func track(_ seq: [LumaImage], from start: CGRect) -> (CGRect, Double)? {
            var place = HeldPlace(rect: start, lens: 2, image: seq[0], zoom: 1, time: 0)
            guard place.hold != .flat else { return nil }
            var seen = 0
            for (k, img) in seq.enumerated().dropFirst() {
                place.frame(image: img, zoom: 1, time: Double(k) / 15, radius: radius)
                if place.hold == .seen { seen += 1 }
            }
            return (place.rect, Double(seen) / Double(seq.count - 1))
        }
        var ok = 0, total = 0, trusted = 0.0
        for cx in [0.3, 0.5, 0.7] as [CGFloat] {
            for cy in [0.3, 0.5, 0.7] as [CGFloat] {
                let start = CGRect(x: cx - 0.125, y: cy - 0.125, width: 0.25, height: 0.25)
                guard let f = track(frames, from: start), let b = track(frames.reversed(), from: f.0) else { continue }
                total += 1
                trusted += (f.1 + b.1) / 2
                if hypot(b.0.minX - start.minX, b.0.minY - start.minY) < 0.25 * 0.1 { ok += 1 }
            }
        }
        return (ok, total, total > 0 ? trusted / Double(total) : 0)
    }

    func testHoldsAPlaceThroughARealDaylightPan() throws {
        let frames = try Fixture.frames("pan-96x128", width: 96, height: 128)
        XCTAssertEqual(frames.count, 31)
        let r = roundTrip(frames, radius: 0.1)
        XCTAssertGreaterThanOrEqual(r.total, 8)
        XCTAssertGreaterThanOrEqual(r.ok, r.total - 2, "came back within 10% of the target: \(r.ok) of \(r.total)")
        XCTAssertGreaterThan(r.trusted, 0.85)
    }

    func testHoldsAPlaceThroughRealHandheldVideoAtNight() throws {
        let frames = try Fixture.frames("statue-96x128", width: 96, height: 128)
        XCTAssertEqual(frames.count, 31)
        let r = roundTrip(frames, radius: 0.1)
        XCTAssertGreaterThanOrEqual(r.total, 8)
        XCTAssertGreaterThanOrEqual(r.ok, r.total / 2, "came back within 10% of the target: \(r.ok) of \(r.total)")
        XCTAssertGreaterThan(r.trusted, 0.8)
    }

    /// Real stills, a simulated pan with one smooth zoom from 1.5× to about 3.9×: the place
    /// stays on the same spot of the scene.
    func testHoldsAPlaceThroughPanAndZoom() throws {
        for name in ["statue-288x384", "pan-288x384"] {
            let still = try XCTUnwrap(Fixture.frames(name, width: 288, height: 384).first)
            // In the still. A spot with detail both ways: at y 0.45 the daylight still is a
            // horizon, which pictures can't place left–right (the gyro does that on the phone).
            let goal = (x: CGFloat(0.6), y: CGFloat(0.55), size: CGFloat(0.25))
            func truth(cx: CGFloat, cy: CGFloat, zoom: CGFloat) -> CGRect {
                let w = 1 / zoom
                return CGRect(x: (goal.x - goal.size / 2 - (cx - w / 2)) / w, y: (goal.y - goal.size / 2 - (cy - w / 2)) / w,
                              width: goal.size / w, height: goal.size / w)
            }
            let n = 20
            var zooms: [CGFloat] = []
            var centres: [(CGFloat, CGFloat)] = []
            for k in 0...n {
                let t = CGFloat(k) / CGFloat(n)
                zooms.append(1.5 * (1 + t * 1.6))
                centres.append((0.5 + 0.1 * t, 0.5 - 0.05 * t))
            }
            var place = HeldPlace(rect: truth(cx: 0.5, cy: 0.5, zoom: zooms[0]), lens: 4,
                                  image: Fixture.view(of: still, cx: 0.5, cy: 0.5, zoom: zooms[0]), zoom: zooms[0], time: 0)
            var worst: CGFloat = 0
            for k in 1...n {
                place.zoomChanged(from: zooms[k - 1], to: zooms[k])
                let img = Fixture.view(of: still, cx: centres[k].0, cy: centres[k].1, zoom: zooms[k])
                place.frame(image: img, zoom: zooms[k], time: Double(k) / 30)
                let t = truth(cx: centres[k].0, cy: centres[k].1, zoom: zooms[k])
                worst = max(worst, hypot(place.rect.minX - t.minX, place.rect.minY - t.minY) / t.width)
            }
            XCTAssertLessThan(worst, 0.06, "\(name): drifted \(worst) of the target's size")
        }
    }
}

// MARK: - Holding a place

final class HeldPlaceTests: XCTestCase {
    func testZoomScalesAboutTheCentre() {
        var p = HeldPlace(rect: CGRect(x: 0.5, y: 0.25, width: 0.25, height: 0.25), lens: 2, image: nil, zoom: 0.5, time: 0)
        p.zoomChanged(from: 0.5, to: 1)
        XCTAssertEqual(p.rect.minX, 0.5, accuracy: 1e-6)
        XCTAssertEqual(p.rect.minY, 0, accuracy: 1e-6)
        XCTAssertEqual(p.rect.width, 0.5, accuracy: 1e-6)
        p.zoomChanged(from: 1, to: 2)
        XCTAssertEqual(p.rect.width, 1, accuracy: 1e-6, "at its own lens the target is the whole view")
    }

    func testTheGyroMovesIt() {
        var p = HeldPlace(rect: CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2), lens: 2, image: nil, zoom: 1, time: 0)
        p.phoneTurned(raw: (dx: 0.1, dy: -0.05))
        XCTAssertEqual(p.rect.minX, 0.5, accuracy: 1e-6)
        XCTAssertEqual(p.rect.minY, 0.35, accuracy: 1e-6)
    }
}

// MARK: - The guide

final class AimGuideTests: XCTestCase {
    func testZoomsOnceWhenCloseThenReady() {
        var g = AimGuide(lens: 2)
        // 2× target seen from 0.5×: a quarter of the view, off to the right.
        var out = g.update(target: CGRect(x: 0.6, y: 0.4, width: 0.25, height: 0.25), zoom: 0.5, time: 0)
        XCTAssertNil(out.zoomTo)
        XCTAssertEqual(out.cue, .moveToDot)
        XCTAssertFalse(out.ready, "never Ready before the zoom")
        // Centred: zoom once.
        out = g.update(target: CGRect(x: 0.38, y: 0.38, width: 0.25, height: 0.25), zoom: 0.5, time: 1)
        XCTAssertEqual(out.zoomTo, 2)
        XCTAssertEqual(out.cue, .holdThere)
        out = g.update(target: CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6), zoom: 1.2, time: 1.4)
        XCTAssertNil(out.zoomTo, "only once")
        out = g.update(target: CGRect(x: 0.01, y: 0.0, width: 1, height: 1), zoom: 2, time: 1.8)
        XCTAssertNil(out.zoomTo)
        XCTAssertTrue(out.ready)
        XCTAssertTrue(out.becameReady)
        XCTAssertEqual(out.cue, .ready)
        // Small wobble keeps Ready, without a second "became".
        out = g.update(target: CGRect(x: 0.06, y: -0.02, width: 1, height: 1), zoom: 2, time: 1.9)
        XCTAssertTrue(out.ready)
        XCTAssertFalse(out.becameReady)
        // Clearly off: not Ready; back again: Ready again.
        out = g.update(target: CGRect(x: 0.15, y: 0, width: 1, height: 1), zoom: 2, time: 2)
        XCTAssertFalse(out.ready)
        XCTAssertEqual(out.cue, .centre)
        out = g.update(target: CGRect(x: 0.0, y: 0, width: 1, height: 1), zoom: 2, time: 2.1)
        XCTAssertTrue(out.becameReady)
        XCTAssertEqual(g.readyCount, 2)
    }

    func testNoZoomWhileHalfOffScreen() {
        var g = AimGuide(lens: 4)
        let out = g.update(target: CGRect(x: -0.1, y: 0.4, width: 0.125, height: 0.125), zoom: 0.5, time: 0)
        XCTAssertNil(out.zoomTo)
    }

    func testOffScreenTargetGetsATurnWordAndADotOnTheEdge() {
        var g = AimGuide(lens: 2)
        var out = g.update(target: CGRect(x: 1.2, y: 0.4, width: 0.25, height: 0.25), zoom: 0.5, time: 0)
        XCTAssertTrue(out.offScreen)
        XCTAssertEqual(out.cue, .turnRight)
        XCTAssertEqual(out.goal.x, 0.95, accuracy: 1e-6)
        out = g.update(target: CGRect(x: 0.4, y: -0.6, width: 0.25, height: 0.25), zoom: 0.5, time: 0.1)
        XCTAssertEqual(out.cue, .tiltUp)
    }

    func testAWideShotNeedsNoZoom() {
        var g = AimGuide(lens: 0.5)
        let out = g.update(target: CGRect(x: 0.01, y: 0.01, width: 1, height: 1), zoom: 0.5, time: 0)
        XCTAssertNil(out.zoomTo)
        XCTAssertTrue(out.ready)
    }

    /// A person following the line (simulated hand: reaction time, limited speed, shake;
    /// the camera's zoom ramps like the real one). Goal: Ready within 3 s in 8 of 10 tries.
    func testSimulatedPeopleGetReadyWithinThreeSeconds() {
        var fast = 0
        for seed in 1...10 {
            var rng = SeededRandom(seed: UInt64(seed))
            let lens: CGFloat = [2, 2, 4, 1, 2, 4, 2, 1, 2, 4][seed - 1]
            var zoom: CGFloat = 0.5
            var zoomGoal: CGFloat?
            // Target centre offset from the view centre (view units) and size.
            var off = CGPoint(x: CGFloat(rng.next() - 0.5) * 0.6, y: CGFloat(rng.next() - 0.5) * 0.6)
            var g = AimGuide(lens: lens)
            var readyAt: Double?
            let dt = 1.0 / 30
            var t = 0.0
            while t < 6, readyAt == nil {
                let side = zoom / lens
                let rect = CGRect(x: 0.5 + off.x - side / 2, y: 0.5 + off.y - side / 2, width: side, height: side)
                let out = g.update(target: rect, zoom: zoom, time: t)
                if let z = out.zoomTo { zoomGoal = z }
                if out.ready { readyAt = t; break }
                // The hand: after 0.35 s, moves toward the dot (speed limited, in scene terms),
                // with shake.
                if t > 0.35 {
                    let d = hypot(off.x, off.y)
                    let speed = min(d * 4, 0.9 * zoom / 0.5) * CGFloat(dt)
                    if d > 0 { off.x -= off.x / d * min(speed, d); off.y -= off.y / d * min(speed, d) }
                }
                off.x += CGFloat(rng.gaussian()) * 0.002 * zoom
                off.y += CGFloat(rng.gaussian()) * 0.002 * zoom
                // The zoom ramp (2.2 doublings a second) magnifies the offset.
                if let zg = zoomGoal, zoom < zg {
                    let next = min(zg, zoom * CGFloat(pow(2, 2.2 * dt)))
                    off.x *= next / zoom; off.y *= next / zoom
                    zoom = next
                }
                t += dt
            }
            if let r = readyAt, r <= 3 { fast += 1 }
        }
        XCTAssertGreaterThanOrEqual(fast, 8, "Ready within 3 s in \(fast) of 10 simulated tries")
    }
}

// MARK: - Finding frames

final class ShotFinderTests: XCTestCase {
    private let lenses: [CGFloat] = [1, 2, 4, 8]

    private func input(_ subjects: [StableSubject], faces: [CGRect] = [], zoom: CGFloat = 0.5,
                       image: LumaImage? = nil, landscape: Double = 0) -> ShotFinder.Input {
        ShotFinder.Input(subjects: subjects, landscape: landscape, image: image, zoom: zoom, lenses: lenses, faces: faces)
    }

    func testEveryFrameIsExactlyARealLensView() {
        let person = subject(1, .person, x: 0.4, y: 0.3, w: 0.15, h: 0.5)
        for o in ShotFinder.candidates(input([person])) {
            XCTAssertEqual(o.rect.width, 0.5 / o.lens, accuracy: 1e-6, "\(o.kind) at \(o.lens)×")
            XCTAssertEqual(o.rect.height, o.rect.width, accuracy: 1e-6, "same shape as the view")
        }
    }

    func testAPersonsHeadIsNeverCutAndHasRoom() {
        let person = subject(1, .person, x: 0.42, y: 0.25, w: 0.16, h: 0.55)
        let face = CGRect(x: 0.47, y: 0.27, width: 0.06, height: 0.05)
        let options = ShotFinder.candidates(input([person], faces: [face])).filter { $0.subjectID == 1 }
        XCTAssertFalse(options.isEmpty)
        for o in options {
            let top = ShotFinder.headTop(person.box, faces: [face]).top
            XCTAssertGreaterThan(top, o.rect.minY, "head inside (\(o.lens)×)")
            XCTAssertLessThan((top - o.rect.minY) / o.rect.height, 0.3, "not floating in space")
            XCTAssertTrue(o.rect.contains(CGPoint(x: face.midX, y: face.midY)))
        }
    }

    func testFramesNeverCutAtTheNeckAndAvoidTheKnees() {
        XCTAssertEqual(ShotFinder.cutScore(0.12), 0)
        XCTAssertLessThan(ShotFinder.cutScore(0.76), 0.5)
        XCTAssertLessThan(ShotFinder.cutScore(0.92), 0.5)
        XCTAssertEqual(ShotFinder.cutScore(0.55), 1)
        XCTAssertEqual(ShotFinder.cutScore(1.05), 1)
        XCTAssertLessThan(ShotFinder.cutScore(0.38), 1, "elbows")
        XCTAssertLessThan(ShotFinder.cutScore(0.5), 1, "wrists")
        XCTAssertEqual(ShotFinder.cutScore(0.66), 1, "mid-thigh is fine")
        XCTAssertLessThan(ShotFinder.cutScore(1.01), 0.5, "feet touching the edge")
    }

    func testATurbanOrHatCountsAsTheHead() {
        let person = subject(1, .person, x: 0.4, y: 0.30, w: 0.2, h: 0.6)
        let face = CGRect(x: 0.45, y: 0.33, width: 0.1, height: 0.08)
        let top = ShotFinder.headTop(person.box, faces: [face]).top
        XCTAssertLessThan(top, face.minY - 0.04, "room above the face for what's on the head")
    }

    func testAtMostFourAndAllDifferent() {
        let people = (0..<6).map { subject($0 + 1, .person, x: 0.05 + CGFloat($0) * 0.15, y: 0.3, w: 0.1, h: 0.4) }
        let chosen = ShotFinder.options(input(people))
        XCTAssertLessThanOrEqual(chosen.count, 4)
        for (i, a) in chosen.enumerated() {
            for b in chosen.dropFirst(i + 1) { XCTAssertFalse(ShotFinder.same(a, b)) }
        }
    }

    func testPersonAndSignGiveBothShots() {
        let person = subject(1, .person, x: 0.2, y: 0.3, w: 0.15, h: 0.5)
        let sign = subject(2, .object, x: 0.62, y: 0.35, w: 0.14, h: 0.1)
        let chosen = ShotFinder.options(input([person, sign]))
        XCTAssertTrue(chosen.contains { $0.subjectID == 1 })
        XCTAssertTrue(chosen.contains { $0.subjectID == 2 })
        XCTAssertEqual(chosen.first?.subjectID, 1, "a person comes first")
    }

    func testNothingThereMeansFewOrNoShots() {
        let flat = LumaImage(width: 96, height: 128, pixels: [Float](repeating: 110, count: 96 * 128))
        XCTAssertLessThanOrEqual(ShotFinder.options(input([], image: flat)).count, 1)
    }

    func testNoUltraWideForACloseFace() {
        let person = subject(1, .person, x: 0.2, y: 0.1, w: 0.6, h: 0.9)
        let face = CGRect(x: 0.35, y: 0.15, width: 0.3, height: 0.25)
        let chosen = ShotFinder.candidates(input([person], faces: [face]))
        XCTAssertFalse(chosen.contains { $0.kind == .wide && $0.lens < 1 })
    }

    func testABrightLampGivesALightShot() {
        var px = [Float](repeating: 50, count: 96 * 128)
        for y in 20..<50 { for x in 50..<85 { px[y * 96 + x] = Float(180 + (x + y) % 3 * 20) } }
        let img = LumaImage(width: 96, height: 128, pixels: px)
        XCTAssertTrue(ShotFinder.candidates(input([], image: img)).contains { $0.kind == .light })
    }

    func testSomeoneInFrontIsPenalised() {
        let person = subject(1, .person, x: 0.4, y: 0.3, w: 0.15, h: 0.5)
        let clear = ShotFinder.candidates(input([person])).filter { $0.subjectID == 1 }.map(\.score).max() ?? 0
        let blocker = subject(2, .person, x: 0.42, y: 0.45, w: 0.15, h: 0.45)
        let blocked = ShotFinder.candidates(input([person, blocker])).filter { $0.subjectID == 1 }.map(\.score).max() ?? 0
        XCTAssertLessThan(blocked, clear)
    }
}

// MARK: - Steady options

final class OptionBoardTests: XCTestCase {
    private func option(_ x: CGFloat, score: Double, lens: CGFloat = 2) -> ShotOption {
        ShotOption(kind: .subject, rect: CGRect(x: x, y: 0.3, width: 0.25, height: 0.25), lens: lens, score: score)
    }

    func testSameFrameKeepsItsIdAndItsPlace() {
        var b = OptionBoard()
        b.offer([option(0.3, score: 0.8)])
        let id = b.options[0].id
        b.offer([option(0.32, score: 0.82)])
        XCTAssertEqual(b.options[0].id, id)
        XCTAssertEqual(b.options[0].rect.minX, 0.3, "pinned, no jitter")
    }

    func testTheBestOnlyChangesWhenClearlyBetter() {
        var b = OptionBoard()
        b.offer([option(0.1, score: 0.8), option(0.6, score: 0.7)])
        let best = b.options[0].id
        b.offer([option(0.6, score: 0.84), option(0.1, score: 0.8)])
        XCTAssertEqual(b.options[0].id, best, "a little better isn't enough")
        b.offer([option(0.6, score: 0.95), option(0.1, score: 0.8)])
        XCTAssertNotEqual(b.options[0].id, best)
    }
}

// MARK: - Labels and tips

final class PickerTextTests: XCTestCase {
    func testReadsAGoodAnswer() {
        let a = PickerText.parse("2 | Friend by the window | Ask them to face the light", count: 3)
        XCTAssertEqual(a?.choice, 1)
        XCTAssertEqual(a?.label, "Friend by the window")
        XCTAssertEqual(a?.tip, "Ask them to face the light")
    }

    func testDropsWhatBreaksTheRules() {
        let a = PickerText.parse("7 | A truly beautiful golden hour portrait | Move 20 cm left", count: 3)
        XCTAssertNil(a?.choice, "no such frame")
        XCTAssertNil(a?.label, "too long")
        XCTAssertNil(a?.tip, "numbers (coordinates) are never trusted")
        XCTAssertNil(PickerText.parse("I think the second one is best.", count: 3))
        XCTAssertNil(PickerText.cleanLabel("Cat"), "one word isn't a label")
    }

    func testDescribesFramesInWords() {
        let o = ShotOption(kind: .subject, rect: CGRect(x: 0.1, y: 0.2, width: 0.25, height: 0.25), lens: 2, score: 1,
                           subjectKind: .person)
        XCTAssertEqual(PickerText.describe(o), "a person, on the left, 2x lens")
    }
}

// MARK: - Timing

final class FindTimesTests: XCTestCase {
    func testCountsFramesAndReadyAgainstTheGoals() {
        var t = FindTimes()
        t.steady(at: 10)
        XCTAssertEqual(t.framesShown(at: 10.6)!, 0.6, accuracy: 1e-9)
        _ = t.picked(at: 11, how: "tapped a dot")
        t.firstMove(at: 11.3)
        t.zoomStarted(at: 12)
        t.zoomDone(at: 12.6)
        XCTAssertEqual(t.ready(at: 13.2)!, 2.2, accuracy: 1e-9)
        XCTAssertNil(t.ready(at: 13.5), "only the first Ready counts")
        _ = t.picked(at: 20, how: "tapped your own")
        t.ready(at: 24)
        t.end()
        XCTAssertEqual(t.summary, "Ready within 3 s: 1 of 2 tries · frames within 1 s: 1 of 1")
        XCTAssertTrue(FindTimes.line(t.allTries[0]).contains("Ready 2.2 s"))
    }
}
