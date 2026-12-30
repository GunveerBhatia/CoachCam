import SwiftUI

/// Converts between the camera view (points) and upright view coordinates (0–1). The view is
/// exactly the 3:4 camera picture; the front camera's preview is mirrored.
struct ViewMapping {
    var size: CGSize
    var mirrored: Bool

    func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (mirrored ? 1 - p.x : p.x) * size.width, y: p.y * size.height)
    }

    func rect(_ r: CGRect) -> CGRect {
        let a = point(CGPoint(x: r.minX, y: r.minY)), b = point(CGPoint(x: r.maxX, y: r.maxY))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    func upright(_ p: CGPoint) -> CGPoint {
        let x = size.width > 0 ? p.x / size.width : 0.5, y = size.height > 0 ? p.y / size.height : 0.5
        return CGPoint(x: mirrored ? 1 - x : x, y: y)
    }
}

/// What Find the shot draws over the camera:
/// - **Looking:** the best frame (exactly a real lens view) with its name, and a dot for each
///   other good shot.
/// - **Aiming:** the target's outline, a centre mark, a thin dotted line to the target's centre
///   and a dot there. Lined up: corner marks.
struct FindOverlay: View {
    @ObservedObject var find: FindCamera
    let mirrored: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let map = ViewMapping(size: geo.size, mirrored: mirrored)
            ZStack {
                if let aim = find.aim {
                    // Its target is held on its place in the scene (gyro + image matching).
                    aimMarks(aim, map: map, size: geo.size)
                } else if !find.setRunning {
                    // While an Auto set runs, the dots found before it are stale and can't be
                    // tapped: only the current target (tracked) is drawn.
                    optionMarks(map: map)
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78), value: find.options.map(\.id))
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.62), value: find.aim?.ready)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: find.label)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .onChange(of: find.readyCount) { _, _ in
            UIAccessibility.post(notification: .announcement, argument: "Ready")
        }
    }

    // MARK: Looking

    @ViewBuilder
    private func optionMarks(map: ViewMapping) -> some View {
        if let best = find.options.first {
            let r = map.rect(best.rect)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.ink, lineWidth: 1.5)
                .shadow(color: .black.opacity(0.5), radius: 1.5)
                .frame(width: max(r.width, 12), height: max(r.height, 12))
                .position(x: r.midX, y: r.midY)
                .transition(.scale(scale: 1.12).combined(with: .opacity))
                .id("best-\(best.id)")
            // The scene's caption ("Woman reading menu") when a reading has one; never invented.
            if let label = find.label {
                Text(label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: Capsule())
                    .position(x: r.midX, y: max(14, r.minY - 16))
                    .transition(.opacity)
            }
        }
        ForEach(Array(find.options.dropFirst())) { o in
            let c = map.point(CGPoint(x: o.rect.midX, y: o.rect.midY))
            ZStack {
                Circle().stroke(Theme.ink.opacity(0.65), lineWidth: 2).frame(width: 26, height: 26)
                Circle().fill(Theme.ink).frame(width: 10, height: 10)
            }
            .shadow(color: .black.opacity(0.45), radius: 2)
            .position(c)
            .transition(.scale(scale: 0.4).combined(with: .opacity))
        }
    }

    // MARK: Aiming

    @ViewBuilder
    private func aimMarks(_ aim: FindCamera.Aim, map: ViewMapping, size: CGSize) -> some View {
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let goal = map.point(aim.goal)
        let target = map.rect(aim.target)
        if aim.ready {
            ReadyCorners()
                .stroke(Theme.ink, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.4), radius: 2)
                .padding(size.width * 0.05)
                .transition(.scale(scale: 1.08).combined(with: .opacity))
        } else {
            if aim.phase == .aiming {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
                    .frame(width: max(target.width, 10), height: max(target.height, 10))
                    .position(x: target.midX, y: target.midY)
            }
            let distance = hypot(goal.x - centre.x, goal.y - centre.y)
            if distance > 22 {
                DottedLine(from: centre, to: goal, gap: 16)
                    .stroke(Theme.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 9]))
                    .shadow(color: .black.opacity(0.4), radius: 1.5)
            }
            Circle()
                .stroke(Theme.ink, lineWidth: 2.5)
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.4), radius: 1.5)
                .position(centre)
            Circle()
                .fill(Theme.ink)
                .frame(width: 13, height: 13)
                .shadow(color: .black.opacity(0.4), radius: 1.5)
                .position(goal)
        }
    }

    private var accessibilityText: String {
        if let aim = find.aim {
            return aim.ready ? "Ready. Take the photo." : aim.cue.rawValue
        }
        if find.setRunning { return find.tip }
        guard let best = find.options.first else { return "Camera" }
        let others = find.options.count - 1
        return "\(find.label ?? "A shot") is framed." + (others > 0 ? " \(others) more shots shown as dots." : "")
    }
}

/// A line from the centre mark's edge to the goal dot.
struct DottedLine: Shape {
    var from: CGPoint
    var to: CGPoint
    /// Space left clear around the centre mark.
    var gap: CGFloat

    func path(in rect: CGRect) -> Path {
        let d = hypot(to.x - from.x, to.y - from.y)
        guard d > gap else { return Path() }
        let start = CGPoint(x: from.x + (to.x - from.x) / d * gap, y: from.y + (to.y - from.y) / d * gap)
        var p = Path()
        p.move(to: start)
        p.addLine(to: to)
        return p
    }
}

/// Four corner marks around the whole view: lined up.
struct ReadyCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let l = rect.width * 0.1
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + l)); p.addLine(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))
        p.move(to: CGPoint(x: rect.maxX - l, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - l)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.maxX - l, y: rect.maxY))
        p.move(to: CGPoint(x: rect.minX + l, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        return p
    }
}

/// Thirds grid (Options → Grid).
struct ThirdsGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for i in 1...2 {
            let x = rect.minX + rect.width * CGFloat(i) / 3, y = rect.minY + rect.height * CGFloat(i) / 3
            p.move(to: CGPoint(x: x, y: rect.minY)); p.addLine(to: CGPoint(x: x, y: rect.maxY))
            p.move(to: CGPoint(x: rect.minX, y: y)); p.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return p
    }
}
