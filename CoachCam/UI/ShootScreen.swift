import AVKit
import Combine
import SwiftUI

/// The camera screen.
///
/// Full-width 3:4 camera at the top; below it one tip line, then the last photo, the shutter
/// and the options button. Hold still and Find the shot frames the best shot (a real lens
/// view) with dots for others; tap one (or anything) and follow the dotted line until it says
/// Ready. You press the shutter: Manual never shoots by itself.
///
/// The shutter never waits for anything: the photo is taken first, kept safely in the app,
/// and only then copied to Photos (asking permission the first time). What fills the screen is
/// the photo: no crop.
///
/// Find the shot can be switched off on the hidden debug screen: then this is a plain camera.
struct ShootScreen: View {
    @StateObject private var camera = CameraService()
    @StateObject private var store = PhotoStore.live()
    // @State, not @StateObject: this screen must not redraw on every analysis. Only the small
    // views that show Find the shot's state observe it.
    @State private var find = FindCamera()
    @AppStorage(SettingsKey.smartCameraEnabled) private var smartOn = true
    @AppStorage(SettingsKey.coaching) private var coaching = true
    @AppStorage(SettingsKey.sounds) private var sounds = true
    @AppStorage(SettingsKey.grid) private var grid = false
    @AppStorage(SettingsKey.autoMode) private var autoMode = true
    @AppStorage(SettingsKey.saveBestOnly) private var saveBestOnly = false
    /// The Auto set being taken (photos stay together; with Save only the best, only the
    /// best goes to Photos).
    @State private var autoSet: AutoSet?

    @State private var lastImage: UIImage?
    /// The last photo's file data, for full-size edited copies.
    @State private var lastData: Data?
    @State private var lastPhotoID: String?
    @State private var photoPop = 0
    @State private var showOptions = false
    @State private var showSettings = false
    @State private var wantSettings = false
    @State private var showViewer = false
    @State private var focusPoint: CGPoint?
    @State private var pinchStartZoom: CGFloat?
    @State private var toast: String?
    /// The current Auto set's photos, in the order taken (they fly into the slots).
    @State private var setThumbs: [UIImage] = []
    @State private var showLibrary = false
    /// The one-time "Use Gemini for ideas?" notice (Find the shot asks at the first still moment).
    @State private var showGeminiNotice = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Theme.background.ignoresSafeArea()
                if camera.authorization == .denied || camera.authorization == .restricted {
                    cameraDenied
                } else {
                    VStack(spacing: 0) {
                        viewfinder
                            .frame(width: geo.size.width, height: geo.size.width * 4 / 3)
                        dock
                    }
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showOptions, onDismiss: {
            if wantSettings { wantSettings = false; showSettings = true }
        }) {
            OptionsDrawer(camera: camera, find: find, openSettings: {
                wantSettings = true
                showOptions = false
            }, compare: CompareSource(understanding: find.understanding, still: { [find] in find.latestStill }))
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(camera: camera, store: store, find: find)
        }
        .fullScreenCover(isPresented: $showViewer) {
            ResultsView(data: lastData, image: lastImage, store: store, status: lastPhotoStatus) { showViewer = false }
        }
        // Anything opening over the camera ends a running set (it can't see what it's shooting).
        .onChange(of: showLibrary || showSettings || showViewer || showOptions || showGeminiNotice) { _, covered in
            if covered, find.setRunning { find.stopSet(reason: "a screen opened over the camera") }
        }
        // Compare models gets a still from when the drawer opened.
        .onChange(of: showOptions) { _, open in
            if open { find.refreshStill() }
        }
        // Before the first online scan: once, never over another screen or a running set.
        .onReceive(find.$geminiNoticeRequest.dropFirst()) { _ in
            guard !(showLibrary || showSettings || showViewer || showOptions || showGeminiNotice),
                  !find.setRunning, UnderstandSettings.consent == nil else { return }
            find.geminiNoticeShown()
            showGeminiNotice = true
        }
        .geminiNoticeSheet(isPresented: $showGeminiNotice, onAllow: {
            UnderstandSettings.consent = true
            Log.info("[UNDERSTAND] notice: Use Gemini")
        }, onKeepApple: {
            UnderstandSettings.consent = false
            UnderstandSettings.model = UnderstandText.modelAfterNotice(UnderstandSettings.model, allowed: false)
            Log.info("[UNDERSTAND] notice: Keep on this phone (shot ideas: Apple)")
        })
        .fullScreenCover(isPresented: $showLibrary) {
            LibraryView(store: store) { showLibrary = false }
        }
        // Volume buttons and the Camera Control button take a photo on press.
        .onCameraCaptureEvent { event in
            if event.phase == .began { shoot(tapTime: CACurrentMediaTime()) }
        }
        .onAppear {
            connectCamera()
            camera.start()
            find.coaching = coaching
            find.sounds = sounds
            find.autoMode = autoMode
            updateFind()
            UIApplication.shared.isIdleTimerDisabled = true
            Task { await store.flush() }   // Photos left over from earlier (e.g. permission was off).
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                camera.start()
                updateFind()
                Task { await store.flush() }   // You may have turned Photos access on in Settings.
            case .background:
                camera.stop()
                find.stop()
            default:
                break
            }
        }
        .onChange(of: smartOn) { _, _ in updateFind() }
        .onChange(of: coaching) { _, on in find.coaching = on }
        .onChange(of: sounds) { _, on in find.sounds = on }
        .onChange(of: autoMode) { _, on in find.autoMode = on }
    }

    /// Starts or stops Find the shot, following the debug switch.
    private func updateFind() {
        if smartOn && scenePhase != .background {
            find.start(camera: camera)
        } else {
            find.stop()
        }
    }

    // MARK: - Shooting

    /// Your shutter press (button, volume or Camera Control). Auto with shots on offer starts
    /// (or stops) the set; otherwise the whole view, right away.
    private func shoot(tapTime: CFTimeInterval) {
        // A set still waiting for its last photos: this press is just a photo.
        if smartOn, autoSet == nil || find.setRunning {
            switch find.shutterPressed(time: tapTime) {
            case .startedSet:
                autoSet = AutoSet(saveBestOnly: saveBestOnly)
                setThumbs = []
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.7)
                return
            case .cancelledSet:
                autoSet = nil
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                return
            case .stoppedSet:
                // Stopped before it took anything: the press still takes a photo.
                if autoSet?.shots.isEmpty ?? true {
                    autoSet = nil
                    break
                }
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                return
            case .photo:
                break
            }
        }
        takePhoto(tapTime: tapTime)
        if smartOn { find.recordShot(time: tapTime) }
    }

    /// Auto takes one photo of the set.
    private func autoShot(score: Double) {
        let tapTime = CACurrentMediaTime()
        autoSet?.shot(tap: tapTime, score: score)
        takePhoto(tapTime: tapTime, yourPress: false)
    }

    /// The set ended: once every photo is in, keep them all or only the best.
    private func finishSetIfComplete() {
        guard let set = autoSet, set.complete else { return }
        autoSet = nil
        let discard = set.discard
        ShotLog.add(.capture, "Auto set saved: \(set.ids.count - discard.count) of \(set.ids.count)\(set.saveBestOnly ? " (Save only the best)" : "")")
        Task { await store.finishSet(discard: discard) }
    }

    private func takePhoto(tapTime: CFTimeInterval, yourPress: Bool = true) {
        camera.capturePhoto(tapTime: tapTime)
        watchForPhoto(tapTime: tapTime)
        // Low light: the photo gathers light a little longer; say so (after the shot started).
        if camera.lowLight { toast = "Hold still…" }
        // The firm tap is for your own press; Auto's own shots stay quiet.
        if yourPress { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.8) }
    }

    @State private var pendingTaps: Set<Double> = []
    /// When each photo's exposure ended, by its tap time (for the timing line).
    @State private var exposureDone: [Double: Double] = [:]

    private func connectCamera() {
        find.onAutoCapture = { score in autoShot(score: score) }
        find.onSetEnded = {
            autoSet?.end()
            finishSetIfComplete()
            if !setThumbs.isEmpty { photoPop += 1 }
            // The filled slots stay a moment, then clear.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                if !find.setRunning { withAnimation(.easeOut(duration: 0.3)) { setThumbs = [] } }
            }
        }
        camera.onExposureDone = { number, tap, done in
            exposureDone = exposureDone.filter { done - $0.value < 10 }
            exposureDone[tap] = done
            ShotLog.add(.capture, String(format: "PHOTO #%d exposure done %.0f ms after the tap: you can move", number,
                                         (done - tap) * 1000))
            // The exposure is over: no need to hold still while it's processed and saved.
            if toast == "Hold still…" { toast = nil }
        }
        camera.onPhoto = { photo in
            Task { @MainActor in
                pendingTaps.remove(photo.timing.tap)
                let data = photo.data
                let preview = Task.detached(priority: .userInitiated) { () -> UIImage? in
                    ImageUtil.thumbnail(from: data, maxPixelSize: 2400)
                }
                let kept = await store.keep(data, fileExtension: photo.fileExtension, timing: photo.timing, frame: nil)
                let savedAt = CACurrentMediaTime()   // Written and verified in the app.
                // Part of an Auto set: hold it back right away (before any other wait), so a save
                // already running can't send it to Photos early.
                var inSet = false
                let isSetShot = autoSet?.shots.contains { abs($0.tap - photo.timing.tap) < 0.0005 } == true
                if let id = kept?.id, isSetShot {
                    // Hold it back first (before any wait), so a save already running can't send
                    // it to Photos early. Then measure how sharp it really is.
                    if autoSet?.saveBestOnly == true { store.holdBack(id) }
                    let sharpness: Double? = autoSet?.saveBestOnly == true
                        ? await Task.detached(priority: .userInitiated) { () -> Double? in
                            ImageUtil.thumbnail(from: data, maxPixelSize: 512)?.cgImage.flatMap { Sharpness.measure($0) }
                        }.value
                        : nil
                    inSet = autoSet?.arrived(tap: photo.timing.tap, id: id, sharpness: sharpness) == true
                    if let group = autoSet?.groupID { store.group(id, into: group) }
                } else if kept == nil {
                    autoSet?.failed(tap: photo.timing.tap)   // Held in memory; it goes to Photos on its own.
                }
                ShotLog.add(.capture, String(format: "PHOTO #%d arrived %.2f s after the tap · %@", photo.timing.number,
                                          CACurrentMediaTime() - photo.timing.tap,
                                          kept.map { "kept safely (\($0.url.lastPathComponent))" } ?? "NOT written to storage — held in memory, Retry banner shown"))
                ShotLog.add(.capture, "  exposure at press: \(photo.timing.exposure.isEmpty ? "?" : photo.timing.exposure)")
                ShotLog.add(.capture, Self.timingLine(photo.timing, exposureDone: exposureDone.removeValue(forKey: photo.timing.tap),
                                                      savedAt: savedAt))
                if toast == "Hold still…" { toast = nil }   // (Normally cleared when the exposure ended.)
                lastImage = await preview.value
                if isSetShot, let img = lastImage { setThumbs.append(img) }
                lastData = data
                lastPhotoID = kept?.id
                if !isSetShot { photoPop += 1 }   // Set photos fly into their slots instead.
                if inSet || kept == nil { finishSetIfComplete() }
                if store.access == .notAsked {
                    await store.askForAccessIfNeeded()   // First photo: the iOS prompt appears now.
                } else {
                    await store.flush()
                }
            }
        }
        camera.onCaptureError = { message in
            ShotLog.add(.capture, "PHOTO FAILED: \(message)")
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            showToast(message)
        }
    }

    /// If no photo has arrived 5 s after a press, say so in the shot log.
    private func watchForPhoto(tapTime: CFTimeInterval) {
        pendingTaps.insert(tapTime)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if pendingTaps.remove(tapTime) != nil {
                ShotLog.add(.capture, "PHOTO MISSING: press 5 s ago, no photo arrived")
                if toast == "Hold still…" { toast = nil }   // Never left on screen for a photo that won't come.
                autoSet?.failed(tap: tapTime)
                finishSetIfComplete()
            }
        }
    }

    /// One photo's steps: tap → capture call (camera queue), capture → exposure done,
    /// exposure done → file saved and verified in the app.
    nonisolated static func timingLine(_ t: ShotTiming, exposureDone: Double?, savedAt: Double) -> String {
        func ms(_ a: Double?, _ b: Double?) -> String {
            guard let a, let b else { return "?" }
            return String(format: "%.0f ms", max(0, b - a) * 1000)
        }
        let call = t.queued ?? t.tap
        return "  timing: tap→capture call \(ms(t.tap, t.queued)) · capture→exposure done \(ms(call, exposureDone))"
            + " · exposure→file saved \(ms(exposureDone, savedAt))"
    }

    private func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if toast == message { toast = nil }
        }
    }

    private var lastPhotoStatus: String {
        guard let id = lastPhotoID else {
            return lastImage == nil ? "" : "Not saved yet. See the message on the camera screen."
        }
        if !store.isPending(id: id) { return "Saved to Photos" }
        switch store.access {
        case .notAsked: return "Safe in Klarity. Waiting for Photos permission."
        case .denied: return "Safe in Klarity. Turn on Photos access."
        case .allowed: return store.isSaving ? "Saving to Photos…" : "Safe in Klarity. Tap Retry on the camera."
        }
    }

    // MARK: - Layout

    private var viewfinder: some View {
        GeometryReader { geo in
            let map = ViewMapping(size: geo.size, mirrored: camera.position == .front)
            ZStack {
                CameraPreview(camera: camera)
                    .gesture(tapGesture(map))
                    .simultaneousGesture(pinchGesture)
                    .accessibilityLabel("Camera view")
                    .accessibilityHint("Tap something to make it the shot.")

                if grid {
                    ThirdsGrid().stroke(Color.white.opacity(0.35), lineWidth: 0.8).allowsHitTesting(false)
                }
                if smartOn {
                    FindOverlay(find: find, mirrored: camera.position == .front)
                }
                if camera.shutterFlash {
                    Color.black.opacity(0.6).allowsHitTesting(false)
                }
                if let point = focusPoint {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Theme.ink, lineWidth: 1.5)
                        .frame(width: 64, height: 64)
                        .position(point)
                        .allowsHitTesting(false)
                }
                VStack {
                    HStack(alignment: .top) {
                        Spacer()
                        Button { showOptions = true } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 40, height: 40)
                                .background(.black.opacity(0.45), in: Circle())
                        }
                        .frame(width: 44, height: 44)
                        .accessibilityLabel("Options")
                    }
                    if let problem = store.problem {
                        SaveBanner(problem: problem) {
                            Task { await store.flush() }
                        }
                    }
                    if let toast {
                        Text(toast)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.black.opacity(0.7), in: Capsule())
                            .accessibilityAddTraits(.isStaticText)
                    }
                    Spacer()
                }
                .padding(12)
            }
        }
        .clipped()
    }

    private var dock: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 6)
            if smartOn {
                TipLine(find: find, coaching: coaching)
                Spacer(minLength: 4)
                ModeSwitch(auto: $autoMode)
            } else {
                Color.clear.frame(height: 24)
            }
            Spacer(minLength: 6)
            if smartOn { SetSlots(find: find, thumbs: setThumbs) }
            HStack {
                lastPhotoButton
                Spacer()
                SetShutter(find: find, smartOn: smartOn) { tapTime in shoot(tapTime: tapTime) }
                Spacer()
                if smartOn {
                    LookAgainButton(find: find)
                } else {
                    Color.clear.frame(width: 64, height: 46)
                }
            }
            .padding(.horizontal, 20)
            Spacer(minLength: 10)
        }
        .frame(maxWidth: .infinity)
    }

    private var lastPhotoButton: some View {
        Button { showLibrary = true } label: {
            Group {
                if let lastImage {
                    Image(uiImage: lastImage).resizable().scaledToFill()
                } else {
                    Theme.soft
                }
            }
            .frame(width: 46, height: 46)
            .clipShape(Circle())
            .phaseAnimator(reduceMotion ? [1.0] : [1.0, 1.25, 1.0], trigger: photoPop) { content, scale in
                content.scaleEffect(scale)
            } animation: { _ in .spring(response: 0.22, dampingFraction: 0.6) }
        }
        .frame(width: 64, height: 46)   // As wide as Look again, so the shutter stays centred.
        .accessibilityLabel(lastImage == nil ? "Your photos" : "Last photo")
        .accessibilityHint("Opens every photo taken in Klarity")
    }

    // MARK: - Gestures

    /// Tap: a dot or the frame becomes the shot; anything else becomes your own shot (and the
    /// camera focuses there).
    private func tapGesture(_ map: ViewMapping) -> some Gesture {
        SpatialTapGesture().onEnded { value in
            if smartOn {
                let upright = map.upright(value.location)
                if find.tap(atUpright: upright, time: CACurrentMediaTime()) { return }
            }
            camera.focus(atLayerPoint: value.location)
            if smartOn { find.userSetExposure() }   // Your exposure wins over face metering.
            focusPoint = value.location
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if focusPoint == value.location { focusPoint = nil }
            }
        }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard !smartOn || find.target == nil else { return }   // The guide owns the zoom.
                if pinchStartZoom == nil { pinchStartZoom = camera.zoom }
                let target = (pinchStartZoom ?? 1) * value.magnification
                camera.setZoom(min(max(target, camera.minDisplayZoom), camera.maxDisplayZoom), smooth: false)
            }
            .onEnded { _ in pinchStartZoom = nil }
    }

    private var cameraDenied: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.largeTitle)
            Text("Klarity needs the camera")
                .font(.title3.weight(.semibold))
            Text("Turn on camera access in Settings.")
                .foregroundStyle(Theme.dim)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.ink)
            .foregroundStyle(.black)
        }
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
        .padding(32)
    }
}

/// Auto / Manual, as two words with a sliding underline.
struct ModeSwitch: View {
    @Binding var auto: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 0) {
            word("Auto", selected: auto) { auto = true }
            word("Manual", selected: !auto) { auto = false }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.6), value: auto)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: auto)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Shooting mode")
    }

    private func word(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(selected ? Theme.ink : Theme.dim)
                    .fixedSize()
                ZStack {
                    if selected {
                        Capsule().fill(Theme.ink)
                            .matchedGeometryEffect(id: "underline", in: underline)
                    }
                }
                .frame(width: 20, height: 2)
                .accessibilityHidden(true)
            }
            .frame(minWidth: 86, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityHint(title == "Auto" ? "One press takes a set of different shots" : "You press for each photo")
    }
}

/// The shutter, showing an Auto set's progress (arcs) and a stop square while it runs.
struct SetShutter: View {
    @ObservedObject var find: FindCamera
    let smartOn: Bool
    let action: (CFTimeInterval) -> Void

    var body: some View {
        ShutterButton(progress: smartOn && find.setRunning ? find.setProgress : 0,
                      count: smartOn && find.setRunning ? find.setCount : SetPlanner.steps.count,
                      busy: smartOn && find.setRunning, action: action)
    }
}

/// The one line of words under the camera.
struct TipLine: View {
    @ObservedObject var find: FindCamera
    let coaching: Bool

    var body: some View {
        // A message about Gemini (bad key, quota…) shows for a few seconds even with coaching off.
        let text = coaching || find.aim?.ready == true || find.showingNotice ? find.tip : ""
        Text(text)
            .font(.body)
            .foregroundStyle(Theme.ink)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(maxWidth: .infinity, minHeight: 24)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.2), value: text)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// Beside the shutter: drop the result (or the pick, or the set) and find a new one.
struct LookAgainButton: View {
    @ObservedObject var find: FindCamera

    var body: some View {
        let on = find.canLookAgain && !find.setRunning
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
            find.lookAgain()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: "viewfinder")
                    .font(.system(size: 21, weight: .medium))
                Text("Look again")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(Theme.ink)
            .frame(width: 64, height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(on ? 1 : 0)
        .disabled(!on)
        .accessibilityHidden(!on)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(.easeOut(duration: 0.2), value: on)
        .accessibilityHint("Finds a new shot")
    }
}

/// Auto: 4 small empty frames above the shutter; each photo of the set flies into its slot.
struct SetSlots: View {
    @ObservedObject var find: FindCamera
    let thumbs: [UIImage]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let show = find.setRunning || !thumbs.isEmpty && find.setProgress > 0
        HStack(spacing: 8) {
            // While the set runs: all its slots. After: only the photos taken (no empty "failures").
            ForEach(0..<(find.setRunning ? find.setCount : thumbs.count), id: \.self) { i in
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Theme.ink.opacity(i == thumbs.count && find.setRunning ? 0.9 : 0.35), lineWidth: 1.2)
                    if i < thumbs.count {
                        Image(uiImage: thumbs[i])
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .transition(reduceMotion ? .opacity : .asymmetric(
                                insertion: .scale(scale: 2.6, anchor: .bottom).combined(with: .offset(y: -60)).combined(with: .opacity),
                                removal: .opacity))
                    }
                }
                .frame(width: 30, height: 40)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.72), value: thumbs.count)
        .frame(height: 44)
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: find.setRunning)
        .opacity(show ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: show)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(show ? "\(thumbs.count) of \(find.setCount) photos taken" : "")
        .accessibilityHidden(!show)
    }
}

/// Explains why photos aren't in Photos yet, with the one action that fixes it.
struct SaveBanner: View {
    let problem: PhotoStore.Problem
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.white)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(buttonTitle, action: buttonAction)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
        }
        .padding(10)
        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        switch problem {
        case .accessDenied(let n):
            return "\(photos(n)) safe in Klarity. Photos access is off, so \(n == 1 ? "it isn't" : "they aren't") in Photos yet."
        case .photosFailed(let n, _):
            return "Couldn't save \(n == 1 ? "1 photo" : "\(n) photos") to Photos. \(n == 1 ? "It's" : "They're") safe in Klarity."
        case .storageFailed(let message):
            return message
        }
    }

    private var buttonTitle: String {
        if case .accessDenied = problem { return "Settings" }
        return "Retry"
    }

    private func buttonAction() {
        if case .accessDenied = problem {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } else {
            retry()
        }
    }

    private func photos(_ n: Int) -> String { n == 1 ? "1 photo is" : "\(n) photos are" }
}


