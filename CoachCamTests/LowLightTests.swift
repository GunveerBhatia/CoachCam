import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import CoachCam

/// Build 30's dark, smeared, backlit indoor selfie: low light, backlit face and lamp-in-frame
/// cases through the real light, face-exposure and hands-free logic.
///
/// The camera is simulated: the face's preview brightness responds to the exposure bias
/// (≈2.2 EV per doubling of luma) two frames late, like auto-exposure settling. Only a real
/// iPhone shows how the actual camera responds.
final class LightPolicyTests: XCTestCase {
    private func reading(iso: Double, shutter: Double, maxISO: Double = 3000, offset: Double = 0) -> ExposureReading {
        ExposureReading(iso: iso, duration: shutter, maxISO: maxISO, targetOffset: offset)
    }

    func testDaylightAllowsCapAndKeepsFastPath() {
        var p = LightPolicy()
        let s = p.update(reading(iso: 50, shutter: 1.0 / 500), time: 0)
        XCTAssertFalse(s.dim)
        XCTAssertTrue(s.capAllowed)
    }

    /// The build 30 case: a lamp makes the picture look bright, but the camera is at ISO 1000,
    /// 1/30 s. That is low light: quality processing, and never a shutter cap.
    func testDarkRoomWithLampIsLowLightAndNeverCapped() {
        var p = LightPolicy()
        for i in 0..<40 {
            let s = p.update(reading(iso: 1000, shutter: 1.0 / 30), time: Double(i) * 0.25)
            XCTAssertTrue(s.dim)
            XCTAssertFalse(s.capAllowed, "never cap when light is low")
        }
    }

    func testOrdinaryIndoorLightNeitherDimNorCapped() {
        var p = LightPolicy()
        let s = p.update(reading(iso: 200, shutter: 1.0 / 60), time: 0)
        XCTAssertFalse(s.dim)
        XCTAssertFalse(s.capAllowed, "cap only in clearly good light")
    }

    /// Auto-exposure trades shutter time for ISO when the cap goes on, so ISO × time stays the
    /// same: the cap can't switch itself off and on. Scene light near the threshold with noise.
    func testCapDoesNotFlicker() {
        var p = LightPolicy()
        var rng = SeededRandom(seed: 5)
        var changes = 0
        var last = p.state
        for i in 0..<160 {   // 40 s at 4 readings a second.
            let need = 2.6 + rng.gaussian() * 0.4           // Hovers around the cap thresholds.
            let shutter = p.state.capAllowed ? 1.0 / 250 : 1.0 / 60
            let s = p.update(reading(iso: need / shutter, shutter: shutter), time: Double(i) * 0.25)
            if s != last { changes += 1; last = s }
        }
        XCTAssertLessThanOrEqual(changes, 4, "\(changes) changes in 40 s")
    }

    func testLowLightDoesNotFlickerAtItsThreshold() {
        var p = LightPolicy()
        var rng = SeededRandom(seed: 6)
        var changes = 0
        var last = p.state.dim
        for i in 0..<160 {
            let need = 9.5 + rng.gaussian() * 1.0
            let s = p.update(reading(iso: need * 30, shutter: 1.0 / 30), time: Double(i) * 0.25)
            if s.dim != last { changes += 1; last = s.dim }
        }
        XCTAssertLessThanOrEqual(changes, 2)
    }

    /// If the capped picture can't reach its exposure (ISO near max, or too dark), the cap goes
    /// at once.
    func testCapDroppedAtOnceWhenPictureCannotBeExposed() {
        var p = LightPolicy()
        XCTAssertTrue(p.update(reading(iso: 50, shutter: 1.0 / 500), time: 0).capAllowed)
        XCTAssertFalse(p.update(reading(iso: 2000, shutter: 1.0 / 250, maxISO: 3000), time: 0.25).capAllowed)
        var q = LightPolicy()
        XCTAssertTrue(q.update(reading(iso: 50, shutter: 1.0 / 500), time: 0).capAllowed)
        XCTAssertFalse(q.update(reading(iso: 400, shutter: 1.0 / 250, offset: -1.2), time: 0.25).capAllowed)
    }

    func testExposureNoteNamesEverything() {
        let note = ExposureNote(camera: "front", iso: 1250, duration: 1.0 / 30, bias: 1.2, quality: "quality",
                                fastCapture: false, lowLight: true, cap: nil, faceLuma: 0.21, faceMetering: true).text
        for part in ["front camera", "ISO 1250", "1/30 s", "+1.2 EV", "quality quality", "fast capture off",
                     "cap off", "light LOW", "face brightness 0.21"] {
            XCTAssertTrue(note.contains(part), "missing \(part) in: \(note)")
        }
    }
}

final class FaceExposureTests: XCTestCase {
    /// A face whose true brightness at bias 0 is `base`; returns the bias over time and the
    /// last result.
    private func run(base: Double, seconds: Double = 4, dim: Bool = false, noise: Double = 0.03,
                     policy: inout FaceExposurePolicy) -> (biases: [Double], last: FaceExposurePolicy.Output) {
        var rng = SeededRandom(seed: 3)
        var applied = [0.0, 0.0]   // Camera responds two frames late.
        var biases: [Double] = []
        var last = FaceExposurePolicy.Output(bias: 0, meterPoint: nil, faceTooDark: false)
        for k in 0..<Int(seconds * 8) {
            let luma = min(1, base * pow(2, applied[0] / 2.2)) * (1 + rng.gaussian() * noise)
            last = policy.update(faceLuma: luma, faceCenter: CGPoint(x: 0.5, y: 0.35), time: Double(k) * 0.125, dim: dim)
            applied = [applied[1], last.bias]
            biases.append(last.bias)
        }
        return (biases, last)
    }

    func testBacklitFaceIsBrightenedWithinTheLimit() {
        var p = FaceExposurePolicy()
        let r = run(base: 0.10, policy: &p)
        XCTAssertEqual(r.last.bias, 2.0, accuracy: 0.01, "raised to the safe limit")
        XCTAssertLessThanOrEqual(r.biases.max() ?? 0, 2.0)
        XCTAssertEqual(r.last.meterPoint, CGPoint(x: 0.5, y: 0.35), "meters at the face")
        XCTAssertFalse(r.last.faceTooDark, "0.10 → ~0.19 after +2 EV: bright enough to shoot")
        XCTAssertGreaterThanOrEqual(r.biases[16], 1.5, "most of the way within 2 s")
    }

    func testLowLightUsesASmallerLimit() {
        var p = FaceExposurePolicy()
        XCTAssertEqual(run(base: 0.10, dim: true, policy: &p).last.bias, 1.0, accuracy: 0.01)
    }

    /// Lamp in frame, face almost black: even the most bias leaves it too dark → hands-free waits.
    func testAlmostBlackFaceIsTooDark() {
        var p = FaceExposurePolicy()
        let r = run(base: 0.04, policy: &p)
        XCTAssertTrue(r.last.faceTooDark)
    }

    func testWellLitFaceIsLeftAlone() {
        var p = FaceExposurePolicy()
        let r = run(base: 0.42, policy: &p)
        XCTAssertEqual(r.biases.max() ?? 1, 0, accuracy: 0.001)
    }

    func testNoHunting() {
        var p = FaceExposurePolicy()
        let b = run(base: 0.28, seconds: 10, noise: 0.05, policy: &p).biases
        var turns = 0
        for i in 2..<b.count where (b[i] - b[i - 1]) * (b[i - 1] - b[i - 2]) < 0 { turns += 1 }
        XCTAssertLessThanOrEqual(turns, 2, "bias went up and down \(turns) times")
    }

    func testBackToNormalWhenTheFaceIsGone() {
        var p = FaceExposurePolicy()
        _ = run(base: 0.1, seconds: 2, policy: &p)
        let soon = p.update(faceLuma: nil, faceCenter: nil, time: 2.3, dim: false)
        XCTAssertGreaterThan(soon.bias, 0, "a brief miss keeps the exposure")
        let later = p.update(faceLuma: nil, faceCenter: nil, time: 3.2, dim: false)
        XCTAssertEqual(later.bias, 0)
        XCTAssertNil(later.meterPoint)
    }

    func testYourTapWins() {
        var p = FaceExposurePolicy()
        _ = run(base: 0.1, seconds: 2, policy: &p)
        p.userTapped()
        let r = run(base: 0.1, seconds: 2, policy: &p)
        XCTAssertEqual(r.biases.max() ?? 1, 0, "face metering stays off after your tap")
        XCTAssertNil(r.last.meterPoint)
        p.release()
        XCTAssertGreaterThan(run(base: 0.1, seconds: 2, policy: &p).last.bias, 1)
    }

    func testFaceOfTheSubjectIsUsed() {
        let person = subject(1, .person, x: 0.3, y: 0.2, w: 0.4, h: 0.7)
        let shot = ShotPlanner().rawShots([person]).first
        let inside = FaceSample(box: CGRect(x: 0.42, y: 0.22, width: 0.16, height: 0.14), luma: 0.1)
        let outside = FaceSample(box: CGRect(x: 0.8, y: 0.1, width: 0.1, height: 0.1), luma: 0.6)
        XCTAssertEqual(SmartCamera.subjectFace(shot, faces: [outside, inside]), inside)
        XCTAssertNil(SmartCamera.subjectFace(nil, faces: [inside]))
    }

    /// Bright lamp all around, dark face in the middle: the face's own brightness is measured.
    func testFaceBrightnessIgnoresTheBrightBackground() {
        let w = 120, h = 160
        var plane = [UInt8](repeating: 245, count: w * h)
        for y in 40..<80 { for x in 40..<80 { plane[y * w + x] = 20 } }
        plane.withUnsafeBufferPointer { buf in
            let face = LumaPlane.mean(pixels: buf.baseAddress!, width: w, height: h, rowBytes: w,
                                      rect: CGRect(x: 40.0 / 120, y: 40.0 / 160, width: 40.0 / 120, height: 40.0 / 160))
            let all = LumaPlane.mean(pixels: buf.baseAddress!, width: w, height: h, rowBytes: w,
                                     rect: CGRect(x: 0, y: 0, width: 1, height: 1))
            XCTAssertEqual(face, 20.0 / 255, accuracy: 0.01)
            XCTAssertGreaterThan(all, 0.85)
        }
    }
}

final class LowLightHandsFreeTests: XCTestCase {
    /// Full chain for a person whose face has brightness `faceBase` at bias 0, in light that
    /// needs `shutter` seconds. Returns hands-free photo times and whether "Find more light" showed.
    private func replay(faceBase: Double, shutter: Double, rotation: Double = 0.02,
                        seconds: Double = 5) -> (fired: [Double], tooDark: Bool) {
        var stabilizer = SubjectStabilizer()
        var planner = ShotPlanner()
        var decider = CaptureDecider()
        var face = FaceExposurePolicy()
        var rng = SeededRandom(seed: 11)
        var applied = [0.0, 0.0]
        var fired: [Double] = []
        var tooDark = false
        let person = Candidate(kind: .person, box: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.75), confidence: 0.9, eyesOpen: true)
        for k in 0..<Int(seconds * 8) {
            let t = Double(k) * 0.125
            var c = person
            c.box = c.box.offsetBy(dx: CGFloat(rng.gaussian() * 0.01), dy: CGFloat(rng.gaussian() * 0.01))
            planner.update(stabilizer.update(FrameObservation(time: t, candidates: [c], landscapeScore: 0)), time: t)
            let shot = planner.shots.first
            let luma = min(1, faceBase * pow(2, applied[0] / 2.2)) * (1 + rng.gaussian() * 0.03)
            let out = face.update(faceLuma: shot == nil ? nil : luma, faceCenter: CGPoint(x: 0.5, y: 0.3), time: t, dim: shutter >= 1.0 / 30)
            applied = [applied[1], out.bias]
            tooDark = tooDark || out.faceTooDark
            let input = CaptureDecider.Inputs.make(shot: shot, time: t, rotationRate: rotation,
                                                   sharpness: 30 * (1 + rng.gaussian() * 0.05), fingerprint: 0x1234,
                                                   paused: false, faceTooDark: out.faceTooDark, exposureDuration: shutter,
                                                   exposureSettling: out.settling)
            if decider.evaluate(input).decision == .capture { fired.append(t) }
        }
        return (fired, tooDark)
    }

    func testWellLitPersonStillFiresFast() {
        let r = replay(faceBase: 0.45, shutter: 1.0 / 120)
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 1.25)
        XCTAssertFalse(r.tooDark)
    }

    /// Backlit (window or lamp behind): face metering brightens the face, then it fires.
    func testBacklitFaceIsBrightenedThenFires() {
        let r = replay(faceBase: 0.12, shutter: 1.0 / 60)
        XCTAssertFalse(r.fired.isEmpty, "never fired")
        XCTAssertGreaterThanOrEqual(r.fired.first ?? 0, 1.0, "waits for the face exposure to settle")
        XCTAssertLessThanOrEqual(r.fired.first ?? 99, 3.0)
    }

    /// Dark room, face almost black: hands-free never shoots and says "Find more light".
    func testAlmostBlackFaceNeverAutoShoots() {
        let r = replay(faceBase: 0.04, shutter: 1.0 / 15)
        XCTAssertTrue(r.fired.isEmpty, "fired at \(r.fired)")
        XCTAssertTrue(r.tooDark)
    }

    /// Low light with a slow shutter: a small hand shake would smear, so it waits.
    func testSlowShutterWithShakeWaits() {
        let r = replay(faceBase: 0.4, shutter: 1.0 / 15, rotation: 0.12)
        XCTAssertTrue(r.fired.isEmpty, "fired at \(r.fired)")
    }

    func testSlowShutterHeldStillFires() {
        let r = replay(faceBase: 0.4, shutter: 1.0 / 15, rotation: 0.02)
        XCTAssertFalse(r.fired.isEmpty)
    }
}

final class ExifTests: XCTestCase {
    /// A JPEG with camera EXIF, like an iPhone photo.
    private func photoWithExif() -> Data {
        let base = TestImages.quarters()
        let source = CGImageSourceCreateWithData(base as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
        let exif: [CFString: Any] = [kCGImagePropertyExifISOSpeedRatings: [800],
                                     kCGImagePropertyExifExposureTime: 1.0 / 30,
                                     kCGImagePropertyExifExposureBiasValue: 1.0,
                                     kCGImagePropertyExifLensModel: "Test lens"]
        CGImageDestinationAddImage(dest, image, [kCGImagePropertyExifDictionary: exif] as CFDictionary)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    func testOriginalExifIsRead() {
        let summary = ExposureNote.exifSummary(photoWithExif())
        XCTAssertTrue(summary.contains("ISO 800"), summary)
        XCTAssertTrue(summary.contains("1/30 s"), summary)
        XCTAssertTrue(summary.contains("+1.0 EV"), summary)
    }

    /// The framed photo keeps the camera's EXIF (the original is saved byte for byte).
    func testFramedPhotoKeepsExif() throws {
        let rendered = try XCTUnwrap(FrameRenderer.render(photoWithExif(), frame: CGRect(x: 0.1, y: 0.1, width: 0.6, height: 0.6)))
        let summary = ExposureNote.exifSummary(rendered.data)
        XCTAssertTrue(summary.contains("ISO 800"), summary)
        XCTAssertTrue(summary.contains("1/30 s"), summary)
        XCTAssertTrue(summary.contains("Test lens"), summary)
    }
}
