import SwiftUI
import UIKit

/// The Darkroom: finds the light, the subject and the edges, and makes 3–5 small local edits,
/// each shown as a scribble over the real area with a short label (about 5 s; tap to skip).
/// Afterwards tap an area to turn its edit off, hold to see the original, Refresh for a clearly
/// different edit (earlier ones stay reachable).
struct DarkroomView: View {
    @ObservedObject var session: EditSession
    let close: () -> Void

    @AppStorage(SettingsKey.showEdit) private var showEdit = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var steps: [UIImage] = []
    @State private var final: UIImage?
    /// How many scribbles are drawn (during the show), or nil once it's over.
    @State private var playing: Int?
    @State private var drawn: CGFloat = 0
    @State private var holding = false
    @State private var showID = 0
    @State private var tick = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") {
                    close()
                }
                .frame(minWidth: 44, minHeight: 44)
                Spacer()
                Text("Darkroom").font(.headline)
                Spacer()
                Button("Done") {
                    session.keepDarkroom()
                    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
                    close()
                }
                .font(.body.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .disabled(session.currentPlan.isEmpty)
            }
            .padding(.horizontal, 16)

            GeometryReader { geo in
                let fit = fitted(in: geo.size)
                ZStack(alignment: .topLeading) {
                    if let img = picture {
                        Image(uiImage: img)
                            .resizable()
                            .frame(width: fit.width, height: fit.height)
                            .offset(x: fit.minX, y: fit.minY)
                            .accessibilityLabel(holding ? "Original" : "Photo with the Darkroom edits")
                    }
                    if !holding && (showEdit || playing == nil) {
                        scribbles(in: fit)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { p in tapped(p, fit: fit) }
                .onLongPressGesture(minimumDuration: 0.2, maximumDistance: 30, pressing: { holding = $0 }, perform: {})
                .accessibilityElement(children: .combine)
                .accessibilityActions {
                    Button(holding ? "Show the edit" : "Show original") { holding.toggle() }
                    ForEach(session.currentPlan) { e in
                        Button((session.off.contains(e.id) ? "Turn on " : "Turn off ") + e.label) {
                            skip()
                            session.toggle(e.id)
                            Task { await refreshFinal() }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(caption)
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .frame(height: 22)
                .padding(.top, 8)

            HStack(spacing: 16) {
                HStack(spacing: 8) {
                    ForEach(session.plans.indices, id: \.self) { i in
                        Button { go(to: i) } label: {
                            Circle()
                                .fill(i == session.planIndex ? Theme.ink : Theme.dim.opacity(0.4))
                                .frame(width: 8, height: 8)
                                .frame(width: 24, height: 44)
                        }
                        .accessibilityLabel("Edit \(i + 1) of \(session.plans.count)")
                    }
                }
                Spacer()
                Button {
                    session.newPlan()
                    tick += 1
                    Task { await show() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.body.weight(.medium))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 46)
                        .overlay(Capsule().stroke(Theme.dim.opacity(0.6), lineWidth: 1))
                }
                .accessibilityHint("A clearly different edit. Earlier ones stay in the dots.")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .buttonStyle(.plain)
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .sensoryFeedback(.selection, trigger: tick)
        .task {
            if session.plans.isEmpty { session.newPlan() }
            await show()
        }
    }

    private var picture: UIImage? {
        if holding { return session.original }
        if let k = playing, steps.indices.contains(k) { return steps[k] }
        return final ?? session.shown
    }

    private var caption: String {
        if playing != nil { return "Tap to skip" }
        if holding { return "Original" }
        return session.off.isEmpty ? "Tap an area to turn its edit off · hold to compare" : "\(session.off.count) \(session.off.count == 1 ? "edit" : "edits") off. Tap to bring back."
    }

    // MARK: The show

    /// Plays the scribbles one by one (about 5 s), the photo changing with each.
    private func show() async {
        showID += 1
        let id = showID
        final = nil
        let plan = session.currentPlan
        steps = await session.darkroomSteps()
        guard id == showID else { return }
        if !showEdit || reduceMotion || plan.isEmpty {
            final = steps.last
            playing = nil
            return
        }
        let per = min(1.1, 4.6 / Double(max(1, plan.count)))
        for k in 0..<plan.count {
            guard id == showID, playing != nil || k == 0 else { return }
            playing = k
            drawn = 0
            withAnimation(.easeInOut(duration: per * 0.7)) { drawn = 1 }
            try? await Task.sleep(nanoseconds: UInt64(per * 0.6 * 1e9))
            guard id == showID, playing != nil else { return }
            withAnimation(.easeInOut(duration: 0.3)) { playing = k + 1 }
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.5)
            try? await Task.sleep(nanoseconds: UInt64(per * 0.4 * 1e9))
        }
        guard id == showID else { return }
        playing = nil
        final = steps.last
    }

    private func skip() {
        showID += 1
        playing = nil
        final = steps.last
    }

    private func go(to i: Int) {
        guard i != session.planIndex else { return }
        session.planIndex = i
        tick += 1
        showID += 1
        playing = nil
        Task { await refreshFinal() }
    }

    private func refreshFinal() async {
        final = await session.darkroomImage()
    }

    // MARK: Taps

    private func tapped(_ p: CGPoint, fit: CGRect) {
        if playing != nil { skip(); return }
        guard fit.contains(p) else { return }
        let u = CGPoint(x: (p.x - fit.minX) / fit.width, y: (p.y - fit.minY) / fit.height)
        // The edit most "at" that point; a small area wins over a big one.
        let hits = session.currentPlan.filter { $0.weight(at: u) > 0.5 }
            .sorted { $0.area.width * $0.area.height < $1.area.width * $1.area.height }
        guard let hit = hits.first(where: { !$0.inverted }) ?? hits.first else { return }
        session.toggle(hit.id)
        tick += 1
        Task { await refreshFinal() }
    }

    // MARK: Drawing

    private func fitted(in size: CGSize) -> CGRect {
        let a = session.aspect
        var w = size.width, h = w / a
        if h > size.height { h = size.height; w = h * a }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// Where each label goes: near the start of its scribble, inside the photo, and never on
    /// top of another label.
    static func labelSpots(_ starts: [CGPoint], in fit: CGRect) -> [CGPoint] {
        let halfWidth: CGFloat = 60, rowHeight: CGFloat = 30
        var spots = starts.map {
            CGPoint(x: min(max($0.x, fit.minX + halfWidth), fit.maxX - halfWidth),
                    y: min(max($0.y - 18, fit.minY + 16), fit.maxY - 16))
        }
        for i in spots.indices {
            var moved = true, tries = 0
            while moved, tries < 8 {
                moved = false
                tries += 1
                for j in 0..<i where abs(spots[j].x - spots[i].x) < halfWidth * 2 && abs(spots[j].y - spots[i].y) < rowHeight {
                    // Move below the other one, or above it when there's no room below.
                    let below = spots[j].y + rowHeight
                    spots[i].y = below <= fit.maxY - 16 ? below : max(fit.minY + 16, spots[j].y - rowHeight)
                    moved = true
                }
            }
        }
        return spots
    }

    @ViewBuilder
    private func scribbles(in fit: CGRect) -> some View {
        let plan = session.currentPlan
        let spots = Self.labelSpots(plan.map { e in
            Scribble.points(for: e, seed: session.planIndex).first.map {
                CGPoint(x: fit.minX + $0.x * fit.width, y: fit.minY + $0.y * fit.height)
            } ?? CGPoint(x: fit.midX, y: fit.midY)
        }, in: fit)
        ForEach(plan) { e in
            let index = plan.firstIndex(of: e) ?? 0
            let visible = playing.map { index <= $0 } ?? true
            if visible {
                let isOff = session.off.contains(e.id)
                let pts = Scribble.points(for: e, seed: session.planIndex).map {
                    CGPoint(x: fit.minX + $0.x * fit.width, y: fit.minY + $0.y * fit.height)
                }
                let drawing = playing == index
                ScribblePath(points: pts)
                    .trim(from: 0, to: drawing ? drawn : 1)
                    .stroke(Theme.ink.opacity(isOff ? 0.25 : (playing == nil ? 0.55 : 0.9)),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round, dash: isOff ? [4, 6] : []))
                    .allowsHitTesting(false)
                if !pts.isEmpty, index < spots.count {
                    Text(e.label)
                        .font(.caption.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)   // Fits the 120 × 30 pt spot.
                        .strikethrough(isOff)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.chipBackground, in: Capsule())
                        .foregroundStyle(Theme.ink.opacity(isOff ? 0.5 : 1))
                        .position(spots[index])
                        .opacity(drawing ? Double(drawn) : 1)
                        .allowsHitTesting(false)
                        .accessibilityLabel(e.label + (isOff ? ", off" : ""))
                }
            }
        }
    }
}

/// A smooth line through the scribble's points.
struct ScribblePath: Shape {
    var points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard let first = points.first else { return p }
        p.move(to: first)
        for i in 1..<max(1, points.count) {
            let a = points[i - 1], b = points[i]
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            p.addQuadCurve(to: mid, control: a)
            if i == points.count - 1 { p.addLine(to: b) }
        }
        return p
    }
}
