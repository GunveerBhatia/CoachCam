import SwiftUI

/// Hidden debug screen (Settings → hold the Build row). Shows launch time, shutter delay,
/// frame rate and dropped frames, the camera's speed features, and the log, all shareable.
struct DebugScreen: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var auto: AutoController
    @AppStorage(SettingsKey.autoFeaturesEnabled) private var autoFeatures = true
    @ObservedObject private var metrics = Metrics.shared
    @ObservedObject private var log = LogStore.shared
    @State private var capabilityText: String?

    var body: some View {
        List {
            Section {
                ShareLink(item: metrics.reportText) { Label("Share speed numbers", systemImage: "square.and.arrow.up") }
                ShareLink(item: log.fileURL) { Label("Share full log", systemImage: "doc.text") }
            }

            Section {
                Toggle("Auto features (M2)", isOn: $autoFeatures)
                if autoFeatures {
                    ForEach(auto.debugLines, id: \.self) { Text($0).font(.caption.monospaced()) }
                }
            } header: {
                Text("Auto")
            } footer: {
                Text("Off = the app behaves exactly like M1: no Auto/Guide switch, no analysis, no frame memory, no faster shutter on motion. Use it to tell M1 bugs from M2 bugs.")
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
