import QuartzCore
import SwiftUI

/// The shutter. Fires the moment your finger touches it (not on release), and passes the
/// exact touch time so the shutter delay can be measured.
struct ShutterButton: View {
    let action: (CFTimeInterval) -> Void
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white, lineWidth: 4)
                .frame(width: 80, height: 80)
            Circle()
                .fill(Color.white)
                .frame(width: 66, height: 66)
                .scaleEffect(pressed ? 0.86 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: pressed)
        }
        .frame(width: 88, height: 88)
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
        .accessibilityLabel("Take photo")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action(CACurrentMediaTime()) }
    }
}
