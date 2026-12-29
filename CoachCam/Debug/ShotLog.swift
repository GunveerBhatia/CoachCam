import Foundation

/// Plain-language record of what Find the shot did and when, for the owner to share
/// (Options → Share log). Also mirrored into the main log.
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
        let header = """
        Klarity log — build \(AppVersion.build), \(Date().formatted(date: .abbreviated, time: .shortened))
        Each line: time, then what happened. FRAMES = shots found after holding still (goal: within 1 s). \
        PICK = you chose one. READY = lined up (goal: within 3 s of picking). TRY = every step's time after picking. \
        Every photo gets a PHOTO line saying if it arrived and was kept.

        """
        return header + lines.joined(separator: "\n") + "\n"
    }
}
