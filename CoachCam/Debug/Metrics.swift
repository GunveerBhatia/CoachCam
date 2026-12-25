import Darwin
import Foundation
import QuartzCore

/// Speed numbers for the hidden debug screen and the log: launch time, shutter delay,
/// frame rate and dropped frames. Safe to call from any thread; published on the main thread.
final class Metrics: ObservableObject {
    static let shared = Metrics()

    enum Mark: String {
        case cameraConfigured = "Camera setup"
    }

    @Published private(set) var launchLines: [String] = []
    @Published private(set) var shots: [ShotTiming] = []          // Newest last, at most 30.
    @Published private(set) var fps: Double = 0
    @Published private(set) var droppedLastSecond = 0
    @Published private(set) var droppedTotal = 0

    /// Wall-clock time the process started (from the kernel), if readable.
    let processStart: Date? = Metrics.readProcessStart()
    /// iOS can launch the app ahead of time ("prewarm"); then process start isn't when you tapped.
    let prewarmed = ProcessInfo.processInfo.environment["ActivePrewarm"] == "1"
    private(set) var appInit = Date()

    private init() {}

    /// Call first thing in the App's init.
    func appDidInit() {
        appInit = Date()
        if let processStart {
            let ms = Int(appInit.timeIntervalSince(processStart) * 1000)
            addLaunchLine("Process start → app start: \(ms) ms" + (prewarmed ? " (prewarmed by iOS, ignore)" : ""))
        }
    }

    func mark(_ mark: Mark, ms: Double) {
        addLaunchLine("\(mark.rawValue): \(Int(ms)) ms")
    }

    /// First camera frame arrived = the viewfinder is live.
    func markFirstFrame() {
        let now = Date()
        var line = "App start → camera live: \(Int(now.timeIntervalSince(appInit) * 1000)) ms"
        if let processStart, !prewarmed {
            line += " · tap icon → camera live: \(Int(now.timeIntervalSince(processStart) * 1000)) ms"
        }
        addLaunchLine(line)
    }

    func addFrameStats(fps: Double, dropped: Int) {
        if dropped > 0 { Log.warn("Dropped \(dropped) camera frame\(dropped == 1 ? "" : "s") in the last second") }
        DispatchQueue.main.async {
            self.fps = fps
            self.droppedLastSecond = dropped
            self.droppedTotal += dropped
        }
    }

    /// Records (or updates, by shot number) a photo's timing and logs it.
    func record(_ timing: ShotTiming, final: Bool) {
        if final { Log.info(timing.summary) }
        DispatchQueue.main.async {
            if let index = self.shots.lastIndex(where: { $0.number == timing.number }) {
                self.shots[index] = timing
            } else {
                self.shots.append(timing)
                if self.shots.count > 30 { self.shots.removeFirst(self.shots.count - 30) }
            }
        }
    }

    /// Text block for sharing from the debug screen.
    var reportText: String {
        var lines = ["Coach Cam \(AppVersion.full)", ProvisioningInfo.summary, "", "Launch:"]
        lines += launchLines.map { "  " + $0 }
        let delays = shots.compactMap(\.shutterDelayMs)
        lines.append("")
        lines.append("Shutter delay median: " + (TimingStats.median(delays).map { "\($0) ms over \(delays.count) shots" } ?? "no shots yet"))
        lines += shots.map { "  " + $0.summary }
        lines.append("")
        lines.append(String(format: "Frames: %.0f fps, dropped %d in the last second, %d total", fps, droppedLastSecond, droppedTotal))
        return lines.joined(separator: "\n")
    }

    private func addLaunchLine(_ line: String) {
        Log.info("Launch: " + line)
        DispatchQueue.main.async { self.launchLines.append(line) }
    }

    private static func readProcessStart() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }
}
