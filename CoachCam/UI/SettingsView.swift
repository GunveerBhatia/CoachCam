import SwiftUI

/// Settings: one screen. Every default is already right, so there's very little here.
/// Hidden: press and hold the Build row for 2 seconds to open the debug screen.
struct SettingsView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var store: PhotoStore
    let smart: SmartCamera
    @ObservedObject private var shotLog = ShotLog.shared
    @State private var showDebug = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Photos") {
                    LabeledContent("Photos access", value: SystemPhotoLibrary.statusText)
                    if store.access == .denied {
                        Button("Turn on in iPhone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                    LabeledContent("Waiting to save", value: "\(store.waitingCount)")
                    if store.waitingCount > 0 && store.access == .allowed {
                        Button(store.isSaving ? "Saving…" : "Save to Photos now") {
                            Task { await store.flush() }
                        }
                        .disabled(store.isSaving)
                    }
                }
                Section {
                    ShareLink(item: shotLog.text, subject: Text("Klarity shot log")) {
                        Label("Share shot log", systemImage: "square.and.arrow.up")
                    }
                    Button("Clear shot log", role: .destructive) { shotLog.clear() }
                } header: {
                    Text("Hands-free test")
                } footer: {
                    Text("Why each hands-free photo was or wasn't taken. Send it after testing.")
                }
                Section("About") {
                    LabeledContent("Build", value: AppVersion.build)
                        .contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration: 2) { showDebug = true }
                        .accessibilityAction(named: "Open debug screen") { showDebug = true }
                    LabeledContent("Version", value: AppVersion.version)
                    Text(ProvisioningInfo.summary)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showDebug) {
                DebugScreen(camera: camera, smart: smart)
            }
        }
    }
}
