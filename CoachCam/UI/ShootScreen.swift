import AVKit
import SwiftUI

/// The Shoot screen.
///
/// M1 shows only: viewfinder, shutter, last-photo thumbnail, camera flip, lens buttons, More.
/// Empty space is kept where later milestones add controls, so nothing jumps:
///   - top left: the Auto/Guide switch (M2)
///   - the row above the shutter: Looks (M5) on the left, Detect (M3) on the right
///
/// The shutter never waits for anything: the photo is taken first, kept safely in the app,
/// and only then copied to Photos (asking permission the first time).
struct ShootScreen: View {
    @StateObject private var camera = CameraService()
    @StateObject private var store = PhotoStore.live()

    @State private var lastImage: UIImage?
    @State private var lastPhotoID: String?
    @State private var showSettings = false
    @State private var showViewer = false
    @State private var focusPoint: CGPoint?
    @State private var pinchStartZoom: CGFloat?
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
                        Spacer(minLength: 8)
                        reservedRow
                        bottomBar
                        Spacer(minLength: 8)
                    }
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showSettings) {
            SettingsView(camera: camera, store: store)
        }
        .fullScreenCover(isPresented: $showViewer) {
            PhotoViewer(image: lastImage, status: lastPhotoStatus) { showViewer = false }
        }
        // Volume buttons and the Camera Control button take a photo on press.
        .onCameraCaptureEvent { event in
            if event.phase == .began { shoot(tapTime: CACurrentMediaTime()) }
        }
        .onAppear {
            connectCamera()
            camera.start()
            UIApplication.shared.isIdleTimerDisabled = true
            Task { await store.flush() }   // Photos left over from earlier (e.g. permission was off).
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                camera.start()
                Task { await store.flush() }   // You may have turned Photos access on in Settings.
            case .background:
                camera.stop()
            default:
                break
            }
        }
    }

    // MARK: - Shooting

    private func shoot(tapTime: CFTimeInterval) {
        camera.capturePhoto(tapTime: tapTime)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func connectCamera() {
        camera.onPhoto = { photo in
            Task { @MainActor in
                let data = photo.data
                let preview = Task.detached(priority: .userInitiated) {
                    ImageUtil.thumbnail(from: data, maxPixelSize: 2400)
                }
                let kept = await store.keep(data, fileExtension: photo.fileExtension, timing: photo.timing)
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
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            showToast(message)
        }
    }

    private func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            if toast == message { toast = nil }
        }
    }

    private var lastPhotoStatus: String {
        guard let id = lastPhotoID else {
            return lastImage == nil ? "" : "Not saved yet. See the message on the camera screen."
        }
        if !store.isPending(id: id) { return "Saved to Photos" }
        switch store.access {
        case .notAsked: return "Safe in Coach Cam. Waiting for Photos permission."
        case .denied: return "Safe in Coach Cam. Turn on Photos access to save it to Photos."
        case .allowed: return store.isSaving ? "Saving to Photos…" : "Safe in Coach Cam. Not in Photos yet — tap Retry on the camera screen."
        }
    }

    // MARK: - Layout

    private var topBar: some View {
        HStack {
            // Reserved for the Auto/Guide switch (M2).
            Color.clear.frame(width: 140, height: 44)
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(.white)
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreview(camera: camera)
                .gesture(focusGesture)
                .simultaneousGesture(pinchGesture)
                .accessibilityLabel("Viewfinder")
                .accessibilityHint("Tap to focus. Pinch to zoom.")

            if camera.shutterFlash {
                Color.black.opacity(0.6).allowsHitTesting(false)
            }
            if let point = focusPoint {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Theme.accent, lineWidth: 1.5)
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

    /// Reserved: Looks (M5) on the left, Detect (M3) on the right.
    private var reservedRow: some View {
        Color.clear.frame(height: 44)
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
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.35), lineWidth: 1))
            }
            .accessibilityLabel(lastImage == nil ? "No photos yet" : "Last photo")

            Spacer()
            ShutterButton { tapTime in shoot(tapTime: tapTime) }
            Spacer()

            Button { camera.flipCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .foregroundStyle(.white)
            .accessibilityLabel(camera.position == .back ? "Switch to front camera" : "Switch to back camera")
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
                        .foregroundStyle(isActive ? Theme.accent : .white)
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

    private var focusGesture: some Gesture {
        SpatialTapGesture().onEnded { value in
            camera.focus(atLayerPoint: value.location)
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
                let target = (pinchStartZoom ?? 1) * value.magnification
                camera.setZoom(min(max(target, camera.minDisplayZoom), camera.maxDisplayZoom), smooth: false)
            }
            .onEnded { _ in pinchStartZoom = nil }
    }

    private var cameraDenied: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.largeTitle)
            Text("Coach Cam needs the camera")
                .font(.title3.weight(.semibold))
            Text("Turn on camera access in Settings.")
                .foregroundStyle(.secondary)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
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
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(buttonTitle, action: buttonAction)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .foregroundStyle(.black)
        }
        .padding(10)
        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        switch problem {
        case .accessDenied(let n):
            return "\(photos(n)) safe in Coach Cam. Photos access is off, so \(n == 1 ? "it isn't" : "they aren't") in Photos yet."
        case .photosFailed(let n, _):
            return "Couldn't save \(photos(n)) to Photos. \(n == 1 ? "It's" : "They're") safe in Coach Cam."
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

/// Full-screen view of the last photo with its save status.
struct PhotoViewer: View {
    let image: UIImage?
    let status: String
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
        }
    }
}
