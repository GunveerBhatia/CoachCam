import QuartzCore
import SwiftUI

/// The shutter. Fires the moment your finger touches it (not on release), and passes the
/// exact touch time so the shutter delay can be measured. A warm-white disc in a thin ring;
/// `progress` (Auto) fills up to four arcs around it, `busy` turns the disc into a stop square.
struct ShutterButton: View {
    var progress = 0
    var busy = false
    let action: (CFTimeInterval) -> Void
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .trim(from: CGFloat(i) * 0.25 + 0.015, to: CGFloat(i + 1) * 0.25 - 0.015)
                    .stroke(Theme.ink, style: StrokeStyle(lineWidth: i < progress ? 4.5 : 3, lineCap: .round))
                    .opacity(i < progress ? 1 : 0.3)
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 86, height: 86)
            RoundedRectangle(cornerRadius: busy ? 7 : 34, style: .continuous)
                .fill(Theme.ink)
                .frame(width: busy ? 26 : 68, height: busy ? 26 : 68)
                .scaleEffect(pressed ? 0.9 : 1)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.55), value: pressed)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: busy)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
        .frame(width: 92, height: 92)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    action(CACurrentMediaTime())
                }
                .onEnded { _ in pressed = false }
        )
        .accessibilityElement()
        .accessibilityLabel(busy ? "Stop" : "Take photo")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action(CACurrentMediaTime()) }
    }
}
