import SwiftUI

/// After you pick: the target frame (exactly the photo you'll get), one thin dashed line from
/// the centre to it with a small arrowhead, and words only when you're stuck. The line stops
/// before the subject so it never covers it. When lined up: the line goes, the frame snaps
/// (amber), and the haptic and sound play (in `SmartCamera`).
struct GuideOverlay: View {
    @ObservedObject var smart: SmartCamera
    @ObservedObject var camera: CameraService
    let handsFree: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            if let g = smart.guide, let frame = camera.layerRect(fromUpright: g.frame) {
                let subject = camera.layerRect(fromUpright: g.subject) ?? frame
                let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                ZStack {
                    if !g.isScene {
                        OutsideFrame(hole: frame)
                            .fill(Color.black.opacity(0.18), style: FillStyle(eoFill: true))
                    }
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(g.locked ? Theme.accent : Color.white, lineWidth: g.locked ? 4 : 2.5)
                        .shadow(color: .black.opacity(0.45), radius: 2)
                        .frame(width: max(frame.width - 4, 8), height: max(frame.height - 4, 8))
                        .phaseAnimator(reduceMotion ? [1.0] : [1.0, 1.045, 1.0], trigger: g.lockCount) { content, scale in
                            content.scaleEffect(scale)
                        } animation: { _ in .spring(response: 0.18, dampingFraction: 0.6) }
                        .position(x: frame.midX, y: frame.midY)
                    if handsFree && g.locked && smart.meter > 0 {
                        RoundedRectangle(cornerRadius: 16)
                            .trim(from: 0, to: smart.meter)
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .frame(width: max(frame.width - 4, 8), height: max(frame.height - 4, 8))
                            .position(x: frame.midX, y: frame.midY)
                    }
                    if smart.justCaptured {
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.white, lineWidth: 6)
                            .frame(width: max(frame.width - 4, 8), height: max(frame.height - 4, 8))
                            .position(x: frame.midX, y: frame.midY)
                    }
                    if !g.locked, !g.searching,
                       let line = GuideLine.segment(from: center, toward: CGPoint(x: frame.midX, y: frame.midY), avoiding: subject) {
                        DashedGuide(start: line.start, end: line.end)
                    }
                    let line = GuideLine.segment(from: center, toward: CGPoint(x: frame.midX, y: frame.midY), avoiding: subject)
                    if let words = words(g, lineShown: line != nil) {
                        Text(words)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: geo.size.width - 64)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(.black.opacity(0.6), in: Capsule())
                            .position(x: geo.size.width / 2,
                                      y: subject.midY < geo.size.height / 2 ? geo.size.height * 0.8 : geo.size.height * 0.2)
                            .transition(.opacity)
                    }
                    if g.locked {
                        Text(zoomText(camera.zoom))
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.chipBackground, in: Capsule())
                        .position(x: geo.size.width / 2, y: geo.size.height - 24)
                    }
                }
                .foregroundStyle(.white)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: words(g, lineShown: true))
                .onChange(of: g.lockCount) { _, _ in
                    UIAccessibility.post(notification: .announcement, argument: "Lined up")
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func words(_ g: SmartCamera.GuideView, lineShown: Bool) -> String? {
        if g.searching { return "Looking for it…" }
        if g.locked { return smart.hint }
        if g.followHint && lineShown { return "Follow the line" }
        if g.showWords, let cue = g.cue { return cue.words }
        return smart.hint
    }

    private func zoomText(_ zoom: CGFloat) -> String {
        let rounded = (zoom * 10).rounded() / 10
        return rounded.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }

    private var accessibilityText: String {
        guard let g = smart.guide else { return "" }
        if g.searching { return "Looking for your subject." }
        if g.locked { return "Lined up. Take the photo." }
        return "Following your shot. " + (g.cue?.words ?? "Hold steady, zooming in.")
    }
}

/// The thin dashed line with a small arrowhead at its end.
struct DashedGuide: View {
    let start: CGPoint
    let end: CGPoint

    var body: some View {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let ux = cos(angle), uy = sin(angle)
        let back = CGPoint(x: end.x - 9 * ux, y: end.y - 9 * uy)
        ZStack {
            Path { p in
                p.move(to: start)
                p.addLine(to: back)
            }
            .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 6]))
            Path { p in
                p.move(to: end)
                p.addLine(to: CGPoint(x: back.x - 5.5 * uy, y: back.y + 5.5 * ux))
                p.addLine(to: CGPoint(x: back.x + 5.5 * uy, y: back.y - 5.5 * ux))
                p.closeSubpath()
            }
            .fill(Color.white)
            Circle().fill(Color.white).frame(width: 6, height: 6).position(start)
        }
        .shadow(color: .black.opacity(0.4), radius: 1.5)
    }
}

/// Everything outside the frame (filled with even-odd), so the frame area stays clear.
struct OutsideFrame: Shape {
    var hole: CGRect

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(hole.minX, hole.minY), AnimatablePair(hole.width, hole.height)) }
        set { hole = CGRect(x: newValue.first.first, y: newValue.first.second, width: newValue.second.first, height: newValue.second.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        path.addRoundedRect(in: hole.insetBy(dx: 2, dy: 2), cornerSize: CGSize(width: 16, height: 16))
        return path
    }
}

/// Up to 3 small live previews of the photos on offer, no labels, best first (white edge).
/// Tap one to follow it. They hold still while you decide (no reshuffling).
struct ShotPreviews: View {
    @ObservedObject var smart: SmartCamera
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            if smart.mode == .pick {
                ForEach(Array(smart.shots.enumerated()), id: \.element.id) { index, shot in
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        smart.pick(index: index)
                    } label: {
                        Group {
                            if let image = smart.previews[shot.id] {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                Color.white.opacity(0.08)
                            }
                        }
                        .frame(width: 64, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(index == 0 ? Color.white : Color.white.opacity(0.3), lineWidth: index == 0 ? 2 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(index == 0 ? "Best shot, 1 of \(smart.shots.count)" : "Shot \(index + 1) of \(smart.shots.count)")
                    .accessibilityHint("Shows the frame and guides you to it")
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
        }
        .frame(height: 92)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: smart.shots.map(\.id))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: smart.mode)
    }
}

/// The top-left button: flip the camera, or X (back to the options) while guiding.
struct FlipOrBackButton: View {
    @ObservedObject var smart: SmartCamera
    let camera: CameraService
    let smartOn: Bool

    var body: some View {
        if smartOn && smart.mode == .guide {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                smart.cancelGuide()
            } label: {
                Image(systemName: "xmark")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(.white)
            .accessibilityLabel("Back to the options")
        } else {
            Button {
                camera.flipCamera()
                smart.cameraChanged()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(.white)
            .accessibilityLabel(camera.position == .back ? "Switch to front camera" : "Switch to back camera")
        }
    }
}

/// Shows its content only while picking (lens buttons hide while guiding).
struct OnlyWhilePicking<Content: View>: View {
    @ObservedObject var smart: SmartCamera
    let smartOn: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if !smartOn || smart.mode == .pick { content() }
    }
}

/// Hands-free: a hand icon right of the shutter. Outlined = off, filled in the accent = on.
struct HandsFreeButton: View {
    @Binding var isOn: Bool
    @ObservedObject var smart: SmartCamera

    var body: some View {
        Button {
            isOn.toggle()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Image(systemName: isOn ? "hand.raised.fill" : "hand.raised")
                .font(.title2)
                .foregroundStyle(isOn ? Color.black : Color.white)
                .frame(width: 56, height: 56)
                .background(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                .overlay(alignment: .topTrailing) {
                    if isOn && smart.tooHot {
                        Image(systemName: "thermometer.high")
                            .font(.caption2.weight(.bold))
                            .padding(4)
                            .background(.black, in: Circle())
                            .foregroundStyle(.white)
                    }
                }
        }
        .accessibilityLabel("Hands-free")
        .accessibilityValue(isOn ? (smart.tooHot ? "On, paused because the phone is hot" : "On") : "Off")
        .accessibilityHint("Takes the photo by itself when the subject is steady")
    }
}
