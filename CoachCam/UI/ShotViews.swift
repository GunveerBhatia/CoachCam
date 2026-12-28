import SwiftUI

/// The frame: exactly the photo you'll get. Light dimming outside it shows what's left out.
/// With hands-free on, the outline fills while the camera waits for the right moment.
/// Draws nothing when there is no shot (then the shutter saves the full photo).
struct ShotOverlay: View {
    @ObservedObject var smart: SmartCamera
    let camera: CameraService
    let handsFree: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            if let shot = smart.current, let rect = camera.layerRect(fromUpright: shot.shownFrame) {
                let frame = rect.intersection(bounds)
                let cropped = shot.frame != nil
                ZStack {
                    if cropped {
                        OutsideFrame(hole: frame)
                            .fill(Color.black.opacity(0.18), style: FillStyle(eoFill: true))
                    }
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(smart.isPinned ? Theme.accent : Color.white, lineWidth: smart.isPinned ? 4 : 3)
                        .shadow(color: .black.opacity(0.45), radius: 2)
                        .frame(width: frame.width - 4, height: frame.height - 4)
                        .position(x: frame.midX, y: frame.midY)
                    if handsFree && smart.meter > 0 {
                        RoundedRectangle(cornerRadius: 16)
                            .trim(from: 0, to: smart.meter)
                            .stroke(Theme.accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .frame(width: frame.width - 4, height: frame.height - 4)
                            .position(x: frame.midX, y: frame.midY)
                    }
                    if smart.justCaptured {
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.white, lineWidth: 6)
                            .frame(width: frame.width - 4, height: frame.height - 4)
                            .position(x: frame.midX, y: frame.midY)
                    }
                    if let hint = smart.hint {
                        Text(hint)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(.black.opacity(0.6), in: Capsule())
                            .position(x: frame.midX, y: min(frame.maxY - 24, geo.size.height - 80))
                            .accessibilityAddTraits(.isStaticText)
                    }
                }
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85), value: frame)
                .animation(reduceMotion ? nil : .linear(duration: 0.12), value: smart.meter)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let shot = smart.current else { return "No subject found. The shutter takes the full photo." }
        let size = shot.frame == nil ? "full photo" : "framed photo"
        let count = smart.shots.count > 1 ? " Shot \(smart.currentIndex + 1) of \(smart.shots.count). Swipe for others." : ""
        return "Frame on the subject, \(size).\(count)"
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

/// Up to 3 dots: which shot is showing. Each dot is a 44-point button.
struct ShotDots: View {
    @ObservedObject var smart: SmartCamera

    var body: some View {
        HStack(spacing: 4) {
            if smart.shots.count > 1 {
                ForEach(smart.shots.indices, id: \.self) { i in
                    Button {
                        smart.show(index: i)
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Circle()
                            .fill(Color.white.opacity(i == smart.currentIndex ? 1 : 0.4))
                            .frame(width: i == smart.currentIndex ? 12 : 9, height: i == smart.currentIndex ? 12 : 9)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Shot \(i + 1) of \(smart.shots.count)")
                    .accessibilityAddTraits(i == smart.currentIndex ? .isSelected : [])
                }
            }
        }
        .frame(height: 44)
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
