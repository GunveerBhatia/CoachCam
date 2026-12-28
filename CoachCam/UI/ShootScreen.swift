import AVKit
import SwiftUI

/// The camera screen: one smart camera.
///
/// Shows only: viewfinder with ONE frame (the photo you'll get) and up to 2 dots for other
/// shots, shutter, last-photo thumbnail, hands-free (right of the shutter), flip, lens buttons,
/// More. Swipe on the viewfinder or tap a dot to change shot; tap a subject to keep it
/// selected; tap empty space to release (and focus there).
///
/// The shutter never waits for anything: the photo is taken first, kept safely in the app,
/// and only then copied to Photos (asking permission the first time). With a frame on screen
/// you get the framed photo (the full original stays recoverable); without one, the full photo.
///
/// The smart camera can be switched off on the hidden debug screen: then this is a plain
/// camera (no analysis, no frame, no hands-free), to tell camera bugs from smart-camera bugs.
struct ShootScreen: View {
    @StateObject private var camera = CameraService()
    @StateObject private var store = PhotoStore.live()
    // @State, not @StateObject: this screen must not redraw on every analysis. Only the small
    // views that show the smart camera's state observe it.
    @State private var smart = SmartCamera()
    @AppStorage(SettingsKey.smartCameraEnabled) private var smartOn = true
    @AppStorage(SettingsKey.handsFree) private var handsFree = false
    /// The frame chosen at each shutter press, by press time (nil = full photo).
    @State private var framesByTap: [Double: CGRect?] = [:]

    @State private var lastImage: UIImage?
    @State private var lastPhotoID: String?
    @State private var showSettings = false
    @State private var showViewer = false
    @State private var focusPoint: CGPoint?
    @State private var pinchStartZoom: CGFloat?
    @State private var lastPinch = 0.0
    @State private var toast: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                if camera.authorization == .denied || camera.authorization == .restricted {
                    cameraDenied
                } else {
                    VStack(spacing: 0) {
                        topBar
                        viewfinder
                            .frame(width: geo.size.width, height: geo.size.width * 4 / 3)
                        Spacer(minLength: 4)
                        dotsRow
                        bottomBar
                        Spacer(minLength: 8)
                    }
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showSettings) {
            SettingsView(camera: camera, store: store, smart: smart)
        }
        .fullScreenCover(isPresented: $showViewer) {
            PhotoViewer(image: lastImage, status: lastPhotoStatus, framedCopyAvailable: framedCopyAvailable,
                        addFramedCopy: addFramedCopy) { showViewer = false }
        }
        // Volume buttons and the Camera Control button take a photo on press.
        .onCameraCaptureEvent { event in
            if event.phase == .began { shoot(tapTime: CACurrentMediaTime()) }
        }
        .onAppear {
            connectCamera()
            camera.start()
            smart.handsFree = handsFree
            updateSmart()
            UIApplication.shared.isIdleTimerDisabled = true
            Task { await store.flush() }   // Photos left over from earlier (e.g. permission was off).
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                camera.start()
                updateSmart()
                Task { await store.flush() }   // You may have turned Photos access on in Settings.
            case .background:
                camera.stop()
                smart.stop()
            default:
                break
            }
        }
        .onChange(of: smartOn) { _, _ in updateSmart() }
        .onChange(of: handsFree) { _, on in
            smart.handsFree = on
            showToast(on ? "Hands-free on" : "Hands-free off")
        }
        // Never shoot by itself behind Settings or the photo viewer, or when the app isn't active.
        .onChange(of: showSettings) { _, _ in updatePause() }
        .onChange(of: showViewer) { _, _ in updatePause() }
        .onChange(of: scenePhase) { _, _ in updatePause() }
    }

    private func updatePause() {
        smart.pausedBecause = showSettings ? "Settings open"
            : showViewer ? "photo open"
            : scenePhase != .active ? "app not active"
            : nil
    }

    /// Starts or stops the smart camera, following the debug switch.
    private func updateSmart() {
        if smartOn && scenePhase != .background {
            smart.start(camera: camera)
        } else {
            smart.stop()
        }
    }

    // MARK: - Shooting

    /// Your shutter tap (button, volume or Camera Control).
    private func shoot(tapTime: CFTimeInterval) {
        let frame: CGRect? = smartOn ? smart.current?.frame : nil
        framesByTap[tapTime] = .some(frame)
        camera.capturePhoto(tapTime: tapTime)
        watchForPhoto(tapTime: tapTime, kind: "shutter")
        // Low light: the photo gathers light a little longer; say so (after the shot started).
        if camera.lowLight { toast = "Hold still…" }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if smartOn { smart.recordCapture(time: tapTime, manual: true) }
    }

    private func connectCamera() {
        smart.onAutoCapture = { shot in
            let tapTime = CACurrentMediaTime()
            framesByTap[tapTime] = .some(shot.frame)
            camera.capturePhoto(tapTime: tapTime)
            watchForPhoto(tapTime: tapTime, kind: "hands-free")
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        camera.onPhoto = { photo in
            Task { @MainActor in
                let frame = framesByTap.removeValue(forKey: photo.timing.tap) ?? nil
                let data = photo.data
                let preview = Task.detached(priority: .userInitiated) { () -> UIImage? in
                    guard let image = ImageUtil.thumbnail(from: data, maxPixelSize: 2400) else { return nil }
                    guard let frame, let cg = image.cgImage else { return image }
                    let px = FrameComposer.pixelRect(frame, in: CGSize(width: cg.width, height: cg.height))
                    return cg.cropping(to: px).map { UIImage(cgImage: $0) } ?? image
                }
                let kept = await store.keep(data, fileExtension: photo.fileExtension, timing: photo.timing, frame: frame)
                ShotLog.shared.add(String(format: "PHOTO #%d arrived %.2f s after the tap · %@ · %@", photo.timing.number,
                                          CACurrentMediaTime() - photo.timing.tap,
                                          frame.map { String(format: "framed %.0f%%×%.0f%% of the photo", $0.width * 100, $0.height * 100) } ?? "full photo",
                                          kept.map { "kept safely (\($0.url.lastPathComponent))" } ?? "NOT written to storage — held in memory, Retry banner shown"))
                ShotLog.shared.add("  exposure at press: \(photo.timing.exposure.isEmpty ? "?" : photo.timing.exposure)")
                ShotLog.shared.add("  photo's own EXIF: \(ExposureNote.exifSummary(data))")
                if toast == "Hold still…" { toast = nil }
                lastImage = await preview.value
                lastPhotoID = kept?.id
                if store.access == .notAsked {
                    await store.askForAccessIfNeeded()   // First photo: the iOS prompt appears now.
                } else {
                    await store.flush()
                }
            }
        }
        camera.onCaptureError = { message in
            ShotLog.shared.add("PHOTO FAILED: \(message)")
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            showToast(message)
        }
    }

    /// If no photo has arrived 5 s after a press, say so in the shot log.
    private func watchForPhoto(tapTime: CFTimeInterval, kind: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if framesByTap.removeValue(forKey: tapTime) != nil {
                ShotLog.shared.add("PHOTO MISSING: \(kind) press 5 s ago, no photo arrived")
            }
        }
    }

    private func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if toast == message { toast = nil }
        }
    }

    private var framedCopyAvailable: Bool {
        guard let id = lastPhotoID else { return false }
        return store.framedCopy(for: id) != nil
    }

    private func addFramedCopy() {
        guard let id = lastPhotoID else { return }
        Task {
            let ok = await store.saveFramedCopyToPhotos(id: id)
            showToast(ok ? "Framed photo added to Photos" : "Couldn't add it to Photos. Try again.")
        }
    }

    private var lastPhotoStatus: String {
        guard let id = lastPhotoID else {
            return lastImage == nil ? "" : "Not saved yet. See the message on the camera screen."
        }
        if !store.isPending(id: id) {
            return framedCopyAvailable ? "Full photo saved to Photos. Framed version kept in Klarity." : "Saved to Photos"
        }
        switch store.access {
        case .notAsked: return "Safe in Klarity. Waiting for Photos permission."
        case .denied: return "Safe in Klarity. Turn on Photos access to save it to Photos."
        case .allowed: return store.isSaving ? "Saving to Photos…" : "Safe in Klarity. Not in Photos yet — tap Retry on the camera screen."
        }
    }

    // MARK: - Layout

    private var topBar: some View {
        HStack {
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
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(.white)
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 14)
        .frame(height: 56)
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(camera: camera)
                .gesture(tapGesture)
                .simultaneousGesture(pinchGesture)
                .simultaneousGesture(swipeGesture)
                .accessibilityLabel("Viewfinder")
                .accessibilityHint("Tap a subject to keep it in the frame. Pinch to zoom.")

            if smartOn {
                ShotOverlay(smart: smart, camera: camera, handsFree: handsFree)
            }
            if camera.shutterFlash {
                Color.black.opacity(0.6).allowsHitTesting(false)
            }
            if let point = focusPoint {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.white, lineWidth: 1.5)
                    .frame(width: 72, height: 72)
                    .position(point)
                    .allowsHitTesting(false)
            }
            VStack {
                if let problem = store.problem {
                    SaveBanner(problem: problem) {
                        Task { await store.flush() }
                    }
                    .padding(.top, 8)
                }
                if let toast {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.black.opacity(0.7), in: Capsule())
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isStaticText)
                }
                Spacer()
                lensButtons.padding(.bottom, 12)
            }
            .padding(.horizontal, 12)
        }
        .clipped()
    }

    @ViewBuilder
    private var dotsRow: some View {
        if smartOn {
            ShotDots(smart: smart)
        } else {
            Color.clear.frame(height: 44)
        }
    }

    private var bottomBar: some View {
        HStack {
            Button { if lastImage != nil { showViewer = true } } label: {
                Group {
                    if let lastImage {
                        Image(uiImage: lastImage).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.08)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.8), lineWidth: 1.5))
            }
            .accessibilityLabel(lastImage == nil ? "No photos yet" : "Last photo")

            Spacer()
            ShutterButton { tapTime in shoot(tapTime: tapTime) }
            Spacer()

            if smartOn {
                HandsFreeButton(isOn: $handsFree, smart: smart)
            } else {
                Color.clear.frame(width: 56, height: 56)
            }
        }
        .padding(.horizontal, 28)
    }

    private var lensButtons: some View {
        let options = camera.lensOptions
        let active = options.last(where: { camera.zoom >= $0.zoom - 0.05 }) ?? options.first
        return HStack(spacing: 6) {
            ForEach(options) { option in
                let isActive = option == active
                Button { camera.setZoom(option.zoom, smooth: !reduceMotion) } label: {
                    Text(isActive ? zoomText(camera.zoom) : option.label)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.75))
                        .frame(minWidth: 40, minHeight: 40)
                        .background(Theme.chipBackground, in: Circle())
                }
                .accessibilityLabel(option.spokenLabel)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.black.opacity(0.25), in: Capsule())
        .opacity(options.count > 1 ? 1 : 0)
    }

    private func zoomText(_ zoom: CGFloat) -> String {
        let rounded = (zoom * 10).rounded() / 10
        return rounded.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }

    // MARK: - Gestures

    /// Tap: selects the subject you tapped (it stays selected as you move). Tap on empty space
    /// releases the selection and focuses there.
    private var tapGesture: some Gesture {
        SpatialTapGesture().onEnded { value in
            if smartOn, let upright = camera.uprightPoint(fromLayerPoint: value.location),
               smart.tap(atUpright: upright, time: CACurrentMediaTime()) {
                UISelectionFeedbackGenerator().selectionChanged()
                return
            }
            camera.focus(atLayerPoint: value.location)
            if smartOn { smart.userSetExposure() }   // Your exposure wins over face metering.
            focusPoint = value.location
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if focusPoint == value.location { focusPoint = nil }
            }
        }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchStartZoom == nil { pinchStartZoom = camera.zoom }
                lastPinch = CACurrentMediaTime()
                let target = (pinchStartZoom ?? 1) * value.magnification
                camera.setZoom(min(max(target, camera.minDisplayZoom), camera.maxDisplayZoom), smooth: false)
            }
            .onEnded { _ in
                pinchStartZoom = nil
                lastPinch = CACurrentMediaTime()
            }
    }

    /// Horizontal swipe of 40 points or more: next or previous shot. Ignored during and just
    /// after a pinch, so lifting one finger doesn't count as a swipe.
    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 40)
            .onEnded { value in
                guard smartOn, pinchStartZoom == nil, CACurrentMediaTime() - lastPinch > 0.4 else { return }
                let dx = value.translation.width, dy = value.translation.height
                guard abs(dx) >= 40, abs(dx) > abs(dy) * 1.5, smart.shots.count > 1 else { return }
                let next = (smart.currentIndex + (dx < 0 ? 1 : -1) + smart.shots.count) % smart.shots.count
                smart.show(index: next)
                UISelectionFeedbackGenerator().selectionChanged()
            }
    }

    private var cameraDenied: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.largeTitle)
            Text("Klarity needs the camera")
                .font(.title3.weight(.semibold))
            Text("Turn on camera access in Settings.")
                .foregroundStyle(.secondary)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(.black)
        }
        .multilineTextAlignment(.center)
        .padding(32)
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
            return "Couldn't save \(photos(n)) to Photos. \(n == 1 ? "It's" : "They're") safe in Klarity."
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

/// Full-screen view of the last photo (the framed version) with its save status.
struct PhotoViewer: View {
    let image: UIImage?
    let status: String
    /// The full original went to Photos and the framed version is kept in Klarity.
    var framedCopyAvailable = false
    var addFramedCopy: () -> Void = {}
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Last photo")
            }
            HStack(alignment: .top) {
                Text(status)
                    .font(.footnote)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.6), in: Capsule())
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.6), in: Circle())
                }
                .foregroundStyle(.white)
                .accessibilityLabel("Close")
            }
            .padding()
            if framedCopyAvailable {
                VStack {
                    Spacer()
                    Button("Add framed photo to Photos", action: addFramedCopy)
                        .font(.body.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(.white)
                        .foregroundStyle(.black)
                        .padding(.bottom, 32)
                }
            }
        }
    }
}

