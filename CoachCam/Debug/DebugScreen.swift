import SwiftUI

/// Hidden debug screen (Settings → hold the Build row). Shows launch time, shutter delay,
/// frame rate and dropped frames, the camera's speed features, and the log, all shareable.
struct DebugScreen: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var smart: SmartCamera
    @AppStorage(SettingsKey.smartCameraEnabled) private var smartOn = true
    @AppStorage(SettingsKey.framedWithRevert) private var framedWithRevert = true
    @AppStorage(SettingsKey.guideEnabled) private var guideZoom = true
    @ObservedObject private var shotLog = ShotLog.shared
    @ObservedObject private var metrics = Metrics.shared
    @ObservedObject private var log = LogStore.shared
    @State private var capabilityText: String?

    var body: some View {
        List {
            Section {
                ShareLink(item: metrics.reportText) { Label("Share speed numbers", systemImage: "square.and.arrow.up") }
                ShareLink(item: log.fileURL) { Label("Share full log", systemImage: "doc.text") }
                ShareLink(item: shotLog.text) { Label("Share shot log", systemImage: "camera.viewfinder") }
            }

            Section {
                Toggle("Release 1 smart camera", isOn: $smartOn)
                if smartOn {
                    ForEach(smart.debugLines, id: \.self) { Text($0).font(.caption.monospaced()) }
                }
            } header: {
                Text("Smart camera")
            } footer: {
                Text("Off = a plain camera: no analysis, no frame, no hands-free, full photos only. Use it to tell camera bugs from smart-camera bugs.")
            }

            Section {
                Toggle("Guide zooms with the lenses", isOn: $guideZoom)
                Button("Show \"Follow the line\" again") { UserDefaults.standard.set(0, forKey: SettingsKey.guidesStarted) }
            } header: {
                Text("Pick › guide › lock (new, untested on a phone)")
            } footer: {
                Text("Off = the guide shows the frame and the line but never zooms (to tell tracking problems from zoom problems).")
            }

            Section {
                Toggle("Framed photos with Revert", isOn: $framedWithRevert)
            } footer: {
                Text("On: one item in Photos shows the framed photo; Edit → Revert in Photos gives the full original. Off: the full original goes to Photos and the framed version stays in Klarity (open the last photo to add it).")
            }

            Section("Shot log (newest first)") {
                ForEach(Array(shotLog.lines.suffix(200).reversed().enumerated()), id: \.offset) { Text($0.element).font(.caption2.monospaced()) }
            }

            Section("Launch") {
                if metrics.launchLines.isEmpty { Text("Not measured yet") }
                ForEach(metrics.launchLines, id: \.self) { Text($0).font(.footnote.monospaced()) }
            }

            Section("Shutter delay (tap → photo taken)") {
                let delays = metrics.shots.compactMap(\.shutterDelayMs)
                LabeledContent("Median", value: TimingStats.median(delays).map { "\($0) ms (\(delays.count) shots)" } ?? "Take a photo")
                ForEach(metrics.shots.reversed(), id: \.number) { shot in
                    Text(shot.summary).font(.caption.monospaced())
                }
            }

            Section("Frames") {
                LabeledContent("Frame rate", value: String(format: "%.0f fps", metrics.fps))
                LabeledContent("Dropped (last second)", value: "\(metrics.droppedLastSecond)")
                LabeledContent("Dropped (total)", value: "\(metrics.droppedTotal)")
            }

            Section("Camera features") {
                ForEach(camera.featureReport, id: \.self) { Text($0).font(.footnote) }
                if let capabilityText {
                    Text(capabilityText).font(.caption2.monospaced()).textSelection(.enabled)
                } else {
                    Button("Show full capability report") {
                        camera.capabilityReport { capabilityText = $0 }
                    }
                }
            }

            Section("Log (newest first)") {
                Button("Clear log", role: .destructive) { log.clear() }
                ForEach(log.entries.suffix(300).reversed()) { entry in
                    Text("\(entry.date.formatted(date: .omitted, time: .standard)) \(entry.level.rawValue) \(entry.message)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(entry.level == .error ? Color.red : entry.level == .warn ? Color.orange : Color.primary)
                }
            }
        }
        .navigationTitle("Debug")
        .navigationBarTitleDisplayMode(.inline)
    }
}
