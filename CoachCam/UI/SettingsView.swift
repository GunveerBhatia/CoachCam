import SwiftUI

/// Settings: one screen. Every default is already right, so there's very little here.
/// Hidden: press and hold the Build row for 2 seconds to open the debug screen.
struct SettingsView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var store: PhotoStore
    let auto: AutoController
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
                DebugScreen(camera: camera, auto: auto)
            }
        }
        .tint(Theme.accent)
    }
}
