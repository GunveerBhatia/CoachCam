import SwiftUI
import UIKit

/// The last photo, with looks: best fit first, swipe the photo or tap a look to change it live,
/// a strength slider, hold for the original. The Darkroom is one tap away. Saving adds an
/// edited copy; the original is already safe in Photos.
struct ResultsView: View {
    @StateObject private var session: EditSession
    let store: PhotoStore
    let status: String
    let close: () -> Void

    @State private var holding = false
    @State private var showDarkroom = false
    @State private var saving = false
    @State private var message: String?
    @State private var tick = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(data: Data?, image: UIImage?, store: PhotoStore, status: String, close: @escaping () -> Void) {
        _session = StateObject(wrappedValue: EditSession(data: data, fallback: image))
        self.store = store
        self.status = status
        self.close = close
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            photo
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            controls
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .task { await session.load() }
        .sensoryFeedback(.selection, trigger: tick)
        .fullScreenCover(isPresented: $showDarkroom) {
            DarkroomView(session: session) { showDarkroom = false }
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            Spacer()
            Text(message ?? status)
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .animation(.easeOut(duration: 0.2), value: message)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 8)
    }

    private var photo: some View {
        ZStack {
            if let img = holding ? session.original : session.shown {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(holding ? "Original photo" : "Photo with the \(session.look.rawValue) look")
            } else {
                ProgressView().tint(Theme.ink)
            }
            if holding {
                VStack {
                    Spacer()
                    Text("Original")
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.chipBackground, in: Capsule())
                        .padding(12)
                }
            }
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.12, maximumDistance: 30, pressing: { holding = $0 }, perform: {})
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height), abs(v.translation.width) > 50 else { return }
                step(v.translation.width < 0 ? 1 : -1)
            }
        )
        .accessibilityAction(named: holding ? "Show the edit" : "Show original") { holding.toggle() }
        .accessibilityAction(named: "Next look") { step(1) }
        .accessibilityAction(named: "Previous look") { step(-1) }
    }

    private var controls: some View {
        VStack(spacing: 14) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(session.looks) { l in
                            lookChip(l)
                                .id(l)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .onChange(of: session.look) { _, l in
                    withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) { proxy.scrollTo(l, anchor: .center) }
                }
            }
            HStack(spacing: 10) {
                Text("Strength").font(.footnote).foregroundStyle(Theme.dim)
                Slider(value: $session.strength, in: 0...1)
                    .tint(Theme.ink)
                    .accessibilityValue("\(Int(session.strength * 100)) percent")
            }
            .padding(.horizontal, 20)
            HStack(spacing: 12) {
                Button { showDarkroom = true } label: {
                    Text("Darkroom")
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .overlay(Capsule().stroke(Theme.dim.opacity(0.6), lineWidth: 1))
                }
                .disabled(!session.ready)
                .accessibilityHint("Shows the light edits it would make, one area at a time")
                Button { Task { await save() } } label: {
                    Text(saving ? "Saving…" : "Save")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.background)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Theme.ink, in: Capsule())
                }
                .disabled(!session.ready || saving)
                .accessibilityHint("Adds the edited photo to Photos. The original stays.")
            }
            .padding(.horizontal, 16)
            .buttonStyle(.plain)
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func lookChip(_ l: Look) -> some View {
        let selected = l == session.look
        return Button {
            session.look = l
            tick += 1
        } label: {
            VStack(spacing: 6) {
                Group {
                    if let t = session.thumbs[l] {
                        Image(uiImage: t).resizable().scaledToFill()
                    } else {
                        Theme.soft
                    }
                }
                .frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? Theme.ink : .clear, lineWidth: 2))
                .scaleEffect(selected && !reduceMotion ? 1.06 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.6), value: selected)
                Text(l.rawValue)
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.ink : Theme.dim)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l.rawValue + (l == session.looks.first ? ", best fit" : ""))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func step(_ d: Int) {
        guard let i = session.looks.firstIndex(of: session.look) else { return }
        let j = min(max(i + d, 0), session.looks.count - 1)
        guard j != i else { return }
        session.look = session.looks[j]
        tick += 1
    }

    private func save() async {
        saving = true
        defer { saving = false }
        guard let data = await session.renderFullSize() else {
            message = "Couldn't make the edited copy"
            Log.error("Edit: full-size render failed")
            return
        }
        let kept = await store.keep(data, fileExtension: "jpg")
        ShotLog.add(.capture, "EDIT saved as a copy: \(session.editDescription)")
        if kept == nil {
            message = "Couldn't save the copy. Try again."
            return
        }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        message = "Saved. The original stays."
        await store.flush()
    }
}
