import Combine
import QuartzCore
import SwiftUI

/// Runs Auto: frames in → steady subjects → "is one subject clear?" → "take it now?".
/// Also asks for faster shutter speeds when things move, and slows down when the phone is hot.
///
/// Owns only decisions; the camera, analyzer and frame memory are passed in.
/// Everything on the main thread.
@MainActor
final class AutoController: ObservableObject {
    @Published private(set) var state: AutoSubjectState = .none
    @Published private(set) var paused = false
    @Published private(set) var tooHot = false
    /// Brief highlight of the frame when Auto takes a photo.
    @Published private(set) var justCaptured = false
    /// Live numbers for the debug screen (updated twice a second).
    @Published private(set) var debugLines: [String] = []

    /// Auto mode selected (vs Guide). In Guide, nothing is shown and nothing auto-captures.
    private(set) var isAutoMode = true
    /// Auto takes a photo: the screen calls the camera exactly like the shutter does.
    var onAutoCapture: (() -> Void)?

    let analyzer = FrameAnalyzer()
    let motion = MotionService()
    private(set) lazy var frameMemory = FrameMemory(region: analyzer.subjectRegion)
    private weak var camera: CameraService?

    private var stabilizer = SubjectStabilizer()
    private var picker = SubjectPicker()
    private var decider = AutoCaptureDecider()
    private var shutterPolicy = MotionShutterPolicy()
    private var running = false
    private var lastReason: AutoCaptureDecider.Reason = .noClearSubject
    private var lastFingerprint: UInt64 = 0
    private var lastStateKey = ""
    private var autoCaptures = 0
    private var analysisMs = 0.0
    private var lastDebugUpdate = 0.0
    private var lastObservation = FrameObservation(time: 0, candidates: [], landscapeScore: 0)
    private var thermalObserver: NSObjectProtocol?

    init() {
        analyzer.onObservation = { [weak self] observation, ms in
            // The analyzer always calls back on the main thread.
            MainActor.assumeIsolated { self?.handle(observation, ms: ms) }
        }
    }

    // MARK: Start / stop

    /// Connects to the camera and starts analysing (M2 on).
    func start(camera: CameraService, autoMode: Bool) {
        self.camera = camera
        isAutoMode = autoMode
        running = true
        motion.start()
        let analyzer = analyzer, memory = frameMemory
        camera.frameHandler = { sampleBuffer, info in
            analyzer.consider(sampleBuffer, info: info)
            memory.consider(sampleBuffer, info: info)
        }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.applyThermalState() }
            }
        }
        applyThermalState()
        applyMode()
        Log.info("Auto features on (\(autoMode ? "Auto" : "Guide") mode)")
    }

    /// Disconnects everything (M2 off, or app in background). The camera behaves like M1.
    func stop() {
        guard running else { return }
        running = false
        camera?.frameHandler = nil
        camera?.setMaxExposure(nil)
        analyzer.setRate(0)
        frameMemory.setEnabled(false)
        motion.stop()
        resetDecisions()
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        Log.info("Auto features off")
    }

    func setAutoMode(_ on: Bool) {
        guard on != isAutoMode else { return }
        isAutoMode = on
        Log.info("Mode: \(on ? "Auto" : "Guide")")
        applyMode()
    }

    func togglePause() {
        paused.toggle()
        Log.info(paused ? "Auto paused" : "Auto resumed")
    }

    // MARK: Choosing among several subjects

    /// You tapped the viewfinder while choices are shown. Returns true if you hit one.
    func choose(atUpright point: CGPoint) -> Bool {
        guard case .unclear(let choices) = state else { return false }
        let hits = choices.filter { !$0.isScene && $0.box.contains(point) }
        guard let pick = hits.min(by: { $0.box.area < $1.box.area }) else { return false }
        picker.choose(pick)
        state = picker.state
        Log.info("Auto: you picked a subject")
        return true
    }

    /// You tapped "Whole scene".
    func chooseScene() {
        guard case .unclear(let choices) = state, let scene = choices.first(where: \.isScene) else { return }
        picker.choose(scene)
        state = picker.state
        Log.info("Auto: you picked the whole scene")
    }

    /// Every manual photo counts for the wait and duplicate checks, so Auto doesn't repeat it.
    func recordManualCapture(time: Double) {
        decider.recordCapture(time: time, fingerprint: lastFingerprint)
    }

    // MARK: Frames

    private func handle(_ observation: FrameObservation, ms: Double) {
        guard running else { return }
        analysisMs += (ms - analysisMs) * 0.2
        lastObservation = observation
        lastFingerprint = observation.fingerprint
        let snapshot = motion.snapshot

        let stable = stabilizer.update(observation)
        let decided = picker.update(stable, time: observation.time)
        let shown: AutoSubjectState = isAutoMode ? decided : .none
        if shown != state { state = shown }
        analyzer.subjectRegion.box = decided.clearSubject.flatMap { $0.isScene ? nil : $0.box }

        if shown.key != lastStateKey {
            lastStateKey = shown.key
            Log.info("Auto subject: \(describe(shown))")
        }

        // Faster shutter when things move (both modes).
        let subjectSpeed = stable.map(\.speed).max() ?? 0
        let motionLevel = max(snapshot.rotationRate, subjectSpeed * 2, observation.frameChange * 4)
        let before = shutterPolicy.level
        let level = shutterPolicy.update(motion: motionLevel, brightness: observation.brightness)
        if level != before { camera?.setMaxExposure(level.maxExposure) }

        // Auto capture.
        if isAutoMode {
            let composition = decided.clearSubject.map {
                Composition.score($0, levelErrorDegrees: snapshot.isAvailable ? snapshot.levelError : nil)
            } ?? 0
            let decision = decider.evaluate(.init(
                time: observation.time, state: decided, rotationRate: snapshot.rotationRate,
                sharpness: observation.subjectSharpness, composition: composition,
                fingerprint: observation.fingerprint, paused: paused || tooHot))
            switch decision {
            case .capture:
                autoCaptures += 1
                lastReason = .holding
                Log.info("Auto capture #\(autoCaptures): \(describe(decided))")
                onAutoCapture?()
                justCaptured = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.justCaptured = false }
            case .wait(let reason):
                lastReason = reason
            }
        }
        updateDebug(observation: observation, snapshot: snapshot, level: level)
    }

    // MARK: Helpers

    private func applyMode() {
        // Guide (until M3): no subject analysis, only the cheap motion measurements.
        analyzer.setVisionEnabled(isAutoMode)
        resetDecisions()
    }

    private func applyThermalState() {
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let rate = running ? ThermalPolicy.analysisRate(thermalState: thermal) : 0
        analyzer.setRate(rate)
        frameMemory.setEnabled(running && ThermalPolicy.frameMemoryAllowed(thermalState: thermal))
        let hot = !ThermalPolicy.autoAllowed(thermalState: thermal)
        if hot != tooHot { tooHot = hot }
        Log.info("Heat level \(thermal): analysis \(Int(rate))/s, frame memory \(ThermalPolicy.frameMemoryAllowed(thermalState: thermal) ? "on" : "off")\(hot ? ", Auto paused" : "")")
    }

    private func resetDecisions() {
        stabilizer.reset()
        picker.reset()
        analyzer.subjectRegion.box = nil
        state = .none
        lastStateKey = ""
    }

    private func describe(_ state: AutoSubjectState) -> String {
        func name(_ s: StableSubject) -> String { s.isScene ? "whole scene" : "\(s.kind)" }
        switch state {
        case .none: return "none"
        case .clear(let s): return "clear (\(name(s)))"
        case .unclear(let list): return "unclear (" + list.map(name).joined(separator: ", ") + ")"
        }
    }

    private func updateDebug(observation: FrameObservation, snapshot: MotionService.Snapshot, level: MotionShutterPolicy.Level) {
        let now = CACurrentMediaTime()
        guard now - lastDebugUpdate > 0.5 else { return }
        lastDebugUpdate = now
        debugLines = [
            "Mode: \(isAutoMode ? "Auto" : "Guide")\(paused ? " (paused)" : "")\(tooHot ? " (too hot)" : "")",
            "Subject: \(describe(state))",
            "Waiting for: \(lastReason.rawValue)",
            String(format: "Analysis: %.0f ms, %d raw results, landscape %.2f", analysisMs,
                   observation.candidates.count, observation.landscapeScore),
            String(format: "Sharpness %.0f · turning %.2f rad/s · level off %.1f°", observation.subjectSharpness,
                   snapshot.rotationRate, snapshot.levelError),
            String(format: "Brightness %.2f · picture change %.2f/s · shutter %@", observation.brightness,
                   observation.frameChange, level.rawValue),
            "Frame memory: \(frameMemory.count) frames · Auto photos this session: \(autoCaptures)"
        ]
    }
}
