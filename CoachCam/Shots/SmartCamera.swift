import Combine
import QuartzCore
import SwiftUI

/// Release 1's one smart camera: frames in → steady subjects → shots (one best + up to 2
/// alternatives) → with hands-free on, "take it now?".
///
/// Also asks for faster shutter speeds when things move, and slows down when the phone is hot.
/// Everything here runs on the main thread; heavy work is in `FrameAnalyzer`.
@MainActor
final class SmartCamera: ObservableObject {
    /// The shots on offer (first = best). Empty = no frame; the shutter saves the full photo.
    @Published private(set) var shots: [Shot] = []
    @Published private(set) var currentIndex = 0
    /// You tapped a subject: it stays selected as you move.
    @Published private(set) var isPinned = false
    /// 0–1: how full the outline is (hands-free only).
    @Published private(set) var meter = 0.0
    /// One short hint after 2 s of trying ("Hold still", "Step back", "Move closer").
    @Published private(set) var hint: String?
    @Published private(set) var tooHot = false
    /// Brief highlight of the frame when hands-free takes a photo.
    @Published private(set) var justCaptured = false
    /// Live numbers for the debug screen (twice a second).
    @Published private(set) var debugLines: [String] = []

    var current: Shot? { shots.indices.contains(currentIndex) ? shots[currentIndex] : shots.first }

    /// Hands-free: shoots by itself. Set by the screen from the remembered setting.
    var handsFree = false {
        didSet {
            guard handsFree != oldValue else { return }
            decider.reset()
            meter = 0
            hint = nil
            shotLog.add("Hands-free \(handsFree ? "ON" : "off")")
        }
    }
    /// Why hands-free is paused although it's on (Settings or the photo open, app in the
    /// background…). nil = not paused. Set by the screen.
    var pausedBecause: String? {
        didSet {
            guard pausedBecause != oldValue else { return }
            decider.reset()
            meter = 0
            if handsFree { shotLog.add(pausedBecause.map { "Hands-free paused: \($0)" } ?? "Hands-free resumed") }
        }
    }
    /// Hands-free takes a photo: the screen calls the camera exactly like the shutter does.
    var onAutoCapture: ((Shot) -> Void)?

    let analyzer = FrameAnalyzer()
    let motion = MotionService()
    private weak var camera: CameraService?
    private let shotLog = ShotLog.shared

    private var stabilizer = SubjectStabilizer()
    private var planner = ShotPlanner()
    private var decider = CaptureDecider()
    private var shutterPolicy = MotionShutterPolicy()
    private var faceExposure = FaceExposurePolicy()
    private var lastFaceOutput: FaceExposurePolicy.Output?
    /// Picture fingerprint when you tapped to set exposure (a big scene change hands it back).
    private var tapFingerprint: UInt64?
    private var running = false
    private var lastSubjects: [StableSubject] = []
    private var lastFingerprint: UInt64 = 0
    private var lastShotsKey = ""
    private var lastResult: CaptureDecider.Result?
    private var lastWaitLog = 0.0
    private var lastNoShotLog = 0.0
    private var autoCaptures = 0
    private var analysisMs = 0.0
    private var lastDebugUpdate = 0.0
    private var thermalObserver: NSObjectProtocol?

    init() {
        analyzer.onObservation = { [weak self] observation, ms in
            // The analyzer always calls back on the main thread.
            MainActor.assumeIsolated { self?.handle(observation, ms: ms) }
        }
    }

    // MARK: Start / stop

    func start(camera: CameraService) {
        guard !running else { return }
        self.camera = camera
        running = true
        motion.start()
        let analyzer = analyzer
        camera.frameHandler = { sampleBuffer, info in analyzer.consider(sampleBuffer, info: info) }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.applyThermalState() }
            }
        }
        applyThermalState()
        shotLog.add("Smart camera started (hands-free \(handsFree ? "on" : "off"))")
    }

    /// Stops everything (smart camera switched off, or app in the background).
    func stop() {
        guard running else { return }
        running = false
        camera?.frameHandler = nil
        camera?.setMaxExposure(nil)
        releaseFaceExposure(reason: nil)
        analyzer.setRate(0)
        motion.stop()
        resetDecisions()
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        shotLog.add("Smart camera stopped")
    }

    // MARK: Your input

    /// Swipe or dot.
    func show(index: Int) {
        planner.choose(index: index)
        publishShots()
        decider.reset()
        shotLog.add("You chose shot \(currentIndex + 1) of \(shots.count) (\(describe(current)))")
    }

    /// Tap on the viewfinder. Returns true if it selected a subject; false = empty space
    /// (any selection is released, and the screen focuses there).
    func tap(atUpright point: CGPoint, time: Double) -> Bool {
        if planner.pin(at: point, among: lastSubjects, time: time) {
            publishShots()
            decider.reset()
            shotLog.add("You tapped a subject: selected (\(describe(current)))")
            return true
        }
        if planner.isPinned {
            planner.release()
            planner.update(lastSubjects, time: time)
            publishShots()
            shotLog.add("You tapped empty space: selection released")
        }
        return false
    }

    /// You tapped empty space: the camera focuses and exposes there, and your exposure wins
    /// over face metering until you flip the camera, leave the app, or the scene changes.
    func userSetExposure() {
        faceExposure.userTapped()
        tapFingerprint = lastFingerprint
        lastFaceOutput = nil
        shotLog.add("You set the exposure by tapping: face metering off until the scene changes")
    }

    /// Camera flipped or app left: face metering starts fresh.
    func cameraChanged() {
        releaseFaceExposure(reason: "camera changed")
    }

    private func releaseFaceExposure(reason: String?) {
        let wasOwned = faceExposure.userOwnsExposure
        faceExposure.release()
        tapFingerprint = nil
        lastFaceOutput = nil
        camera?.setFaceExposure(devicePoint: nil, bias: 0)
        if let reason, wasOwned { shotLog.add("Face metering back on (\(reason))") }
    }

    /// Every photo counts for the repeat rule, so hands-free doesn't copy what you just took.
    func recordCapture(time: Double, manual: Bool) {
        let shot = current
        decider.recordCapture(time: time, shotID: shot?.id, focus: shot?.focus ?? .zero, fingerprint: lastFingerprint)
        meter = 0
        hint = nil
        if manual {
            shotLog.add("MANUAL shot · \(shot.map { "framed: \(describe($0))" } ?? "full photo (no frame)")\(scoreText())")
        }
    }

    // MARK: Frames

    private func handle(_ observation: FrameObservation, ms: Double) {
        guard running else { return }
        analysisMs += (ms - analysisMs) * 0.2
        lastFingerprint = observation.fingerprint
        let snapshot = motion.snapshot

        let stable = stabilizer.update(observation)
        lastSubjects = stable
        planner.update(stable, time: observation.time)
        publishShots()
        let shot = current
        analyzer.subjectRegion.box = shot.flatMap { $0.isScene ? nil : $0.main.box }

        // Faster shutter when things move.
        let subjectSpeed = stable.map(\.speed).max() ?? 0
        let motionLevel = max(snapshot.rotationRate, subjectSpeed * 0.5, observation.frameChange * 4)
        let before = shutterPolicy.level
        let level = shutterPolicy.update(motion: motionLevel)
        if level != before { camera?.setMaxExposure(level.maxExposure) }   // Applied only in good light.

        // Face exposure: meter for the subject's face and brighten it within limits.
        let light = camera?.light.state ?? LightPolicy.State()
        let reading = camera?.light.reading
        if let tap = tapFingerprint, ImageMetrics.distance(tap, observation.fingerprint) > 20 {
            releaseFaceExposure(reason: "scene changed")
        }
        let face = Self.subjectFace(shot, faces: observation.faces)
        camera?.light.setFaceLuma(face?.luma)
        let faceOut = faceExposure.update(faceLuma: face?.luma, faceCenter: face.map { CGPoint(x: $0.box.midX, y: $0.box.midY) },
                                          time: observation.time, dim: light.dim)
        applyFaceExposure(faceOut)

        // Hands-free.
        let input = CaptureDecider.Inputs.make(
            shot: shot, time: observation.time, rotationRate: snapshot.rotationRate,
            sharpness: observation.subjectSharpness, fingerprint: observation.fingerprint,
            paused: !handsFree || tooHot || pausedBecause != nil,
            faceTooDark: faceOut.faceTooDark, exposureDuration: reading?.duration ?? 0,
            exposureSettling: faceOut.settling)
        let result = decider.evaluate(input)
        lastResult = result
        if abs(result.meter - meter) > 0.01 || (result.meter == 0 && meter != 0) { meter = result.meter }

        switch result.decision {
        case .capture:
            autoCaptures += 1
            hint = nil
            if let shot {
                shotLog.add(String(format: "HANDS-FREE SHOT #%d after %.1f s · shot %@ · %@ · %@ · %@", autoCaptures,
                                   result.waiting, shot.id, result.repeatNumber == 0 ? "new scene" : "repeat \(result.repeatNumber)",
                                   describe(shot), terms(result.terms)))
                onAutoCapture?(shot)
            }
            justCaptured = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.justCaptured = false }
        case .wait(let reason):
            updateHint(reason: reason, result: result, shot: shot, faceTooDark: faceOut.faceTooDark)
            logWaiting(reason: reason, result: result, observation: observation)
        }
        updateDebug(observation: observation, snapshot: snapshot, level: level)
    }

    private func publishShots() {
        let newShots = planner.shots
        if newShots != shots { shots = newShots }
        if planner.currentIndex != currentIndex { currentIndex = planner.currentIndex }
        if planner.isPinned != isPinned { isPinned = planner.isPinned }
        let key = newShots.map(\.id).joined(separator: "|")
        if key != lastShotsKey {
            lastShotsKey = key
            shotLog.add(newShots.isEmpty ? "No subject: shutter saves the full photo"
                        : "Shots: " + newShots.enumerated().map { "\($0.offset + 1)) \(describe($0.element))" }.joined(separator: "  "))
        }
    }

    private func updateHint(reason: CaptureDecider.Reason, result: CaptureDecider.Result, shot: Shot?,
                            faceTooDark: Bool) {
        var text: String?
        if faceTooDark {
            // The one light hint, hands-free or not (the shutter still works).
            text = "Find more light"
        } else if handsFree, let shot, result.waiting > 2 {
            switch reason {
            case .phoneFast, .blurry, .wouldSmear: text = "Hold still"
            case .filling:
                if result.terms.framing < 1 { text = "Step back" }
                else if shot.tooSmall { text = "Move closer" }
                else if result.terms.score < 0.7 { text = "Hold still" }
            default: break
            }
        }
        if text != hint { hint = text }
    }

    /// Once a second while hands-free is trying (and whenever the reason changes).
    private func logWaiting(reason: CaptureDecider.Reason, result: CaptureDecider.Result, observation: FrameObservation) {
        guard handsFree else { return }
        let now = observation.time
        if reason == .noShot {
            guard now - lastNoShotLog >= 2 else { return }
            lastNoShotLog = now
            let kinds = Dictionary(grouping: observation.candidates, by: \.kind).map { "\($0.value.count) \($0.key)" }
            shotLog.add(String(format: "waiting: no subject (raw this frame: %@; landscape %.2f)",
                               kinds.isEmpty ? "nothing" : kinds.joined(separator: ", "), observation.landscapeScore))
            return
        }
        guard now - lastWaitLog >= 1 else { return }
        lastWaitLog = now
        let why: String
        switch reason {
        case .filling: why = "held back by: \(result.terms.score >= 0.7 ? "nothing (filling)" : result.terms.weakest)"
        case .paused: why = "paused: " + (tooHot ? "phone is hot" : pausedBecause ?? "hands-free off")
        default: why = "blocked: \(reason.rawValue)"
        }
        shotLog.add(String(format: "waiting %.1f s · outline %.0f%% · %@ · %@", result.waiting, result.meter * 100,
                           terms(result.terms), why))
    }

    // MARK: Helpers

    private func applyThermalState() {
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let rate = running ? ThermalPolicy.analysisRate(thermalState: thermal) : 0
        analyzer.setRate(rate)
        let hot = !ThermalPolicy.autoAllowed(thermalState: thermal)
        if hot != tooHot { tooHot = hot }
        shotLog.add("Heat level \(thermal): analysis \(Int(rate))/s\(hot ? ", hands-free paused (phone is hot)" : "")")
    }

    private func resetDecisions() {
        stabilizer.reset()
        planner.reset()
        decider.reset()
        analyzer.subjectRegion.box = nil
        lastSubjects = []
        shots = []
        currentIndex = 0
        isPinned = false
        meter = 0
        hint = nil
        lastShotsKey = ""
    }

    private func describe(_ shot: Shot?) -> String {
        guard let shot else { return "none" }
        let what = shot.isScene ? "whole scene" : shot.subjects.map { "\($0.kind)" }.joined(separator: "+")
        guard let f = shot.frame else { return "\(what), full photo" }
        return String(format: "%@, frame %.0f%% of photo%@", what, Double(f.width * f.height) * 100,
                      shot.tooSmall ? ", too small" : "")
    }

    private func terms(_ t: CaptureDecider.Terms) -> String {
        String(format: "score %.2f (phone %.2f, sharp %.2f [%.0f%% of best], still %.2f, framing %.1f, eyes %.1f)",
               t.score, t.phone, t.sharp, t.sharpRatio * 100, t.still, t.framing, t.eyes)
    }

    /// The face that belongs to the current shot's person (largest one inside a person box).
    nonisolated static func subjectFace(_ shot: Shot?, faces: [FaceSample]) -> FaceSample? {
        guard let shot, !shot.isScene else { return nil }
        let people = shot.subjects.filter { $0.kind == .person }.map { $0.box.insetBy(dx: -0.03, dy: -0.03) }
        guard !people.isEmpty else { return nil }
        return faces
            .filter { face in people.contains { $0.contains(CGPoint(x: face.box.midX, y: face.box.midY)) } }
            .max { $0.box.area < $1.box.area }
    }

    /// Sends face metering to the camera only when it really changed, and logs it.
    private func applyFaceExposure(_ out: FaceExposurePolicy.Output) {
        let last = lastFaceOutput
        let pointMoved: Bool = {
            switch (last?.meterPoint, out.meterPoint) {
            case (nil, nil): return false
            case let (a?, b?): return hypot(a.x - b.x, a.y - b.y) > 0.03
            default: return true
            }
        }()
        let biasChanged = abs((last?.bias ?? 0) - out.bias) >= 0.05 || (last == nil && out.bias != 0)
        guard pointMoved || biasChanged || last == nil else {
            if out.faceTooDark != last?.faceTooDark { lastFaceOutput = out; logFaceDark(out) }
            return
        }
        if (last?.meterPoint == nil) != (out.meterPoint == nil) {
            shotLog.add(out.meterPoint == nil ? "Face gone: normal metering" : "Metering for the face")
        }
        if let camera {
            camera.setFaceExposure(devicePoint: out.meterPoint.map { camera.devicePoint(fromUpright: $0) }, bias: out.bias)
        }
        if out.faceTooDark != last?.faceTooDark { logFaceDark(out) }
        lastFaceOutput = out
    }

    private func logFaceDark(_ out: FaceExposurePolicy.Output) {
        if out.faceTooDark {
            shotLog.add(String(format: "Face too dark even at %+.1f EV: hands-free waits (\"Find more light\")", out.bias))
        } else if lastFaceOutput?.faceTooDark == true {
            shotLog.add("Face bright enough again")
        }
    }

    private func scoreText() -> String {
        guard let r = lastResult, current != nil else { return "" }
        return " · " + terms(r.terms)
    }

    private func lightLine() -> String {
        guard let camera, let r = camera.light.reading else { return "Light: no reading yet" }
        let state = camera.light.state
        return String(format: "Light %@ · ISO %.0f · 1/%.0f s · need %.1f · cap %@ · bias %+.1f · face %@",
                      state.dim ? "LOW" : "good", r.iso, 1 / max(r.duration, 0.0001), r.lightNeed,
                      state.capAllowed ? "allowed" : "not allowed", faceExposure.bias,
                      camera.light.faceLuma.map { String(format: "%.2f", $0) } ?? "-")
    }

    private func updateDebug(observation: FrameObservation, snapshot: MotionService.Snapshot, level: MotionShutterPolicy.Level) {
        let now = CACurrentMediaTime()
        guard now - lastDebugUpdate > 0.5 else { return }
        lastDebugUpdate = now
        let r = lastResult
        debugLines = [
            "Hands-free: \(handsFree ? "on" : "off")\(tooHot ? " (paused: hot)" : "")",
            "Shot \(shots.isEmpty ? 0 : currentIndex + 1)/\(shots.count): \(describe(current))\(isPinned ? " · selected" : "")",
            "Decision: \(r.map { "\($0.decision)" } ?? "-") · outline \(Int((r?.meter ?? 0) * 100))%",
            r.map { terms($0.terms) } ?? "",
            String(format: "Analysis %.0f ms · %d raw · landscape %.2f", analysisMs,
                   observation.candidates.count, observation.landscapeScore),
            String(format: "Turning %.2f rad/s · brightness %.2f · change %.2f/s · shutter %@", snapshot.rotationRate,
                   observation.brightness, observation.frameChange, level.rawValue),
            lightLine(),
            "Hands-free photos this session: \(autoCaptures)"
        ]
    }
}
