import SwiftUI

/// Auto's frames over the viewfinder: one subtle frame for a clear subject, or up to three
/// dashed frames to choose from. No labels. Draws only; taps are handled by the viewfinder.
struct AutoOverlay: View {
    @ObservedObject var auto: AutoController
    let camera: CameraService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch auto.state {
            case .none:
                EmptyView()
            case .clear(let subject):
                if subject.isScene {
                    SceneCorners(highlight: auto.justCaptured)
                } else if let rect = camera.layerRect(fromUpright: subject.box) {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(auto.justCaptured ? Theme.accent : Color.white.opacity(0.7), lineWidth: 1.5)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: rect)
                }
            case .unclear(let choices):
                ForEach(choices.filter { !$0.isScene }) { choice in
                    if let rect = camera.layerRect(fromUpright: choice.box) {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Four small corner marks: "the whole scene is the subject".
struct SceneCorners: View {
    let highlight: Bool

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 18, arm: CGFloat = 22
            let w = geo.size.width, h = geo.size.height
            let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (inset, inset, 1, 1), (w - inset, inset, -1, 1),
                (inset, h - inset, 1, -1), (w - inset, h - inset, -1, -1)
            ]
            Path { p in
                for (x, y, dx, dy) in corners {
                    p.move(to: CGPoint(x: x + arm * dx, y: y))
                    p.addLine(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x, y: y + arm * dy))
                }
            }
            .stroke(highlight ? Theme.accent : Color.white.opacity(0.7), lineWidth: 1.5)
        }
    }
}

/// "Auto on" with one-tap pause.
struct AutoIndicator: View {
    @ObservedObject var auto: AutoController

    var body: some View {
        Button { auto.togglePause() } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(active ? Theme.accent : Color.white.opacity(0.5))
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.footnote.weight(.semibold))
                if !auto.tooHot {
                    Image(systemName: auto.paused ? "play.fill" : "pause.fill")
                        .font(.caption2)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(Color.black.opacity(0.55), in: Capsule())
        }
        .disabled(auto.tooHot)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
    }

    private var active: Bool { !auto.paused && !auto.tooHot }
    private var hint: String {
        if auto.tooHot { return "" }
        return auto.paused ? "Double-tap to turn Auto back on" : "Double-tap to pause Auto"
    }
    private var title: String {
        if auto.tooHot { return "Auto paused: phone is hot" }
        return auto.paused ? "Auto paused" : "Auto on"
    }
}

/// Shown when choices include the whole scene (a chip, since the scene has no frame to tap).
struct WholeSceneChip: View {
    @ObservedObject var auto: AutoController

    var body: some View {
        if case .unclear(let choices) = auto.state, choices.contains(where: \.isScene) {
            Button("Whole scene") { auto.chooseScene() }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Color.black.opacity(0.55), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .accessibilityHint("Makes the whole view the subject")
        }
    }
}

/// The Auto/Guide switch.
struct ModeSwitch: View {
    @Binding var mode: String

    var body: some View {
        Picker("Mode", selection: $mode) {
            Text("Auto").tag("auto")
            Text("Guide").tag("guide")
        }
        .pickerStyle(.segmented)
        .frame(width: 140)
        .accessibilityLabel("Shooting mode")
    }
}
