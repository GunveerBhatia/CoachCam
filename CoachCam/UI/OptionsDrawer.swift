import SwiftUI

/// The options drawer (the sliders button). Few switches, all with good defaults.
struct OptionsDrawer: View {
    @ObservedObject var camera: CameraService
    let find: FindCamera
    let openSettings: () -> Void
    @ObservedObject private var shotLog = ShotLog.shared
    @AppStorage(SettingsKey.coaching) private var coaching = true
    @AppStorage(SettingsKey.grid) private var grid = false
    @AppStorage(SettingsKey.sounds) private var sounds = true
    @AppStorage(SettingsKey.saveBestOnly) private var saveBestOnly = false
    @AppStorage(SettingsKey.showEdit) private var showEdit = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Capsule().fill(Color(white: 0.35)).frame(width: 36, height: 4).padding(.top, 10).padding(.bottom, 14)
                    .accessibilityHidden(true)
                row("Coaching", detail: "Tells you where to move", isOn: $coaching)
                row("Grid", detail: nil, isOn: $grid)
                row("Sounds", detail: "Quiet when your phone is on silent", isOn: $sounds)
                row("Show the edit", detail: "Darkroom draws each change as it makes it", isOn: $showEdit)
                row("Save only the best", detail: "In Auto, keep the best of each set", isOn: $saveBestOnly)
                Divider().overlay(Color.white.opacity(0.08)).padding(.vertical, 6)
                Button {
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
                    find.cancelAim()
                    camera.flipCamera()
                    find.cameraChanged()
                    dismiss()
                } label: {
                    rowLabel(camera.position == .back ? "Front camera" : "Back camera", systemImage: "arrow.triangle.2.circlepath")
                }
                ShareLink(item: shotLog.text, subject: Text("Klarity log")) {
                    rowLabel("Share log", systemImage: "square.and.arrow.up")
                }
                Button(action: openSettings) {
                    rowLabel("Settings", systemImage: "gearshape")
                }
            }
            .padding(.horizontal, 26)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .presentationDetents([.height(550), .large])
        .presentationBackground(Theme.sheet)
        .presentationCornerRadius(26)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: coaching)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: grid)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: sounds)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: saveBestOnly)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: showEdit)
    }

    private func row(_ title: String, detail: String?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.dim) }
            }
        }
        .toggleStyle(InkToggleStyle())
        .frame(minHeight: 54)
    }

    private func rowLabel(_ title: String, systemImage: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: systemImage).foregroundStyle(Theme.dim)
        }
        .frame(minHeight: 50)
        .contentShape(Rectangle())
    }
}

/// A switch in warm white on near-black (no accent colour).
struct InkToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? Theme.ink : Color(white: 0.23))
                    .frame(width: 52, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? Color(white: 0.07) : .white)
                            .frame(width: 26, height: 26)
                            .padding(3)
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.65), value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}
