import SwiftUI

/// Settings: one screen. Every default is already right, so there's very little here.
/// Hidden: press and hold the Build row for 2 seconds to open the debug screen.
struct SettingsView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var store: PhotoStore
    let smart: SmartCamera
    @ObservedObject private var shotLog = ShotLog.shared
    @AppStorage(SettingsKey.lockSound) private var lockSound = true
    @State private var showClearOriginals = false
    @State private var showClearLog = false
    @State private var showDebug = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ShareLink(item: shotLog.text, subject: Text("Klarity shot log")) {
                        Label("Share log", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("What the camera saw and did: each pick, lock, loss and photo. Send it after testing.")
                }
                Section {
                    Toggle("Lock sound", isOn: $lockSound)
                } footer: {
                    Text("A short sound when the frame locks. The silent switch always wins.")
                }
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
                // TEMPORARY until Edit → Revert is confirmed on the phone; then remove.
                Section {
                    LabeledContent("Full originals kept",
                                   value: "\(store.keptOriginals.count) · \(ByteCountFormatter.string(fromByteCount: store.keptOriginals.bytes, countStyle: .file))")
                    if store.keptOriginals.count > 0 {
                        Button("Clear kept originals", role: .destructive) { showClearOriginals = true }
                    }
                } header: {
                    Text("Safety copies")
                } footer: {
                    Text("For framed photos, Klarity also keeps the full original here until Edit → Revert in Photos is confirmed to work. Clearing them doesn't touch your photos in Photos.")
                }
                .confirmationDialog("Delete the kept originals?", isPresented: $showClearOriginals, titleVisibility: .visible) {
                    Button("Delete \(store.keptOriginals.count) originals", role: .destructive) { store.clearKeptOriginals() }
                } message: {
                    Text("Your photos in Photos stay. Only Klarity's extra copies are removed.")
                }
                Section {
                    Button("Clear log", role: .destructive) { showClearLog = true }
                        .confirmationDialog("Clear the shot log?", isPresented: $showClearLog, titleVisibility: .visible) {
                            Button("Clear log", role: .destructive) { shotLog.clear() }
                        } message: {
                            Text("Share it first if you haven't: the test results are in it.")
                        }
                } header: {
                    Text("Log")
                } footer: {
                    Text("Clears the log you share above.")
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
            .onAppear { store.refreshKeptOriginals() }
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
