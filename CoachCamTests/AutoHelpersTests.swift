import XCTest
@testable import CoachCam

final class AutoHelpersTests: XCTestCase {
    // MARK: Sharpness and fingerprints

    private func checkerboard(_ w: Int, _ h: Int, cell: Int) -> [UInt8] {
        (0..<(w * h)).map { i in ((i % w) / cell + (i / w) / cell) % 2 == 0 ? 30 : 220 }
    }

    private func boxBlur(_ g: [UInt8], _ w: Int, _ h: Int, radius: Int) -> [UInt8] {
        var out = g
        for y in 0..<h {
            for x in 0..<w {
                var sum = 0, n = 0
                for dy in -radius...radius { for dx in -radius...radius {
                    let xx = x + dx, yy = y + dy
                    if xx >= 0, yy >= 0, xx < w, yy < h { sum += Int(g[yy * w + xx]); n += 1 }
                } }
                out[y * w + x] = UInt8(sum / n)
            }
        }
        return out
    }

    func testBlurLowersSharpness() {
        let sharp = checkerboard(64, 64, cell: 4)
        let blurred = boxBlur(sharp, 64, 64, radius: 2)
        XCTAssertGreaterThan(ImageMetrics.sharpness(gray: sharp, width: 64, height: 64),
                             3 * ImageMetrics.sharpness(gray: blurred, width: 64, height: 64))
        XCTAssertEqual(ImageMetrics.sharpness(gray: [UInt8](repeating: 128, count: 64 * 64), width: 64, height: 64), 0)
    }

    func testFingerprintsOfSimilarPicturesAreClose() {
        let base: [UInt8] = (0..<72).map { UInt8(($0 * 37) % 251) }
        var noisy = base
        noisy[10] = noisy[10] &+ 2
        let different: [UInt8] = base.reversed()
        let a = ImageMetrics.fingerprint(gray9x8: base)
        XCTAssertLessThanOrEqual(ImageMetrics.distance(a, ImageMetrics.fingerprint(gray9x8: noisy)), 2)
        XCTAssertGreaterThan(ImageMetrics.distance(a, ImageMetrics.fingerprint(gray9x8: different)), 15)
    }

    // MARK: Eyes and level

    func testEyeOpenness() {
        let open = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.3), CGPoint(x: 2, y: 0), CGPoint(x: 1, y: -0.3)]
        let closed = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0.03), CGPoint(x: 2, y: 0), CGPoint(x: 1, y: -0.03)]
        XCTAssertEqual(ImageMetrics.eyesOpen(left: open, right: open), true)
        XCTAssertEqual(ImageMetrics.eyesOpen(left: closed, right: closed), false)
        XCTAssertNil(ImageMetrics.eyesOpen(left: [], right: []))
    }

    func testLevelError() {
        XCTAssertEqual(ImageMetrics.levelError(gravityX: 0, gravityY: -1), 0, accuracy: 0.01)    // Portrait, upright.
        XCTAssertEqual(ImageMetrics.levelError(gravityX: -1, gravityY: 0), 0, accuracy: 0.01)    // Landscape.
        let tilt = 5.0 * .pi / 180
        XCTAssertEqual(ImageMetrics.levelError(gravityX: sin(tilt), gravityY: -cos(tilt)), 5, accuracy: 0.01)
    }

    // MARK: Composition

    func testComposition() {
        let thirds = subject(1, .object, x: 0.23, y: 0.23, w: 0.2, h: 0.2)        // Centre ≈ (1/3, 1/3).
        let cutOff = subject(2, .object, x: 0.0, y: 0.4, w: 0.2, h: 0.2)
        let headCut = subject(3, .person, x: 0.3, y: 0.0, w: 0.3, h: 0.5)
        let corner = subject(4, .object, x: 0.82, y: 0.82, w: 0.15, h: 0.15)
        XCTAssertGreaterThan(Composition.score(thirds, levelErrorDegrees: nil), 0.9)
        XCTAssertLessThan(Composition.score(cutOff, levelErrorDegrees: nil), 0.5)
        XCTAssertLessThan(Composition.score(headCut, levelErrorDegrees: nil), 0.5)
        XCTAssertLessThan(Composition.score(corner, levelErrorDegrees: nil), 0.6)
        let scene = StableSubject.scene(confidence: 0.8)
        XCTAssertEqual(Composition.score(scene, levelErrorDegrees: 0.5), 1)
        XCTAssertLessThan(Composition.score(scene, levelErrorDegrees: 5), 0.6)
    }

    // MARK: Earlier, sharper frame

    func testOffersAClearlySharperEarlierFrame() {
        let frames = [0.2, 0.32, 0.45, 0.57, 0.7, 0.82, 0.95, 1.07].enumerated().map {
            SharperFramePicker.Frame(time: $0.element, sharpness: $0.offset == 3 ? 80 : 20)
        }
        XCTAssertEqual(SharperFramePicker.pick(frames, tapTime: 1.08), 3)
    }

    func testNoOfferWhenTheTapMomentIsSharpEnough() {
        let frames = [0.5, 0.6, 0.7, 0.8, 0.9, 1.0].map { SharperFramePicker.Frame(time: $0, sharpness: 50) }
        XCTAssertNil(SharperFramePicker.pick(frames, tapTime: 1.0))
        XCTAssertNil(SharperFramePicker.pick([], tapTime: 1.0))
        // Nothing near the tap: no reference, no offer.
        XCTAssertNil(SharperFramePicker.pick([SharperFramePicker.Frame(time: 0.2, sharpness: 99)], tapTime: 1.0))
    }

    // MARK: Faster shutter and heat

    func testMotionShutterHysteresisAndDarkness() {
        var p = MotionShutterPolicy()
        XCTAssertEqual(p.update(motion: 0.1, brightness: 0.5), .normal)
        XCTAssertEqual(p.update(motion: 0.3, brightness: 0.5), .fast)
        XCTAssertEqual(p.update(motion: 0.2, brightness: 0.5), .fast, "Stays fast between the thresholds")
        XCTAssertEqual(p.update(motion: 0.7, brightness: 0.5), .faster)
        XCTAssertEqual(p.update(motion: 0.5, brightness: 0.5), .faster)
        XCTAssertEqual(p.update(motion: 0.3, brightness: 0.5), .fast)
        XCTAssertEqual(p.update(motion: 0.05, brightness: 0.5), .normal)
        XCTAssertEqual(p.update(motion: 0.9, brightness: 0.1), .normal, "Never in dim light")
        XCTAssertEqual(MotionShutterPolicy.Level.faster.maxExposure, 1.0 / 250)
    }

    func testThermalPolicySlowsDown() {
        let rates = (0...3).map { ThermalPolicy.analysisRate(thermalState: $0) }
        XCTAssertEqual(rates, rates.sorted(by: >))
        XCTAssertEqual(rates.last, 0)
        XCTAssertFalse(ThermalPolicy.frameMemoryAllowed(thermalState: 2))
        XCTAssertFalse(ThermalPolicy.autoAllowed(thermalState: 3))
    }
}
