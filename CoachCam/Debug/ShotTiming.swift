import Foundation
import ImageIO

/// How long each step of one photo took. All times are `CACurrentMediaTime()` seconds,
/// measured from the moment your finger touched the shutter (`tap`).
///
/// Pure value type (no camera code) so it can be unit-tested.
struct ShotTiming: Equatable {
    var number: Int
    var tap: Double
    /// The camera queue picked up the request.
    var queued: Double?
    /// AVFoundation said "shutter firing now".
    var shutterFired: Double?
    /// When the picture was really exposed (the photo's own timestamp).
    var frameTime: Double?
    /// The finished image arrived from the camera.
    var photoReady: Double?
    /// The file was written to the app's storage and read back to confirm it.
    var fileWritten: Double?
    /// Photos confirmed the save.
    var savedToPhotos: Double?

    var zeroShutterLag = false
    var responsive = false
    var fastCapture = false
    var lens = "?"
    var zoom = 1.0
    /// Camera, ISO, shutter, bias, quality mode, cap, face brightness at the press.
    var exposure = ""

    init(number: Int, tap: Double) {
        self.number = number
        self.tap = tap
    }

    /// Milliseconds from the tap to `time` (negative = before the tap), or nil.
    func ms(_ time: Double?) -> Int? {
        guard let time else { return nil }
        return Int(((time - tap) * 1000).rounded())
    }

    /// The real shutter delay: tap → moment the picture was exposed. Falls back to
    /// tap → "shutter firing" when the photo has no usable timestamp.
    /// Timestamps more than 2 s away from the tap are treated as unusable.
    var shutterDelayMs: Int? {
        if let frame = ms(frameTime), abs(frame) < 2000 { return frame }
        return ms(shutterFired)
    }

    /// Whether `shutterDelayMs` came from the photo's own timestamp (true) or the fallback.
    var shutterDelayIsReal: Bool {
        if let frame = ms(frameTime), abs(frame) < 2000 { return true }
        return false
    }

    /// One log line, e.g.
    /// "Shot 3: shutter delay 12 ms (photo timestamp) · fired 35 · photo ready 290 · file 305 · Photos 520 ms · Main 1x · ZSL on, responsive on, fast on"
    var summary: String {
        func part(_ label: String, _ value: Int?) -> String? { value.map { "\(label) \($0)" } }
        let delay = shutterDelayMs.map { "shutter delay \($0) ms (\(shutterDelayIsReal ? "photo timestamp" : "shutter callback"))" }
            ?? "shutter delay unknown"
        let steps = [part("fired", ms(shutterFired)), part("photo ready", ms(photoReady)),
                     part("file", ms(fileWritten)), part("Photos", ms(savedToPhotos))].compactMap { $0 }
        let zoomText = zoom < 1 ? String(format: "%.1fx", zoom) : String(format: "%gx", (zoom * 10).rounded() / 10)
        let flags = "ZSL \(zeroShutterLag ? "on" : "off"), responsive \(responsive ? "on" : "off"), fast \(fastCapture ? "on" : "off")"
        return "Shot \(number): \(delay) · \(steps.joined(separator: " · ")) ms · \(lens) \(zoomText) · \(flags)"
    }
}

/// Running averages for the debug screen.
enum TimingStats {
    /// Median of the values (nil when empty). Median, not mean, so one slow shot doesn't skew it.
    static func median(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}

/// One line describing how a photo was exposed (for the shot log).
struct ExposureNote: Equatable {
    var camera: String
    var iso: Double
    var duration: Double
    var bias: Double
    var quality: String
    var fastCapture: Bool
    var lowLight: Bool
    var cap: Double?
    var faceLuma: Double?
    var faceMetering: Bool

    /// ISO, shutter time and exposure bias as written in a photo's own EXIF (proves the EXIF
    /// is there, and shows what the camera really used).
    static func exifSummary(_ data: Data) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] else { return "no EXIF" }
        let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first?.intValue
        let time = (exif[kCGImagePropertyExifExposureTime] as? NSNumber)?.doubleValue
        let bias = (exif[kCGImagePropertyExifExposureBiasValue] as? NSNumber)?.doubleValue
        let lens = exif[kCGImagePropertyExifLensModel] as? String
        var parts: [String] = []
        parts.append(iso.map { "ISO \($0)" } ?? "ISO ?")
        if let time, time > 0 {
            parts.append(time >= 0.5 ? String(format: "%.1f s", time) : "1/\(Int((1 / time).rounded())) s")
        } else {
            parts.append("shutter ?")
        }
        parts.append(bias.map { String(format: "bias %+.1f EV", $0) } ?? "bias ?")
        if let lens { parts.append(lens) }
        return parts.joined(separator: " · ")
    }

    var text: String {
        let shutter = duration > 0 && duration.isFinite
            ? (duration >= 0.5 ? String(format: "%.1f s", duration) : "1/\(Int((1 / duration).rounded())) s") : "?"
        let capText = cap.map { "cap 1/\(Int((1 / $0).rounded())) s" } ?? "cap off"
        let face = faceLuma.map { String(format: "face brightness %.2f%@", $0, faceMetering ? " (metered on face)" : "") } ?? "no face"
        return String(format: "%@ camera · ISO %.0f · %@ · bias %+.1f EV · quality %@ · fast capture %@ · %@ · light %@ · %@",
                      camera, iso, shutter, bias, quality, fastCapture ? "on" : "off", capText,
                      lowLight ? "LOW" : "good", face)
    }
}
