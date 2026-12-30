import CoreGraphics
import SwiftUI

// UNDERSTAND, settings side: the "Shot ideas" model list (Options), Compare models, the
// one-time Gemini notice, and the Gemini key section (Settings). The key is never logged,
// printed or kept in view state after Save.

// MARK: - Words (pure, tested in UnderstandUITests)

enum UnderstandText {
    static let noKeyLine = "Add a key in Settings first"
    static let noticeTitle = "Use Gemini for ideas?"
    static let noticeBody = "To suggest shots, Klarity sends a small picture of the camera view to Google each time it looks for shots — no location, no saved photos. On Google's free tier, Google may keep it, have people review it and use it to improve its products."
    static let allow = "Use Gemini"
    static let keepApple = "Keep on this phone"
    static let keyWorks = "Key works"
    static let keyNotWorking = "This key isn't working. Klarity will keep using Apple's model."
    static let keyFooter = "Only needed for Gemini ideas. Kept in this phone's Keychain; sent only to Google with each request."
    static let consentLabel = "Send camera view to Google"
    static let noStill = "No camera view to compare. Close this, point the camera at something and try again."

    /// The Options row: "Shot ideas: Gemini 3.5 Flash-Lite".
    static func optionsRow(_ model: SceneModel) -> String { "Shot ideas: \(model.title)" }

    /// The line under a model in the list. Gemini without a key says what to do instead.
    static func modelLine(_ model: SceneModel, hasKey: Bool) -> String {
        model.isOnline && !hasKey ? noKeyLine : model.detail
    }

    /// Choosing this model in Shot ideas shows the notice first: a Gemini model, a saved key,
    /// and the question not answered yet. Without a key Gemini is simply skipped (no notice).
    /// Never shown over the camera.
    static func needsNotice(_ model: SceneModel, consent: Bool?, hasKey: Bool) -> Bool {
        model.isOnline && consent == nil && hasKey
    }

    /// Settings, right after a key is saved: ask unless sending is already allowed.
    static func noticeAfterKeySave(consent: Bool?) -> Bool { consent != true }

    /// The model after the notice: Allow keeps the Gemini choice; Keep on this phone → Apple.
    static func modelAfterNotice(_ chosen: SceneModel, allowed: Bool) -> SceneModel {
        allowed ? chosen : .apple
    }

    /// Settings, after Save + test: plain words for the result (nil failure = works).
    static func keyResult(_ failure: GeminiClient.Failure?) -> String {
        guard let failure else { return keyWorks }
        switch failure {
        case .badKey, .keyBlocked, .noKey: return keyNotWorking
        case .unavailableHere: return "Gemini isn't available here. Klarity will keep using Apple's model."
        case .quota: return "The key is saved, but Gemini's free limit is used up for now."
        case .offline: return "No internet. The key is saved; check it again when you're online."
        case .timeout, .serverBusy: return "Google didn't answer. The key is saved; check it again later."
        case .garbled: return "Couldn't check the key. It's saved; check it again later."
        }
    }

    /// "1.2 s" (one decimal; under 0.1 s shows "0.1 s").
    static func time(_ ms: Int) -> String {
        let s = max(0.1, Double(ms) / 1000)
        return String(format: "%.1f s", s)
    }

    /// "No answer — took too long".
    static func noAnswer(_ error: String) -> String {
        let e = error.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = e.first else { return "No answer" }
        return "No answer — " + first.lowercased() + String(e.dropFirst())
    }

    /// One log line for a whole Compare: model, time, caption or error, idea names.
    static func compareSummary(_ rows: [SceneUnderstanding.CompareRow]) -> String {
        let parts = rows.map { r -> String in
            let what: String
            if let e = r.error {
                what = "no answer (\(e))"
            } else {
                what = "\"\(r.caption ?? "no caption")\" [" + r.ideaNames.joined(separator: ", ") + "]"
            }
            return "\(r.model.rawValue) \(r.ms) ms \(what)"
        }
        return "[UNDERSTAND] COMPARE " + (parts.isEmpty ? "no rows" : parts.joined(separator: " | "))
    }

    /// VoiceOver for "••••1a2B": "Key saved, ending in 1a2B".
    static func spokenMask(_ masked: String) -> String {
        let tail = masked.replacingOccurrences(of: "•", with: "")
        return tail.isEmpty ? "Key saved" : "Key saved, ending in \(tail)"
    }
}

/// A soft click, the same as the options switches.
@MainActor private func softClick() {
    UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
}

// MARK: - One-time notice

/// "Use Gemini for ideas?" Content only (no scroll view, no padding at the sides): present it
/// with `.geminiNoticeSheet(…)` so it scrolls and gets the drawer's look.
/// Swiping it away answers nothing (consent stays nil; Apple is used).
struct GeminiNotice: View {
    let onAllow: () -> Void
    let onKeepApple: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(UnderstandText.noticeTitle)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(UnderstandText.noticeBody)
                .foregroundStyle(Theme.dim)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button {
                    softClick()
                    onAllow()
                } label: {
                    Text(UnderstandText.allow)
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Theme.background)
                        .background(Theme.ink, in: Capsule())
                        .contentShape(Capsule())
                }
                Button {
                    softClick()
                    onKeepApple()
                } label: {
                    Text(UnderstandText.keepApple)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Theme.ink)
                        .background(Color(white: 0.23), in: Capsule())
                        .contentShape(Capsule())
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(.vertical, 8)
        .foregroundStyle(Theme.ink)
    }
}

extension View {
    /// Presents the Gemini notice as a short sheet in the drawer's look. Each button closes it.
    func geminiNoticeSheet(isPresented: Binding<Bool>, onAllow: @escaping () -> Void,
                           onKeepApple: @escaping () -> Void) -> some View {
        sheet(isPresented: isPresented) {
            ScrollView {
                GeminiNotice(onAllow: { isPresented.wrappedValue = false; onAllow() },
                             onKeepApple: { isPresented.wrappedValue = false; onKeepApple() })
                    .padding(.horizontal, 26)
                    .padding(.top, 18)
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.medium, .large])
            .presentationBackground(Theme.sheet)
            .presentationCornerRadius(26)
        }
    }
}

// MARK: - Options: "Shot ideas" model list

/// One row "Shot ideas: <model>" that opens the model list in place. Choosing a Gemini model
/// with a saved key before the notice was answered shows the notice first.
struct ShotIdeasPicker: View {
    @State private var model = UnderstandSettings.model
    @State private var hasKey = false
    @State private var open = false
    @State private var pending: SceneModel?
    @State private var showNotice = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Button {
                softClick()
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { open.toggle() }
            } label: {
                HStack {
                    Text(UnderstandText.optionsRow(model))
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .foregroundStyle(Theme.dim)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "Open" : "Closed")
            .accessibilityHint("Choose who suggests shots")

            if open {
                VStack(spacing: 0) {
                    ForEach(SceneModel.allCases) { m in
                        modelRow(m)
                    }
                }
                .padding(.leading, 12)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .move(edge: .top)))
            }
        }
        .onAppear {
            model = UnderstandSettings.model
            hasKey = KeyStore.load() != nil
        }
        .geminiNoticeSheet(isPresented: $showNotice, onAllow: {
            UnderstandSettings.consent = true
            choose(UnderstandText.modelAfterNotice(pending ?? model, allowed: true))
        }, onKeepApple: {
            UnderstandSettings.consent = false
            choose(UnderstandText.modelAfterNotice(pending ?? model, allowed: false))
        })
    }

    private func modelRow(_ m: SceneModel) -> some View {
        Button {
            softClick()
            if UnderstandText.needsNotice(m, consent: UnderstandSettings.consent, hasKey: hasKey) {
                pending = m
                showNotice = true
            } else {
                choose(m)
            }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.title)
                    Text(UnderstandText.modelLine(m, hasKey: hasKey))
                        .font(.subheadline)
                        .foregroundStyle(Theme.dim)
                }
                .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .opacity(m == model ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(m == model ? [.isButton, .isSelected] : .isButton)
    }

    private func choose(_ m: SceneModel) {
        pending = nil
        model = m
        UnderstandSettings.choose(m)
        Log.info("[UNDERSTAND] shot ideas model: \(m.rawValue)")
    }
}

// MARK: - Compare models

/// The same still to every model; each one's caption, idea names and time as a card.
/// Runs once on appear. If Gemini isn't allowed yet, the notice comes first ("Keep on this
/// phone" still compares: Gemini cards then say they weren't allowed to send).
struct CompareView: View {
    let still: CGImage?
    let understanding: SceneUnderstanding
    @State private var rows: [SceneUnderstanding.CompareRow]?
    @State private var askNotice = false
    @State private var started = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let still {
                        // What was sent: the still itself, small.
                        Image(still, scale: 1, orientation: .up, label: Text("The camera view that was sent"))
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if still == nil {
                        Text(UnderstandText.noStill)
                            .foregroundStyle(Theme.dim)
                    } else if askNotice {
                        GeminiNotice(onAllow: {
                            UnderstandSettings.consent = true
                            askNotice = false
                            Task { await run(consent: true) }
                        }, onKeepApple: {
                            UnderstandSettings.consent = false
                            askNotice = false
                            Task { await run(consent: false) }
                        })
                    } else if let rows {
                        ForEach(rows) { card($0) }
                        Text("The same picture went to every model.")
                            .font(.footnote)
                            .foregroundStyle(Theme.dim)
                            .padding(.top, 4)
                    } else {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Asking each model…")
                        }
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .foregroundStyle(Theme.ink)
            .navigationTitle("Compare models")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await begin() }
    }

    private func begin() async {
        guard !started else { return }
        started = true
        guard still != nil else {
            Log.warn("[UNDERSTAND] COMPARE no still from the camera")
            return
        }
        if UnderstandSettings.consent == true {
            await run(consent: true)
        } else {
            askNotice = true
        }
    }

    private func run(consent: Bool) async {
        guard let still else { return }
        let key = consent ? KeyStore.load() : nil
        let result = await understanding.compare(still: still, consentGiven: consent, key: key)
        Log.info(UnderstandText.compareSummary(result))
        rows = result
    }

    private func card(_ r: SceneUnderstanding.CompareRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(r.model.title).font(.headline)
                Spacer()
                Text(UnderstandText.time(r.ms))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.dim)
            }
            if let e = r.error {
                Text(UnderstandText.noAnswer(e))
                    .foregroundStyle(Theme.dim)
            } else {
                Text(r.caption ?? "No caption")
                    .font(.title3)
                if !r.ideaNames.isEmpty {
                    Text(r.ideaNames.joined(separator: " · "))
                        .foregroundStyle(Theme.dim)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Settings: "Gemini (optional)"

/// Key field, Paste, Save (then a tiny test call), masked key with Remove, and the
/// "Send camera view to Google" switch. Goes inside SettingsView's Form.
struct GeminiSettingsSection: View {
    private enum Check: Equatable { case none, checking, works, failed(String) }

    @State private var field = ""
    @State private var masked: String?
    @State private var check: Check = .none
    @State private var consentOn = UnderstandSettings.consent == true
    @State private var askConsent = false

    var body: some View {
        Section {
            if let masked {
                HStack {
                    Text(masked)
                        .font(.body.monospaced())
                        .accessibilityLabel(UnderstandText.spokenMask(masked))
                    Spacer()
                    Button("Remove", role: .destructive) { remove() }
                        .buttonStyle(.borderless)
                }
            } else {
                SecureField("Paste your key", text: $field)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .submitLabel(.done)
                    .onSubmit { save() }
                HStack {
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.first ?? ""
                        Task { @MainActor in field = text }
                    }
                    .labelStyle(.titleOnly)
                    .buttonBorderShape(.capsule)
                    Spacer()
                    Button("Save") { save() }
                        .buttonStyle(.borderless)
                        .disabled(field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            checkRow
            Toggle(UnderstandText.consentLabel, isOn: $consentOn)
                .onChange(of: consentOn) { _, on in
                    guard UnderstandSettings.consent != on else { return }
                    // Turning it on shows the notice first; only "Use Gemini" turns it on.
                    if on { askConsent = true; return }
                    UnderstandSettings.consent = false
                    Log.info("[UNDERSTAND] send to Google: off")
                }
                .geminiNoticeSheet(isPresented: $askConsent, onAllow: {
                    UnderstandSettings.consent = true
                    consentOn = true
                    Log.info("[UNDERSTAND] send to Google: on")
                }, onKeepApple: {
                    consentOn = false
                })
                .onChange(of: askConsent) { _, showing in
                    // Swiped away without an answer: the switch goes back off.
                    if !showing, UnderstandSettings.consent != true { consentOn = false }
                }
        } header: {
            Text("Gemini (optional)")
        } footer: {
            Text(UnderstandText.keyFooter + (consentOn ? "" : " With sending off, Klarity uses Apple's model."))
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: consentOn)
        .onAppear {
            masked = KeyStore.load().map(KeyStore.masked)
            consentOn = UnderstandSettings.consent == true
        }
    }

    @ViewBuilder private var checkRow: some View {
        switch check {
        case .none:
            EmptyView()
        case .checking:
            HStack(spacing: 10) {
                ProgressView()
                Text("Checking the key…").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .works:
            Label(UnderstandText.keyWorks, systemImage: "checkmark")
        case .failed(let message):
            Text(message).foregroundStyle(.secondary)
        }
    }

    private func save() {
        let key = field.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        field = ""
        guard KeyStore.save(key) else {
            check = .failed("Couldn't save the key on this phone. Try again.")
            return
        }
        masked = KeyStore.masked(key)
        check = .checking
        // Right after saving a key: the notice (here in Settings, never over the camera).
        if UnderstandText.noticeAfterKeySave(consent: UnderstandSettings.consent) { askConsent = true }
        Task {
            let failure = await GeminiClient().testKey(key)
            // Only the outcome is logged, never the key.
            Log.info("[UNDERSTAND] key check: " + (failure.map { String(describing: $0) } ?? "works"))
            // Removed or replaced while checking: this answer is stale.
            guard masked == KeyStore.masked(key) else { return }
            check = failure == nil ? .works : .failed(UnderstandText.keyResult(failure))
        }
    }

    private func remove() {
        softClick()
        KeyStore.delete()
        masked = nil
        check = .none
        Log.info("[UNDERSTAND] Gemini key removed")
    }
}
