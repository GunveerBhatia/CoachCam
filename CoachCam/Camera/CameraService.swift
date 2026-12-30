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
    /// Low light (from the camera's real ISO and shutter time): photos use `.quality`
    /// processing and fast capture is off. Changes rarely (hysteresis + hold).
    @Published private(set) var lowLight = false

    /// Called on the main thread with every finished photo.
    var onPhoto: ((CapturedPhoto) -> Void)?
    /// Called on the main thread when a photo's exposure is done (the phone may move now):
    /// the photo's number, its tap time and when the exposure ended (`CACurrentMediaTime()`).
    var onExposureDone: ((_ number: Int, _ tap: CFTimeInterval, _ time: CFTimeInterval) -> Void)?
    /// Called on the main thread when a capture fails (the message is shown to you).
    var onCaptureError: ((String) -> Void)?
    /// M2: called on the video queue for every camera frame (analysis and frame memory).
    /// Must return quickly; heavy work goes to other queues. Nil = frames are only counted.
    var frameHandler: ((CMSampleBuffer, FrameInfo) -> Void)?
    /// How the phone is held and which camera is active (read on the video queue).
    let frameContext = FrameContext()
    /// Latest exposure reading and light state, readable from any thread.
    let light = LightBox()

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
    /// The cap the motion policy asks for; applied only while `lightPolicy` allows it.
    private var wantedCap: Double?             // Only touched on sessionQueue.
    private var lightPolicy = LightPolicy()    // Only touched on sessionQueue.
    private var lightTimer: DispatchSourceTimer?
    /// Face metering moved the exposure point (so it must be put back when the face goes).
    private var faceMetering = false           // Only touched on sessionQueue.
    private var appliedBias: Float = 0         // Only touched on sessionQueue.
    private var inFlightCaptures: [Int64: PhotoCaptureProcessor] = [:]   // Only touched on sessionQueue.
    private var shotCounter = 0                                         // Only touched on sessionQueue.

    // Frame statistics (only touched on videoQueue).
    private var sawFirstFrame = false
    private var framesInWindow = 0
    /// Zoom label updates (video queue only).
    private var publishedZoom: CGFloat = 0
    private var lastZoomPublish = 0.0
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
        startLightMonitor()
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

        // Fast capture needs responsive capture to be on first. Off in low light (see LightPolicy).
        if photoOutput.isResponsiveCaptureEnabled, photoOutput.isFastCapturePrioritizationSupported {
            photoOutput.isFastCapturePrioritizationEnabled = !lightPolicy.state.dim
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
            frameContext.set(device: device)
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
            if device.exposureTargetBias != 0 { device.setExposureTargetBias(0, completionHandler: nil) }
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

    /// Asks for a shutter-speed cap (e.g. 1/250 s) so moving things stay sharp, or none (nil).
    /// It is only applied while the light allows it (`LightPolicy`: never in low light).
    func setMaxExposure(_ seconds: Double?) {
        sessionQueue.async {
            self.wantedCap = seconds
            self.applyCap()
        }
    }

    /// Applies `wantedCap` if the light allows it, else removes any cap. On sessionQueue.
    private func applyCap() {
        let effective = lightPolicy.state.capAllowed ? wantedCap : nil
        guard effective != maxExposureLevel, let device = videoInput?.device else { return }
        guard device.exposureMode == .continuousAutoExposure || device.exposureMode == .autoExpose else {
            Log.warn("Shutter cap skipped: exposure mode \(device.exposureMode.rawValue)")
            return
        }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if let seconds = effective {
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
            maxExposureLevel = effective
            light.setCap(effective)
        } catch {
            Log.error("Shutter cap failed: \(error.localizedDescription)")
        }
    }

    /// Removes a cap from a camera that is being switched away from. On sessionQueue.
    private func clearCap(on device: AVCaptureDevice) {
        guard maxExposureLevel != nil else { return }
        do {
            try device.lockForConfiguration()
            device.activeMaxExposureDuration = .invalid
            device.unlockForConfiguration()
        } catch {
            Log.warn("Couldn't clear the shutter cap: \(error.localizedDescription)")
        }
        maxExposureLevel = nil
        light.setCap(nil)
    }

    // MARK: - Light (low light, cap permission)

    /// Reads the camera's real ISO and shutter time 4 times a second.
    private func startLightMonitor() {
        guard lightTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.25)
        timer.setEventHandler { [weak self] in self?.checkLight() }
        timer.resume()
        lightTimer = timer
    }

    private func checkLight() {
        guard session.isRunning, let device = videoInput?.device else { return }
        let reading = ExposureReading(iso: Double(device.iso),
                                      duration: CMTimeGetSeconds(device.exposureDuration),
                                      maxISO: Double(device.activeFormat.maxISO),
                                      targetOffset: Double(device.exposureTargetOffset),
                                      bias: Double(device.exposureTargetBias))
        guard reading.duration.isFinite, reading.duration > 0 else { return }
        let before = lightPolicy.state
        let state = lightPolicy.update(reading, time: CACurrentMediaTime())
        light.set(reading: reading, state: state)
        if state.dim != before.dim {
            Log.info(String(format: "Light: %@ (ISO %.0f, 1/%.0f s) — %@", state.dim ? "LOW" : "good",
                            reading.iso, 1 / reading.duration,
                            state.dim ? "quality processing, fast capture off" : "fast path back on"))
            if photoOutput.isResponsiveCaptureEnabled, photoOutput.isFastCapturePrioritizationSupported {
                session.beginConfiguration()
                photoOutput.isFastCapturePrioritizationEnabled = !state.dim
                session.commitConfiguration()
            }
            DispatchQueue.main.async { self.lowLight = state.dim }
        }
        if state.capAllowed != before.capAllowed {
            Log.info("Light: motion shutter cap \(state.capAllowed ? "allowed" : "not allowed")")
            applyCap()
        }
    }

    // MARK: - Face exposure

    /// Meters at the face (`devicePoint`, nil = normal metering) and sets the exposure bias
    /// (EV), each only if the camera supports it.
    func setFaceExposure(devicePoint: CGPoint?, bias: Double) {
        sessionQueue.async {
            guard let device = self.videoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let canMeter = device.isExposurePointOfInterestSupported
                    && device.isExposureModeSupported(.continuousAutoExposure)
                if canMeter {
                    if let point = devicePoint {
                        let old = device.exposurePointOfInterest
                        if !self.faceMetering || hypot(old.x - point.x, old.y - point.y) > 0.03 {
                            device.exposurePointOfInterest = point
                            device.exposureMode = .continuousAutoExposure
                            self.faceMetering = true
                        }
                    } else if self.faceMetering {
                        device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5)
                        device.exposureMode = .continuousAutoExposure
                        self.faceMetering = false
                    }
                }
                let target = min(max(Float(bias), device.minExposureTargetBias), device.maxExposureTargetBias)
                if abs(target - self.appliedBias) >= 0.05 || (target == 0 && self.appliedBias != 0) {
                    device.setExposureTargetBias(target, completionHandler: nil)
                    self.appliedBias = target
                }
            } catch {
                Log.error("Face exposure failed: \(error.localizedDescription)")
            }
        }
    }

    /// Upright photo point → the camera's own point-of-interest coordinates (main thread).
    func devicePoint(fromUpright point: CGPoint) -> CGPoint {
        FrameGeometry(rotationAngle: frameContext.snapshot().angle).sensor(fromUpright: point)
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

    /// Display zooms where this camera swaps lenses (empty for a single lens).
    var lensSwitches: [CGFloat] {
        guard let device = videoInput?.device else { return [] }
        let m = Self.zoomMultiplier(device)
        return device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat($0.doubleValue) * m }
    }

    /// The furthest the guide zooms: twice the longest lens (more would look soft), within
    /// what the camera allows.
    var maxGuideZoom: CGFloat {
        let longest = lensSwitches.max() ?? 1
        return max(minDisplayZoom, min(maxDisplayZoom, max(longest * 2, position == .front ? 1.5 : 3)))
    }

    private let guideZoomLock = NSLock()
    private var guideZoomTarget: (zoom: CGFloat, rate: Float)?
    private var guideZoomScheduled = false
    private var lastGuideFactor: CGFloat = 0   // Only touched on sessionQueue.

    /// The guide's zoom (display units): ramps smoothly toward `display` at `rate` doublings per
    /// second. Called often; only the latest request is applied.
    func guideZoom(to display: CGFloat, rate: Float) {
        guideZoomLock.lock()
        guideZoomTarget = (display, rate)
        let schedule = !guideZoomScheduled
        guideZoomScheduled = true
        guideZoomLock.unlock()
        guard schedule else { return }
        sessionQueue.async {
            self.guideZoomLock.lock()
            let request = self.guideZoomTarget
            self.guideZoomScheduled = false
            self.guideZoomLock.unlock()
            guard let request, let device = self.videoInput?.device else { return }
            let factor = self.clampZoomFactor(request.zoom / Self.zoomMultiplier(device), for: device)
            guard self.lastGuideFactor == 0 || abs(factor / self.lastGuideFactor - 1) > 0.004 else { return }
            self.lastGuideFactor = factor
            do {
                try device.lockForConfiguration()
                device.ramp(toVideoZoomFactor: factor, withRate: max(0.5, request.rate))
                device.unlockForConfiguration()
            } catch {
                Log.error("Guide zoom failed: \(error.localizedDescription)")
            }
        }
    }

    /// Sets the zoom in display units (0.5, 1, 2, 4, 8…). `smooth` ramps like a lens tap.
    func setZoom(_ display: CGFloat, smooth: Bool) {
        sessionQueue.async {
            guard let device = self.videoInput?.device else { return }
            let factor = self.clampZoomFactor(display / Self.zoomMultiplier(device), for: device)
            self.lastGuideFactor = 0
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
            if let old = self.videoInput?.device { self.clearCap(on: old) }   // Don't leave a stale cap behind.
            self.lightPolicy.reset()
            self.faceMetering = false
            self.appliedBias = 0
            self.light.set(reading: nil, state: LightPolicy.State())
            DispatchQueue.main.async { self.lowLight = false }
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
                // Your tap sets the exposure: face metering's bias is dropped.
                self.faceMetering = false
                if self.appliedBias != 0 {
                    device.setExposureTargetBias(0, completionHandler: nil)
                    self.appliedBias = 0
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
            // Good light: balanced keeps the shot instant with iOS's normal processing.
            // Low light: quality (more frames fused, slightly slower, far less noise and smear).
            // It must not exceed the output's maximum, or AVFoundation throws.
            let dim = self.lightPolicy.state.dim
            let wanted: AVCapturePhotoOutput.QualityPrioritization = dim ? .quality : .balanced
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
            if let device {
                timing.exposure = ExposureNote(
                    camera: device.position == .front ? "front" : "back",
                    iso: Double(device.iso), duration: CMTimeGetSeconds(device.exposureDuration),
                    bias: Double(device.exposureTargetBias),
                    quality: Self.qualityName(settings.photoQualityPrioritization),
                    fastCapture: self.photoOutput.isFastCapturePrioritizationEnabled,
                    lowLight: dim, cap: self.maxExposureLevel,
                    faceLuma: self.light.faceLuma, faceMetering: self.faceMetering).text
            }

            let id = settings.uniqueID
            let number = self.shotCounter
            let processor = PhotoCaptureProcessor(
                timing: timing,
                hostTime: { [weak self] time in self?.hostSeconds(time) },
                willCapture: { [weak self] in self?.flashShutter() },
                didCapture: { [weak self] in
                    let done = CACurrentMediaTime()
                    DispatchQueue.main.async { self?.onExposureDone?(number, tapTime, done) }
                },
                completion: { [weak self] result in
                    self?.finishCapture(result, fileExtension: useHEVC ? "heic" : "jpg")
                    self?.sessionQueue.async { self?.inFlightCaptures[id] = nil }
                }
            )
            self.inFlightCaptures[id] = processor
            self.photoOutput.capturePhoto(with: settings, delegate: processor)
        }
    }

    private static func qualityName(_ q: AVCapturePhotoOutput.QualityPrioritization) -> String {
        switch q {
        case .speed: return "speed"
        case .balanced: return "balanced"
        case .quality: return "quality"
        @unknown default: return "?"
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
            let lens = frameContext.lens(angle: context.angle)
            frameHandler(sampleBuffer, FrameInfo(rotationAngle: context.angle, isFrontCamera: context.isFront, time: time,
                                                 zoom: lens.zoom, fovX: lens.fovX, fovY: lens.fovY))
            publishZoomIfChanged(lens.zoom)
        }
        publishFrameStatsIfDue()
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        dropsInWindow += 1
        publishFrameStatsIfDue()
    }

    /// Keeps `zoom` (for the zoom label) in step while the guide zooms, ten times a second at most.
    private func publishZoomIfChanged(_ z: CGFloat) {
        let now = CACurrentMediaTime()
        guard abs(z - publishedZoom) > 0.01, now - lastZoomPublish > 0.1 else { return }
        publishedZoom = z
        lastZoomPublish = now
        DispatchQueue.main.async { self.zoom = z }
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
    /// Display zoom (0.5, 1, 2…) when the frame arrived.
    var zoom: CGFloat = 1
    /// Field of view of this frame, radians, upright width and height (0 = unknown).
    var fovX: Double = 0
    var fovY: Double = 0
}

/// Thread-safe latest light reading (written on the session queue) and the subject's face
/// brightness (written on the main thread), for logs and hands-free.
final class LightBox {
    private let lock = NSLock()
    private var _reading: ExposureReading?
    private var _state = LightPolicy.State()
    private var _cap: Double?
    private var _faceLuma: Double?

    func set(reading: ExposureReading?, state: LightPolicy.State) {
        lock.lock(); _reading = reading; _state = state; lock.unlock()
    }
    func setCap(_ cap: Double?) { lock.lock(); _cap = cap; lock.unlock() }
    func setFaceLuma(_ luma: Double?) { lock.lock(); _faceLuma = luma; lock.unlock() }

    var reading: ExposureReading? { lock.lock(); defer { lock.unlock() }; return _reading }
    var state: LightPolicy.State { lock.lock(); defer { lock.unlock() }; return _state }
    var cap: Double? { lock.lock(); defer { lock.unlock() }; return _cap }
    var faceLuma: Double? { lock.lock(); defer { lock.unlock() }; return _faceLuma }
}

/// Thread-safe holder for "how is the phone held" and "which camera", written on the main
/// thread and read on the video queue for every frame.
final class FrameContext {
    private let lock = NSLock()
    private var angle: CGFloat = 90   // Portrait until the rotation coordinator reports.
    private var isFront = false
    private weak var device: AVCaptureDevice?
    private var multiplier: CGFloat = 1
    /// Horizontal field of view of the format at zoom factor 1, degrees (along the sensor's long side).
    private var fovDegrees: Float = 0

    func set(device: AVCaptureDevice?) {
        lock.lock()
        self.device = device
        multiplier = device.map { CameraService.zoomMultiplier($0) } ?? 1
        fovDegrees = device?.activeFormat.videoFieldOfView ?? 0
        lock.unlock()
    }

    /// Display zoom and upright field of view (radians) right now.
    func lens(angle: CGFloat) -> (zoom: CGFloat, fovX: Double, fovY: Double) {
        lock.lock()
        let d = device, m = multiplier, fov = fovDegrees
        lock.unlock()
        guard let d else { return (1, 0, 0) }
        let factor = d.videoZoomFactor
        guard fov > 1 else { return (factor * m, 0, 0) }
        // Long side at this zoom; the short side is 3/4 of it (4:3 frames).
        let long = 2 * atan(tan(Double(fov) * .pi / 360) / Double(factor))
        let short = 2 * atan(tan(long / 2) * 0.75)
        let portrait = Int((angle / 90).rounded()) % 2 != 0
        return (factor * m, portrait ? short : long, portrait ? long : short)
    }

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
