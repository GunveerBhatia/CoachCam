import AVFoundation
import Combine
import UIKit

/// Which way the camera faces.
enum CameraPosition {
    case back, front
}

/// One of the lens buttons (0.5x, 1x, 2x, 4x, 8x). `zoom` is in "display" units,
/// the same numbers Apple's Camera app shows.
struct LensOption: Identifiable, Hashable {
    let zoom: CGFloat
    var id: CGFloat { zoom }
    var label: String { zoom < 1 ? "0.5" : "\(Int(zoom))" }
    var spokenLabel: String { zoom < 1 ? "Ultra wide, 0.5 times" : "\(Int(zoom)) times zoom" }
}

/// A finished photo straight from the camera, before it's stored anywhere.
struct CapturedPhoto {
    let data: Data
    let fileExtension: String     // "heic" or "jpg"
    var timing: ShotTiming
}

/// Owns the camera: the AVCaptureSession, lens/zoom, focus and photo capture.
///
/// Threading:
/// - All session and device changes happen on `sessionQueue` (AVFoundation is slow and
///   must not block the UI).
/// - Frames arrive on `videoQueue` (M1 only counts them; analysis arrives in M2).
/// - `@Published` properties are only changed on the main thread.
///
/// SAFETY RULE for this file: many AVFoundation setters throw Objective-C exceptions
/// (which Swift can't catch) when a value isn't supported. Every setter is guarded by its
/// matching "can…/is…Supported/available…" check first. `deliversPreviewSizedOutputBuffers`
/// crashed build 6 and must not come back.
final class CameraService: NSObject, ObservableObject {

    // MARK: Published state for the UI

    @Published private(set) var authorization: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isRunning = false
    @Published private(set) var position: CameraPosition = .back
    @Published private(set) var lensOptions: [LensOption] = []
    @Published private(set) var zoom: CGFloat = 1
    @Published private(set) var shutterFlash = false
    /// Which speed features are really on, e.g. ["Zero shutter lag: on", …]. For the debug screen.
    @Published private(set) var featureReport: [String] = []

    /// Called on the main thread with every finished photo.
    var onPhoto: ((CapturedPhoto) -> Void)?
    /// Called on the main thread when a capture fails (the message is shown to you).
    var onCaptureError: ((String) -> Void)?
    /// M2: called on the video queue for every camera frame (analysis and frame memory).
    /// Must return quickly; heavy work goes to other queues. Nil = frames are only counted.
    var frameHandler: ((CMSampleBuffer, FrameInfo) -> Void)?
    /// How the phone is held and which camera is active (read on the video queue).
    let frameContext = FrameContext()

    // MARK: AVFoundation objects

    let session = AVCaptureSession()
    let sessionQueue = DispatchQueue(label: "coachcam.session", qos: .userInitiated)
    private let videoQueue = DispatchQueue(label: "coachcam.video", qos: .userInitiated)
    let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private(set) var videoInput: AVCaptureDeviceInput?
    private var isConfigured = false

    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private(set) var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var previewRotationObservation: NSKeyValueObservation?
    private var captureRotationObservation: NSKeyValueObservation?
    private var maxExposureLevel: Double?      // Only touched on sessionQueue.
    private var inFlightCaptures: [Int64: PhotoCaptureProcessor] = [:]   // Only touched on sessionQueue.
    private var shotCounter = 0                                         // Only touched on sessionQueue.

    // Frame statistics (only touched on videoQueue).
    private var sawFirstFrame = false
    private var framesInWindow = 0
    private var dropsInWindow = 0
    private var windowStart = CACurrentMediaTime()

    // MARK: - Starting and stopping

    /// Asks for camera permission if needed, then starts the camera.
    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.authorization = granted ? .authorized : .denied
                    Log.info("Camera permission: \(granted ? "allowed" : "denied")")
                    if granted { self.startSession() }
                }
            }
        default:
            authorization = AVCaptureDevice.authorizationStatus(for: .video)
            Log.warn("Camera permission not granted")
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    private func startSession() {
        authorization = .authorized
        sessionQueue.async {
            if !self.isConfigured {
                let started = CACurrentMediaTime()
                self.configureSession()
                // Photo size must be set after the configuration is committed, once the
                // camera's real format is active (setting it too early can crash).
                if let device = self.videoInput?.device { self.applyPhotoDimensions(for: device) }
                Metrics.shared.mark(.cameraConfigured, ms: (CACurrentMediaTime() - started) * 1000)
            }
            self.ensureRunning(attempt: 1)
        }
    }

    /// Starts the session and retries if it doesn't come up (iOS sometimes ignores
    /// startRunning() right after the app returns from the background). Runs on sessionQueue.
    private func ensureRunning(attempt: Int) {
        guard isConfigured else { return }
        if !session.isRunning { session.startRunning() }
        let running = session.isRunning
        DispatchQueue.main.async {
            let changed = self.isRunning != running
            self.isRunning = running
            if running && changed { self.setUpRotation() }
        }
        if running {
            if attempt > 1 { Log.info("Camera running (after \(attempt) tries)") }
            return
        }
        if session.isInterrupted && attempt >= 3 {
            Log.info("Waiting for iOS to hand the camera back")
            return
        }
        guard attempt < 5 else {
            Log.error("Camera didn't restart after \(attempt) tries")
            return
        }
        sessionQueue.asyncAfter(deadline: .now() + 0.4) { self.ensureRunning(attempt: attempt + 1) }
    }

    /// Called by the preview view once its layer exists.
    func attachPreview(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        layer.session = session
        setUpRotation()
    }

    // MARK: - Session setup (sessionQueue)

    private func configureSession() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.photo) {
            session.sessionPreset = .photo   // Full-quality 4:3 photos.
        } else {
            Log.warn("Photo preset not supported; using the session default")
        }

        guard let device = Self.bestDevice(for: .back) else {
            Log.error("No back camera found")
            return
        }
        guard replaceInput(with: device) else { return }

        guard session.canAddOutput(photoOutput) else {
            Log.error("Can't add photo output")
            return
        }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality   // Only a ceiling; always allowed.
        applySpeedFeatures()

        // Frames: counted for the debug screen now, analysed from M2 on. Late frames are
        // dropped so the camera never backs up. Frame size is left to AVFoundation.
        let wantedFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        if videoOutput.availableVideoPixelFormatTypes.contains(wantedFormat) {
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: wantedFormat]
        }
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(videoOutput) {
            session.addOutput(videoOutput)
        } else {
            Log.warn("Can't add video data output (frame stats off)")
        }

        NotificationCenter.default.addObserver(self, selector: #selector(sessionRuntimeError(_:)),
                                               name: AVCaptureSession.runtimeErrorNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(sessionInterrupted(_:)),
                                               name: AVCaptureSession.wasInterruptedNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(sessionInterruptionEnded(_:)),
                                               name: AVCaptureSession.interruptionEndedNotification, object: session)
        isConfigured = true
        Log.info("Camera configured with \(device.localizedName)")
    }

    /// Turns on zero shutter lag, responsive capture and fast capture, each only if this
    /// camera supports it, and records what really ended up on. Call inside a configuration
    /// block after the input is in place (support depends on the active camera).
    private func applySpeedFeatures() {
        var report: [String] = []

        if photoOutput.isZeroShutterLagSupported {
            photoOutput.isZeroShutterLagEnabled = true
        }
        report.append("Zero shutter lag: " + onOff(photoOutput.isZeroShutterLagSupported, photoOutput.isZeroShutterLagEnabled))

        if photoOutput.isResponsiveCaptureSupported {
            photoOutput.isResponsiveCaptureEnabled = true
        }
        report.append("Responsive capture: " + onOff(photoOutput.isResponsiveCaptureSupported, photoOutput.isResponsiveCaptureEnabled))

        // Fast capture needs responsive capture to be on first.
        if photoOutput.isResponsiveCaptureEnabled, photoOutput.isFastCapturePrioritizationSupported {
            photoOutput.isFastCapturePrioritizationEnabled = true
        }
        report.append("Fast capture: " + onOff(photoOutput.isFastCapturePrioritizationSupported,
                                               photoOutput.isFastCapturePrioritizationEnabled))

        // Deliberately NOT used: deliversPreviewSizedOutputBuffers (crashed build 6) and
        // auto-deferred delivery (would save a low-quality proxy first).
        Log.info("Speed features — " + report.joined(separator: ", "))
        DispatchQueue.main.async { self.featureReport = report }
    }

    private func onOff(_ supported: Bool, _ enabled: Bool) -> String {
        supported ? (enabled ? "on" : "supported but off") : "not supported"
    }

    /// Picks the best camera. On the back that's the "triple camera", a virtual camera that
    /// combines ultra wide, main and telephoto and switches between them as you zoom.
    static func bestDevice(for position: CameraPosition) -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType]
        let avPosition: AVCaptureDevice.Position
        switch position {
        case .back:
            types = [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            avPosition = .back
        case .front:
            types = [.builtInTrueDepthCamera, .builtInWideAngleCamera]
            avPosition = .front
        }
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: avPosition)
        for type in types {
            if let device = discovery.devices.first(where: { $0.deviceType == type }) { return device }
        }
        return nil
    }

    /// Swaps the camera input. Must be called inside begin/commitConfiguration.
    @discardableResult
    private func replaceInput(with device: AVCaptureDevice) -> Bool {
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if let old = videoInput { session.removeInput(old) }
            guard session.canAddInput(input) else {
                Log.error("Can't add input for \(device.localizedName)")
                if let old = videoInput { session.addInput(old) }
                return false
            }
            session.addInput(input)
            videoInput = input
            configureDefaults(for: device)
            let options = availableLenses(for: device)
            let startZoom = displayZoom(of: device)
            DispatchQueue.main.async {
                self.lensOptions = options
                self.zoom = startZoom
            }
            return true
        } catch {
            Log.error("Camera input error: \(error.localizedDescription)")
            return false
        }
    }

    /// Continuous autofocus/exposure/white balance, and start at 1x (the main camera).
    private func configureDefaults(for device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            let oneX = 1 / Self.zoomMultiplier(device)
            device.videoZoomFactor = clampZoomFactor(oneX, for: device)
        } catch {
            Log.error("Couldn't configure device: \(error.localizedDescription)")
        }
    }

    /// Uses the largest photo size up to about 24 MP (fast, and zero shutter lag works there).
    private func applyPhotoDimensions(for device: AVCaptureDevice) {
        let limit: Int64 = 24_500_000
        let sizes = device.activeFormat.supportedMaxPhotoDimensions
        let best = sizes
            .filter { Int64($0.width) * Int64($0.height) <= limit }
            .max { Int64($0.width) * Int64($0.height) < Int64($1.width) * Int64($1.height) }
        if let best {
            photoOutput.maxPhotoDimensions = best
            Log.info("Photo size: \(best.width)x\(best.height)")
        }
    }

    static func lensName(for device: AVCaptureDevice) -> String {
        switch device.deviceType {
        case .builtInUltraWideCamera: return "Ultra wide"
        case .builtInWideAngleCamera: return device.position == .front ? "Front" : "Main"
        case .builtInTelephotoCamera: return "Telephoto"
        case .builtInTrueDepthCamera: return "Front"
        default: return device.localizedName
        }
    }

    // MARK: - Rotation (main thread)

    /// Keeps the preview upright and makes photos come out the right way up,
    /// even though the app's UI is locked to portrait.
    private func setUpRotation() {
        guard let device = videoInput?.device, let layer = previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        rotationCoordinator = coordinator
        previewRotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview,
                                                         options: [.initial, .new]) { [weak layer] c, _ in
            let angle = c.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async {
                if let connection = layer?.connection, connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
            }
        }
        captureRotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelCapture,
                                                         options: [.initial, .new]) { [weak self] c, _ in
            self?.frameContext.set(angle: c.videoRotationAngleForHorizonLevelCapture)
        }
        frameContext.set(isFront: device.position == .front)
    }

    // MARK: - Coordinate conversion (main thread)

    /// Screen point in the preview → upright photo coordinates (0–1, top-left origin).
    func uprightPoint(fromLayerPoint point: CGPoint) -> CGPoint? {
        guard let layer = previewLayer else { return nil }
        let sensor = layer.captureDevicePointConverted(fromLayerPoint: point)
        return FrameGeometry(rotationAngle: frameContext.snapshot().angle).upright(fromSensor: sensor)
    }

    /// Upright photo coordinates → screen point in the preview.
    func layerPoint(fromUpright point: CGPoint) -> CGPoint? {
        guard let layer = previewLayer else { return nil }
        let sensor = FrameGeometry(rotationAngle: frameContext.snapshot().angle).sensor(fromUpright: point)
        return layer.layerPointConverted(fromCaptureDevicePoint: sensor)
    }

    /// Upright rect → screen rect in the preview.
    func layerRect(fromUpright rect: CGRect) -> CGRect? {
        guard let a = layerPoint(fromUpright: CGPoint(x: rect.minX, y: rect.minY)),
              let b = layerPoint(fromUpright: CGPoint(x: rect.maxX, y: rect.maxY)) else { return nil }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    // MARK: - Faster shutter on motion (M2)

    /// Caps the auto-exposure shutter speed (e.g. 1/250 s) so moving things stay sharp, or
    /// removes the cap (nil). Only applied when the camera supports it in its current mode.
    func setMaxExposure(_ seconds: Double?) {
        sessionQueue.async {
            guard seconds != self.maxExposureLevel, let device = self.videoInput?.device else { return }
            guard device.exposureMode == .continuousAutoExposure || device.exposureMode == .autoExpose else {
                Log.warn("Shutter cap skipped: exposure mode \(device.exposureMode.rawValue)")
                return
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if let seconds {
                    let format = device.activeFormat
                    let wanted = CMTime(seconds: seconds, preferredTimescale: 1_000_000)
                    // Must lie within the format's range or AVFoundation throws.
                    guard CMTimeCompare(wanted, format.minExposureDuration) >= 0,
                          CMTimeCompare(wanted, format.maxExposureDuration) <= 0 else {
                        Log.warn("Shutter cap 1/\(Int(1 / seconds)) s is outside this camera's range")
                        return
                    }
                    device.activeMaxExposureDuration = wanted
                    Log.info("Motion: shutter capped at 1/\(Int((1 / seconds).rounded())) s")
                } else {
                    device.activeMaxExposureDuration = .invalid   // Back to the camera's own choice.
                    Log.info("Motion: shutter cap removed")
                }
                self.maxExposureLevel = seconds
            } catch {
                Log.error("Shutter cap failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Lens and zoom

    /// Which lens buttons make sense for this camera.
    private func availableLenses(for device: AVCaptureDevice) -> [LensOption] {
        let multiplier = Self.zoomMultiplier(device)
        let minDisplay = device.minAvailableVideoZoomFactor * multiplier
        let maxDisplay = min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor) * multiplier
        let candidates: [CGFloat] = device.position == .front ? [1] : [0.5, 1, 2, 4, 8]
        return candidates
            .filter { $0 >= minDisplay - 0.01 && $0 <= maxDisplay + 0.01 }
            .map { LensOption(zoom: $0) }
    }

    private func displayZoom(of device: AVCaptureDevice) -> CGFloat {
        device.videoZoomFactor * Self.zoomMultiplier(device)
    }

    /// Display zoom = videoZoomFactor × this (0.5 on the triple camera). Never 0.
    static func zoomMultiplier(_ device: AVCaptureDevice) -> CGFloat {
        let m = device.displayVideoZoomFactorMultiplier
        return m > 0 ? m : 1
    }

    private func clampZoomFactor(_ factor: CGFloat, for device: AVCaptureDevice) -> CGFloat {
        let upper = min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor)
        return max(device.minAvailableVideoZoomFactor, min(factor, upper))
    }

    /// The largest display zoom allowed (for pinch). Capped at 16x.
    var maxDisplayZoom: CGFloat {
        guard let device = videoInput?.device else { return 1 }
        let upper = min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor)
        return min(upper * Self.zoomMultiplier(device), 16)
    }

    var minDisplayZoom: CGFloat {
        guard let device = videoInput?.device else { return 1 }
        return device.minAvailableVideoZoomFactor * Self.zoomMultiplier(device)
    }

    /// Sets the zoom in display units (0.5, 1, 2, 4, 8…). `smooth` ramps like a lens tap.
    func setZoom(_ display: CGFloat, smooth: Bool) {
        sessionQueue.async {
            guard let device = self.videoInput?.device else { return }
            let factor = self.clampZoomFactor(display / Self.zoomMultiplier(device), for: device)
            do {
                try device.lockForConfiguration()
                if smooth {
                    device.ramp(toVideoZoomFactor: factor, withRate: 12)
                } else {
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = factor
                }
                device.unlockForConfiguration()
            } catch {
                Log.error("Zoom failed: \(error.localizedDescription)")
            }
            let newZoom = factor * Self.zoomMultiplier(device)
            DispatchQueue.main.async { self.zoom = newZoom }
        }
    }

    // MARK: - Flip front/back

    func flipCamera() {
        let target: CameraPosition = position == .back ? .front : .back
        sessionQueue.async {
            guard let device = Self.bestDevice(for: target) else {
                Log.error("No \(target) camera")
                return
            }
            self.session.beginConfiguration()
            let ok = self.replaceInput(with: device)
            self.maxExposureLevel = nil   // New camera starts without a cap.
            if ok { self.applySpeedFeatures() }
            self.session.commitConfiguration()
            if ok { self.applyPhotoDimensions(for: device) }
            DispatchQueue.main.async {
                if ok { self.position = target }
                self.setUpRotation()
            }
            Log.info("Switched to \(target) camera: \(device.localizedName)")
        }
    }

    // MARK: - Tap to focus

    /// `layerPoint` is where you tapped, in the preview's coordinates.
    func focus(atLayerPoint layerPoint: CGPoint) {
        guard let layer = previewLayer else { return }
        let devicePoint = layer.captureDevicePointConverted(fromLayerPoint: layerPoint)
        sessionQueue.async {
            guard let device = self.videoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
            } catch {
                Log.error("Focus failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Photo capture

    /// Takes one photo right now. `tapTime` is `CACurrentMediaTime()` at the moment your
    /// finger touched the shutter; every later step is timed against it.
    /// Nothing here waits for permissions or analysis.
    func capturePhoto(tapTime: CFTimeInterval) {
        // Read the tilt of the phone now (main thread) so the photo is rotated correctly.
        let angle = rotationCoordinator?.videoRotationAngleForHorizonLevelCapture ?? 90
        sessionQueue.async {
            // capturePhoto throws an exception if there's no live, enabled video connection.
            guard self.session.isRunning,
                  let connection = self.photoOutput.connection(with: .video),
                  connection.isEnabled, connection.isActive else {
                Log.warn("Shutter ignored: camera not ready")
                DispatchQueue.main.async { self.onCaptureError?("The camera isn't ready yet. Try again.") }
                return
            }
            let useHEVC = self.photoOutput.availablePhotoCodecTypes.contains(.hevc)
            let settings = useHEVC
                ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                : AVCapturePhotoSettings()
            settings.maxPhotoDimensions = self.photoOutput.maxPhotoDimensions
            // Balanced keeps zero shutter lag and still lets iOS do its normal processing.
            // It must not exceed the output's maximum, or AVFoundation throws.
            let wanted: AVCapturePhotoOutput.QualityPrioritization = .balanced
            settings.photoQualityPrioritization =
                wanted.rawValue <= self.photoOutput.maxPhotoQualityPrioritization.rawValue
                ? wanted : self.photoOutput.maxPhotoQualityPrioritization
            if connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }

            self.shotCounter += 1
            let device = self.videoInput?.device
            var timing = ShotTiming(number: self.shotCounter, tap: tapTime)
            timing.queued = CACurrentMediaTime()
            timing.zeroShutterLag = self.photoOutput.isZeroShutterLagEnabled
            timing.responsive = self.photoOutput.isResponsiveCaptureEnabled
            timing.fastCapture = self.photoOutput.isFastCapturePrioritizationEnabled
            timing.lens = device.map { Self.lensName(for: $0.activePrimaryConstituent ?? $0) } ?? "?"
            timing.zoom = device.map { Double(self.displayZoom(of: $0)) } ?? 1

            let id = settings.uniqueID
            let processor = PhotoCaptureProcessor(
                timing: timing,
                hostTime: { [weak self] time in self?.hostSeconds(time) },
                willCapture: { [weak self] in self?.flashShutter() },
                completion: { [weak self] result in
                    self?.finishCapture(result, fileExtension: useHEVC ? "heic" : "jpg")
                    self?.sessionQueue.async { self?.inFlightCaptures[id] = nil }
                }
            )
            self.inFlightCaptures[id] = processor
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    /// Converts a photo's timestamp to the same clock as `CACurrentMediaTime()`.
    fileprivate func hostSeconds(_ time: CMTime) -> CFTimeInterval? {
        guard time.isValid else { return nil }
        let host = CMClockGetHostTimeClock()
        let converted: CMTime
        if let clock = session.synchronizationClock {
            converted = CMSyncConvertTime(time, from: clock, to: host)
        } else {
            converted = time   // Capture timestamps use the host clock on iOS.
        }
        let seconds = CMTimeGetSeconds(converted)
        return seconds.isFinite ? seconds : nil
    }

    /// Brief dimming of the viewfinder when the shutter fires.
    private func flashShutter() {
        DispatchQueue.main.async {
            self.shutterFlash = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.shutterFlash = false }
        }
    }

    private func finishCapture(_ result: Result<(Data, ShotTiming), Error>, fileExtension: String) {
        DispatchQueue.main.async {
            switch result {
            case .failure(let error):
                Log.error("Capture failed: \(error.localizedDescription)")
                self.onCaptureError?("The photo couldn't be taken: \(error.localizedDescription)")
            case .success(let (data, timing)):
                self.onPhoto?(CapturedPhoto(data: data, fileExtension: fileExtension, timing: timing))
            }
        }
    }

    // MARK: - Capability report

    /// A plain-text list of what this iPhone's cameras allow apps to control.
    func capabilityReport(completion: @escaping (String) -> Void) {
        sessionQueue.async {
            let text = CapabilityProbe.report(photoOutput: self.photoOutput, activeDevice: self.videoInput?.device)
            DispatchQueue.main.async { completion(text) }
        }
    }

    // MARK: - Session notifications

    @objc private func sessionRuntimeError(_ note: Notification) {
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError
        Log.error("Session runtime error: \(error?.localizedDescription ?? "unknown")")
        if error?.code == .mediaServicesWereReset {
            sessionQueue.async { self.ensureRunning(attempt: 1) }
        }
    }

    @objc private func sessionInterrupted(_ note: Notification) {
        let raw = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int ?? -1
        let reason: String
        switch AVCaptureSession.InterruptionReason(rawValue: raw) {
        case .videoDeviceNotAvailableInBackground: reason = "app went to background"
        case .audioDeviceInUseByAnotherClient: reason = "audio in use by another app"
        case .videoDeviceInUseByAnotherClient: reason = "camera in use by another app"
        case .videoDeviceNotAvailableWithMultipleForegroundApps: reason = "multiple apps on screen"
        case .videoDeviceNotAvailableDueToSystemPressure: reason = "phone too hot / system pressure"
        default: reason = "reason \(raw)"
        }
        Log.info("Camera paused: \(reason)")
        DispatchQueue.main.async { self.isRunning = false }
    }

    @objc private func sessionInterruptionEnded(_ note: Notification) {
        Log.info("Camera pause ended")
        sessionQueue.async { self.ensureRunning(attempt: 1) }
    }
}

// MARK: - Frames (counted only, for the debug screen)

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        if !sawFirstFrame {
            sawFirstFrame = true
            Metrics.shared.markFirstFrame()
        }
        framesInWindow += 1
        if let frameHandler {
            let context = frameContext.snapshot()
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let time = hostSeconds(pts) ?? CACurrentMediaTime()
            frameHandler(sampleBuffer, FrameInfo(rotationAngle: context.angle, isFrontCamera: context.isFront, time: time))
        }
        publishFrameStatsIfDue()
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        dropsInWindow += 1
        publishFrameStatsIfDue()
    }

    private func publishFrameStatsIfDue() {
        let now = CACurrentMediaTime()
        let elapsed = now - windowStart
        guard elapsed >= 1 else { return }
        Metrics.shared.addFrameStats(fps: Double(framesInWindow) / elapsed, dropped: dropsInWindow)
        framesInWindow = 0
        dropsInWindow = 0
        windowStart = now
    }
}

/// Camera facts that travel with each frame to the analyzer.
struct FrameInfo {
    /// Rotation that makes the frame upright (0/90/180/270).
    var rotationAngle: CGFloat
    var isFrontCamera: Bool
    /// When the frame was captured, on the `CACurrentMediaTime()` clock (same as shutter taps).
    var time: Double
}

/// Thread-safe holder for "how is the phone held" and "which camera", written on the main
/// thread and read on the video queue for every frame.
final class FrameContext {
    private let lock = NSLock()
    private var angle: CGFloat = 90   // Portrait until the rotation coordinator reports.
    private var isFront = false

    func set(angle: CGFloat) {
        lock.lock(); self.angle = angle; lock.unlock()
    }

    func set(isFront: Bool) {
        lock.lock(); self.isFront = isFront; lock.unlock()
    }

    func snapshot() -> (angle: CGFloat, isFront: Bool) {
        lock.lock(); defer { lock.unlock() }
        return (angle, isFront)
    }
}
