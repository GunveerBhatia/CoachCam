import Foundation

/// Plain-language record of why each hands-free photo did or didn't happen, for the owner to
/// share (Settings → Share shot log). Also mirrored into the main log.
///
/// Main thread only.
final class ShotLog: ObservableObject {
    static let shared = ShotLog()

    @Published private(set) var lines: [String] = []
    private let maxLines = 3000
    private let started = Date()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    func add(_ message: String) {
        let line = "\(Self.timeFormatter.string(from: Date())) \(message)"
        lines.append(line)
        if lines.count > maxLines { lines.removeFirst(lines.count - maxLines) }
        Log.info("[shot] \(message)")
    }

    func clear() {
        lines.removeAll()
        add("Log cleared")
    }

    /// The whole log as text, with a short header.
    var text: String {
        let c = CaptureDecider.Config()
        func f(_ x: Double) -> String { String(format: "%.2f", x) }
        let header = """
        Klarity shot log — build \(AppVersion.build), \(Date().formatted(date: .abbreviated, time: .shortened))
        Each line: time, then what happened. "score" = (\(f(c.phoneWeight))×phone steady + \(f(c.sharpWeight))×sharp + \(f(c.stillWeight))×subject still) × framing × eyes.
        The outline fills while the score is ≥ \(f(c.fireAt)); a full outline takes the photo. Every photo gets a "PHOTO" line saying if it arrived and was kept.

        """
        return header + lines.joined(separator: "\n") + "\n"
    }
}
