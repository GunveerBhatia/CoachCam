import CoreGraphics
import CoreImage
import XCTest
@testable import CoachCam

/// A test photo: sky-ish top, a window of light, a person (skin of a given tone) in the middle,
/// darker ground.
func testPhoto(skin: (Float, Float, Float), width: Int = 48, height: Int = 64, dark: Bool = false) -> ColorGrid {
    var g = ColorGrid(width: width, height: height, color: (0.4, 0.42, 0.45))
    for y in 0..<height {
        for x in 0..<width {
            let i = y * width + x
            let u = Float(x) / Float(width), v = Float(y) / Float(height)
            var c: (Float, Float, Float) = v < 0.35 ? (0.55, 0.62, 0.72) : (v > 0.8 ? (0.18, 0.17, 0.15) : (0.42, 0.40, 0.38))
            if u > 0.7, v < 0.25 { c = (0.98, 0.97, 0.95) }                       // A bright window.
            if abs(u - 0.45) < 0.12, v > 0.3, v < 0.5 { c = skin }               // A face.
            if abs(u - 0.45) < 0.16, v >= 0.5, v < 0.85 { c = (0.2, 0.25, 0.45) }  // A blue top.
            if dark { c = (c.0 * 0.3, c.1 * 0.3, c.2 * 0.3) }
            g.r[i] = c.0; g.g[i] = c.1; g.b[i] = c.2
        }
    }
    return g
}

/// Several skin tones (from very light to very dark).
let skinTones: [(Float, Float, Float)] = [(0.93, 0.78, 0.68), (0.82, 0.62, 0.48), (0.62, 0.42, 0.30), (0.42, 0.27, 0.19), (0.25, 0.16, 0.12)]

final class ColorGridTests: XCTestCase {
    func testFindsSkinOfEveryTone() {
        for tone in skinTones {
            let g = ColorGrid(width: 2, height: 2, color: tone)
            XCTAssertTrue(g.isSkin(0), "tone \(tone)")
        }
        XCTAssertFalse(ColorGrid(width: 1, height: 1, color: (0.2, 0.25, 0.45)).isSkin(0), "blue isn't skin")
        XCTAssertFalse(ColorGrid(width: 1, height: 1, color: (0.5, 0.5, 0.5)).isSkin(0), "grey isn't skin")
    }

    func testStats() {
        let s = PhotoStats(testPhoto(skin: skinTones[1]))
        XCTAssertGreaterThan(s.skin, 0.02)
        XCTAssertGreaterThan(s.clipped, 0.02, "the window")
        XCTAssertGreaterThan(s.high, 0.9)
        let dark = PhotoStats(testPhoto(skin: skinTones[1], dark: true))
        XCTAssertLessThan(dark.meanLuma, 0.2)
    }
}

final class LookTests: XCTestCase {
    func testEightOriginalLooksBestFitFirst() {
        XCTAssertEqual(Look.allCases.count, 8)
        let ranked = LookRecipe.ranked(for: PhotoStats(testPhoto(skin: skinTones[2])))
        XCTAssertEqual(Set(ranked), Set(Look.allCases))
        let night = LookRecipe.ranked(for: PhotoStats(testPhoto(skin: skinTones[2], dark: true)))
        XCTAssertLessThan(night.firstIndex(of: .dusk)!, ranked.firstIndex(of: .dusk)!, "dusk suits a dark photo better")
        let grey = PhotoStats(ColorGrid(width: 8, height: 8, color: (0.5, 0.5, 0.5)))
        XCTAssertEqual(LookRecipe.ranked(for: grey).first, .noir, "no colour: black and white first")
    }

    func testLooksAdaptToThePhoto() {
        let dark = LookRecipe.params(.clean, for: PhotoStats(testPhoto(skin: skinTones[1], dark: true)))
        XCTAssertGreaterThan(dark.exposure, 0.2, "a dark photo is brightened")
        XCTAssertLessThanOrEqual(dark.exposure, 0.4)
        let bright = LookRecipe.params(.clean, for: PhotoStats(testPhoto(skin: skinTones[1])))
        XCTAssertLessThan(bright.highlights, 1, "a blown window is calmed")
    }

    func testSkinIsProtected() {
        for look in Look.allCases {
            let p = LookRecipe.params(look, for: PhotoStats(testPhoto(skin: skinTones[3])))
            XCTAssertLessThanOrEqual(abs(p.warmth), 0.045, "\(look)")
            XCTAssertLessThanOrEqual(p.vibrance, 0.3, "\(look)")
        }
    }

    func testStrengthZeroIsTheOriginal() {
        for look in Look.allCases {
            let p = LookRecipe.params(look, for: PhotoStats(testPhoto(skin: skinTones[0]))).scaled(0)
            XCTAssertEqual(p, .identity, "\(look)")
        }
        let noir = LookRecipe.params(.noir, for: PhotoStats(testPhoto(skin: skinTones[0])))
        XCTAssertEqual(noir.scaled(1).saturation, 0)
        XCTAssertEqual(noir.scaled(0.5).saturation, 0.5, accuracy: 1e-9)
    }

    /// The real renderer on a real picture: every look keeps every skin tone's hue, and
    /// doesn't crush the blacks.
    func testRenderedLooksKeepSkinAndBlacks() throws {
        for tone in skinTones {
            let grid = testPhoto(skin: tone, width: 96, height: 128)
            let image = try XCTUnwrap(ciImage(grid))
            let before = PhotoStats(grid)
            for look in Look.allCases where look != .noir {
                let p = LookRecipe.params(look, for: before)
                let out = try XCTUnwrap(PhotoRenderer.cgImage(PhotoRenderer.apply(p, to: image)))
                let after = try XCTUnwrap(ColorGrid.from(out, width: 96, height: 128))
                let i = 41 * 96 + 43   // Inside the face.
                XCTAssertEqual(hue(after, i), hue(grid, i), accuracy: 9, "\(look) moved skin \(tone)")
                XCTAssertLessThanOrEqual(PhotoStats(after).crushed, before.crushed + 0.03, "\(look) crushed the blacks")
            }
        }
    }
}

final class LookDifferenceTests: XCTestCase {
    /// On a portrait, every two looks differ by a mean colour difference (ΔE) of at least 3,
    /// so swiping always shows a visible change.
    func testEveryTwoLooksAreVisiblyDifferent() throws {
        let grid = testPhoto(skin: skinTones[2], width: 96, height: 128)
        let image = try XCTUnwrap(ciImage(grid))
        let stats = PhotoStats(grid)
        var rendered: [Look: ColorGrid] = [:]
        for look in Look.allCases {
            let p = LookRecipe.params(look, for: stats).scaled(0.8)
            let out = try XCTUnwrap(PhotoRenderer.cgImage(PhotoRenderer.apply(p, to: image)))
            rendered[look] = try XCTUnwrap(ColorGrid.from(out, width: 96, height: 128))
        }
        let looks = Look.allCases
        for i in 0..<looks.count {
            for j in (i + 1)..<looks.count {
                let a = rendered[looks[i]]!, b = rendered[looks[j]]!
                var total = 0.0
                for k in 0..<a.count { total += deltaE(lab(a, k), lab(b, k)) }
                print(String(format: "LOOK-DELTA-E %@-%@ %.2f", looks[i].rawValue, looks[j].rawValue, total / Double(a.count)))
                XCTAssertGreaterThanOrEqual(total / Double(a.count), 3, "\(looks[i]) vs \(looks[j])")
            }
        }
    }
}

final class DarkroomTests: XCTestCase {
    func testLabelsNeverOverlapOrLeaveThePhoto() {
        let fit = CGRect(x: 0, y: 100, width: 390, height: 520)
        let starts = [CGPoint(x: 150, y: 250), CGPoint(x: 160, y: 262), CGPoint(x: 389, y: 400), CGPoint(x: 150, y: 615)]
        let spots = DarkroomView.labelSpots(starts, in: fit)
        XCTAssertEqual(spots.count, starts.count)
        for (i, a) in spots.enumerated() {
            XCTAssertTrue(fit.insetBy(dx: 59, dy: 15).contains(a), "label \(i) at \(a) leaves the photo")
            for b in spots[..<i] {
                XCTAssertFalse(abs(a.x - b.x) < 120 && abs(a.y - b.y) < 30, "labels overlap: \(a) and \(b)")
            }
        }
    }

    private func plan(_ grid: ColorGrid, variant: Int = 0) -> (DarkroomScene, [AreaEdit]) {
        let scene = DarkroomPlan.scene(grid, subject: CGRect(x: 0.3, y: 0.35, width: 0.3, height: 0.5), faces: [])
        return (scene, DarkroomPlan.plan(scene, variant: variant, grid: grid))
    }

    func testFindsTheLightAndTheBrightSpot() {
        let (scene, _) = plan(testPhoto(skin: skinTones[2]))
        let light = try? XCTUnwrap(scene.light)
        XCTAssertGreaterThan(light?.x ?? 0, 0.6, "the window is top right")
        XCTAssertLessThan(light?.y ?? 1, 0.3)
        XCTAssertNotNil(scene.hotspot)
        XCTAssertNotNil(scene.foreground, "darker ground at the bottom")
    }

    func testThreeToFiveSmallSoftEdits() {
        for v in 0..<4 {
            let (_, edits) = plan(testPhoto(skin: skinTones[1]), variant: v)
            XCTAssertGreaterThanOrEqual(edits.count, 3, "variant \(v)")
            XCTAssertLessThanOrEqual(edits.count, 5, "variant \(v)")
            for e in edits { XCTAssertLessThan(abs(e.stops), 0.7, "\(e.label)") }
            XCTAssertEqual(Set(edits.map(\.id)).count, edits.count)
        }
    }

    func testRefreshIsClearlyDifferent() {
        let grid = testPhoto(skin: skinTones[1])
        let plans = (0..<4).map { plan(grid, variant: $0).1 }
        for a in 0..<4 {
            for b in (a + 1)..<4 {
                let ka = plans[a].map { "\($0.kind)" }.joined(), kb = plans[b].map { "\($0.kind)" }.joined()
                let sa = plans[a].map(\.stops), sb = plans[b].map(\.stops)
                XCTAssertTrue(ka != kb || zip(sa, sb).contains { abs($0 - $1) > 0.1 }, "plans \(a) and \(b)")
            }
        }
    }

    func testLabelsAndTheEditsTheyNameMatch() {
        let (_, edits) = plan(testPhoto(skin: skinTones[1]))
        for e in edits {
            switch e.kind {
            case .calmHighlights, .deepenEdges, .deepenShadows: XCTAssertLessThan(e.stops, 0, e.label)
            case .liftSubject, .liftBody, .glow: XCTAssertGreaterThan(e.stops, 0, e.label)
            case .clarity: XCTAssertGreaterThan(e.clarity, 0)
            }
            XCTAssertTrue(e.label.hasPrefix(e.stops < 0 ? "−" : "+"), e.label)
        }
    }

    func testSoftMasks() {
        let e = AreaEdit(id: 0, kind: .liftSubject, area: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5), stops: 0.3)
        XCTAssertEqual(e.weight(at: CGPoint(x: 0.5, y: 0.5)), 1)
        XCTAssertEqual(e.weight(at: CGPoint(x: 0.95, y: 0.5)), 0)
        let mid = e.weight(at: CGPoint(x: 0.69, y: 0.5))
        XCTAssertGreaterThan(mid, 0.05)
        XCTAssertLessThan(mid, 0.95, "soft edge, no hard line (no halo)")
        let edges = AreaEdit(id: 1, kind: .deepenEdges, area: CGRect(x: 0, y: 0, width: 1, height: 1), stops: -0.3)
        XCTAssertEqual(edges.weight(at: CGPoint(x: 0.5, y: 0.5)), 0)
        XCTAssertGreaterThan(edges.weight(at: CGPoint(x: 0.02, y: 0.02)), 0.9)
    }

    func testPullsBackFakeLooks() {
        // A dark photo: deepening would crush it.
        let grid = testPhoto(skin: skinTones[3], dark: true)
        let scene = DarkroomPlan.scene(grid, subject: nil, faces: [])
        let rough = DarkroomPlan.plan(scene, variant: 2)
        let checked = DarkroomPlan.pullBack(rough, grid: grid)
        let before = PhotoStats(grid).crushed
        XCTAssertLessThanOrEqual(PhotoStats(DarkroomPlan.apply(checked, to: grid)).crushed, before + 0.02)
        // Skin keeps its colour under the glow, for every tone.
        for tone in skinTones {
            let g = testPhoto(skin: tone)
            let edits = DarkroomPlan.plan(DarkroomPlan.scene(g, subject: CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3), faces: []),
                                          variant: 1, grid: g)
            XCTAssertLessThanOrEqual(DarkroomPlan.skinShift(edits, grid: g), 2, "tone \(tone) (degrees of hue)")
        }
    }

    func testScribblesSitOnTheRealArea() {
        let (_, edits) = plan(testPhoto(skin: skinTones[1]))
        for e in edits {
            let pts = Scribble.points(for: e)
            XCTAssertGreaterThanOrEqual(pts.count, 6, e.label)
            for p in pts {
                XCTAssertGreaterThan(e.weight(at: p), 0.3, "\(e.label) scribble off its area at \(p)")
            }
        }
    }

    /// The real renderer: an edit changes its area and leaves the far side alone.
    func testRenderedEditStaysInItsArea() throws {
        let grid = ColorGrid(width: 96, height: 128, color: (0.4, 0.4, 0.4))
        let image = try XCTUnwrap(ciImage(grid))
        let e = AreaEdit(id: 0, kind: .liftSubject, area: CGRect(x: 0, y: 0, width: 0.4, height: 0.3), stops: 0.5)
        let out = try XCTUnwrap(PhotoRenderer.cgImage(PhotoRenderer.apply([e], to: image)))
        let after = try XCTUnwrap(ColorGrid.from(out, width: 96, height: 128))
        let inside = after.luma(19 * 96 + 19), outside = after.luma(110 * 96 + 85)
        XCTAssertGreaterThan(inside, 0.47, "top-left was brightened (upright coordinates)")
        XCTAssertEqual(outside, 0.4, accuracy: 0.02)
    }
}

// MARK: - Helpers

func ciImage(_ g: ColorGrid) -> CIImage? {
    var bytes = [UInt8](repeating: 255, count: g.count * 4)
    for i in 0..<g.count {
        bytes[i * 4] = UInt8(max(0, min(255, g.r[i] * 255)))
        bytes[i * 4 + 1] = UInt8(max(0, min(255, g.g[i] * 255)))
        bytes[i * 4 + 2] = UInt8(max(0, min(255, g.b[i] * 255)))
    }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let provider = CGDataProvider(data: Data(bytes) as CFData),
          let cg = CGImage(width: g.width, height: g.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: g.width * 4,
                           space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    return CIImage(cgImage: cg)
}

func hue(_ g: ColorGrid, _ i: Int) -> Double {
    let r = Double(g.r[i]), gg = Double(g.g[i]), b = Double(g.b[i])
    let mx = max(r, gg, b), mn = min(r, gg, b)
    guard mx - mn > 0.001 else { return 0 }
    if mx == r { return 60 * ((gg - b) / (mx - mn)) }
    if mx == gg { return 60 * (2 + (b - r) / (mx - mn)) }
    return 60 * (4 + (r - gg) / (mx - mn))
}

/// sRGB (0–1) to CIELAB (D65).
func lab(_ g: ColorGrid, _ i: Int) -> (Double, Double, Double) {
    func lin(_ c: Float) -> Double { let v = Double(c); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    let r = lin(g.r[i]), gg = lin(g.g[i]), b = lin(g.b[i])
    let x = (0.4124 * r + 0.3576 * gg + 0.1805 * b) / 0.95047
    let y = 0.2126 * r + 0.7152 * gg + 0.0722 * b
    let z = (0.0193 * r + 0.1192 * gg + 0.9505 * b) / 1.08883
    func f(_ t: Double) -> Double { t > 0.008856 ? pow(t, 1.0 / 3) : 7.787 * t + 16.0 / 116 }
    return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
}

func deltaE(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
    ((a.0 - b.0) * (a.0 - b.0) + (a.1 - b.1) * (a.1 - b.1) + (a.2 - b.2) * (a.2 - b.2)).squareRoot()
}
