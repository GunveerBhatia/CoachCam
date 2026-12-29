import Combine
import QuartzCore
import SwiftUI

/// Find the shot.
///
/// **Looking:** hold the phone still; it scores many lens-sized frames (exactly what 1×, 2×,
/// 4×, 8× would see) and shows the best one plus dots for up to 3 others (`ShotFinder`).
/// **Aiming:** tap a dot (or anywhere, to make your own). A centre mark and a thin dotted line
/// lead to the target; when you're close it zooms once, smoothly, to that lens; lined up, the
/// corner marks show, one click, one haptic, "Ready" (`AimGuide`). The target is a place plus
/// a lens, held by the gyro and image matching (`PlaceTracker`), never by an object tracker.
///
/// Manual never shoots by itself. The shutter always works and saves what fills the screen.
/// Everything here runs on the main thread; frame work is on the analyzer's and tracker's
/// queues.
@MainActor
final class FindCamera: ObservableObject {
    enum Stage: String { case looking, options, aiming }

    /// What the overlay draws, in the current view (0–1).
    struct Aim: Equatable {
        var target: CGRect
        var goal: CGPoint
        var offScreen: Bool
        var ready: Bool
        var phase: AimGuide.Phase
        var cue: AimGuide.Cue
    }

    @Published private(set) var stage: Stage = .looking
    /// Best first. Their rects follow the scene while you move.
    @Published private(set) var options: [ShotOption] = []
    @Published private(set) var aim: Aim?
    /// The chosen shot (while aiming).
    @Published private(set) var target: ShotOption?
    /// A short name for the best frame or the target, from the on-device model (nil without it).
    @Published private(set) var label: String?
    /// The tip line under the camera.
    @Published private(set) var tip = "Hold still…"
    /// Counts Ready moments (for the corner-mark animation).
    @Published private(set) var readyCount = 0
    @Published private(set) var debugLines: [String] = []

    /// Auto (one press takes a set) or Manual (you press for each photo; never shoots by itself).
    var autoMode = true {
        didSet {
            guard autoMode != oldValue else { return }
            if sweep != nil { finishSweep(reason: "switched to Manual") }
            shotLog.add(autoMode ? "Mode: Auto" : "Mode: Manual")
            showTip()
        }
    }
    /// Auto set running: how many taken so far, and how many it plans.
    @Published private(set) var setProgress = 0
    @Published private(set) var setRunning = false
    /// Auto takes a photo: the screen calls the camera exactly like the shutter does. The
    /// argument is how good the shot was judged (to pick the best of the set).
    var onAutoCapture: ((Double) -> Void)?
    /// The Auto set ended (all taken, or stopped).
    var onSetEnded: (() -> Void)?

    enum ShutterAction { case photo, startedSet, stoppedSet }

    private struct Sweep {
        var number: Int
        var plan: [ShotOption]
        var index = 0
        var taken = 0
        var rects: [Int: CGRect] = [:]
        var targetStart = 0.0
        var pausedUntil = 0.0
        var wordsUntil = 0.0
        var trigger = AutoSweep.Trigger()
    }
    private var sweep: Sweep?
    private var sweepCount = 0
    /// Give up on one shot of the set after this long without lining up.
    static let sweepShotTimeout = 8.0

    /// Coaching on (Options drawer): the model's tips and the guide's words. Off = short words only.
    var coaching = true
    /// Sounds on (Options drawer). The haptic always plays.
    var sounds = true

    let analyzer = FrameAnalyzer()
    let motion = MotionService()
    let places: PlaceTracker
    /// A colour picture of the view for the on-device model (only when asked).
    let snapshot = FrameSnapshot()
    private(set) var picker: ShotPicker
    private weak var camera: CameraService?
    private let shotLog = ShotLog.shared

    private var stabilizer = SubjectStabilizer()
    private var board = OptionBoard()
    private var guide: AimGuide?
    private var times = FindTimes()
    private var shutterPolicy = MotionShutterPolicy()
    private var faceExposure = FaceExposurePolicy()
    private var lastFaceOutput: FaceExposurePolicy.Output?
    private var tapFingerprint: UInt64?
    private var running = false
    private var lastSubjects: [StableSubject] = []
    private var lastFaces: [FaceSample] = []
    private var lastSceneLabels: [String] = []
    private var lastFingerprint: UInt64 = 0
    private var steadySince: Double?
    private var lastScoring = 0.0
    private var pickerAsked: [Int] = []
    private var pickerStarted = 0.0
    /// When the still moment the model was asked in began (its pick counts only within it).
    private var pickerStill: Double?
    private var aimStartTurn: (x: Double, y: Double)?
    private var lastHolds: [Int: HeldPlace.Hold] = [:]
    private var lastScores: [Int: Double] = [:]
    private var trackerMs = 0.0
    private var analysisMs = 0.0
    private var gyroGain = (x: 1.0, y: 1.0)
    private var lastDebug = 0.0
    private var thermalObserver: NSObjectProtocol?
    private var noOptionsSince: Double?

    /// Steady: turning slower than this (rad/s)…
    static let steadyRate = 0.25
    /// …for this long, before it looks.
    static let steadyFor = 0.35

    init(picker: ShotPicker? = nil) {
        places = PlaceTracker(motion: motion)
        let onDevice = OnDeviceShotPicker()
        self.picker = picker ?? (onDevice.isAvailable ? onDevice : RuleShotPicker())
        analyzer.onObservation = { [weak self] observation, ms in
            MainActor.assumeIsolated { self?.handle(observation, ms: ms) }
        }
        places.onUpdate = { [weak self] update in
            MainActor.assumeIsolated { self?.handle(update) }
        }
    }

    // MARK: - Start / stop

    func start(camera: CameraService) {
        guard !running else { return }
        self.camera = camera
        running = true
        motion.start()
        let analyzer = analyzer, places = places, snapshot = snapshot
        camera.frameHandler = { sampleBuffer, info in
            analyzer.consider(sampleBuffer, info: info)
            places.consider(sampleBuffer, info: info)
            snapshot.consider(sampleBuffer, info: info)
        }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.applyThermalState() }
            }
        }
        applyThermalState()
        goWide(smooth: false)
        let note = (picker as? OnDeviceShotPicker)?.availabilityNote ?? OnDeviceShotPicker().availabilityNote
        shotLog.add("Find the shot started · labels: \(picker.name) (on-device model \(note))")
        showTip()
    }

    func stop() {
        guard running else { return }
        if sweep != nil { finishSweep(reason: "camera stopped") }
        if target != nil { endAim(reason: "camera stopped", zoomOut: false) }
        running = false
        camera?.frameHandler = nil
        camera?.setMaxExposure(nil)
        releaseFaceExposure(reason: nil)
        analyzer.setRate(0)
        places.clear()
        motion.stop()
        board.clear()
        options = []
        stabilizer = SubjectStabilizer()
        steadySince = nil
        stage = .looking
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        shotLog.add("Find the shot stopped · \(times.summary)")
    }

    /// The camera switched (front/back): start looking again.
    func cameraChanged() {
        if target != nil { endAim(reason: "camera switched", zoomOut: false) }
        stabilizer = SubjectStabilizer()
        board.clear()
        options = []
        places.clear()
        stage = .looking
        showTip()
    }

    /// The widest view, so the lens boxes fit on screen.
    private func goWide(smooth: Bool) {
        guard let camera else { return }
        let wide = max(camera.minDisplayZoom, 0.5)
        camera.setZoom(wide, smooth: smooth)
    }

    // MARK: - Your taps

    /// Tap on the camera view. Returns true if it chose a shot.
    @discardableResult
    func tap(atUpright p: CGPoint, time: Double) -> Bool {
        guard sweep == nil else { return false }   // Auto set running: the shutter stops it.
        // A dot or a frame on offer.
        if let hit = optionHit(p) {
            startAim(hit, how: hit.id == options.first?.id ? "tapped the frame" : "tapped a dot", time: time)
            return true
        }
        // Your own: what you tapped, at the right lens.
        guard let own = ownShot(at: p) else { return false }
        startAim(own, how: "tapped your own", time: time)
        return true
    }

    /// The option under a tap: a dot (generous, 7% of the view), or the best frame.
    private func optionHit(_ p: CGPoint) -> ShotOption? {
        let others = options.dropFirst()
        if let dot = others.min(by: { hypot($0.rect.midX - p.x, $0.rect.midY - p.y) < hypot($1.rect.midX - p.x, $1.rect.midY - p.y) }),
           hypot(dot.rect.midX - p.x, dot.rect.midY - p.y) < 0.07 {
            return dot
        }
        if target == nil, let best = options.first, best.rect.insetBy(dx: -0.01, dy: -0.01).contains(p) { return best }
        return nil
    }

    /// Your own shot at a tapped point: the best frame of the thing you tapped, or a frame
    /// centred on the tap at the next lens up.
    func ownShot(at p: CGPoint) -> ShotOption? {
        guard let camera else { return nil }
        let zoom = camera.zoom
        let lenses = lensChoices(camera)
        let input = ShotFinder.Input(subjects: lastSubjects, image: places.latestImage?.image, zoom: zoom,
                                     lenses: lenses, faces: lastFaces.map(\.box))
        if let s = lastSubjects.filter({ !$0.isScene && $0.box.contains(p) }).min(by: { $0.box.area < $1.box.area }) {
            let best = ShotFinder.candidates(input).filter { $0.subjectID == s.id }.max { $0.score < $1.score }
            if let best { return best }
        }
        let lens = lenses.first(where: { $0 >= zoom * 1.9 }) ?? lenses.last ?? zoom
        let side = min(1, zoom / lens)
        let rect = CGRect(x: min(max(p.x - side / 2, -side * 0.3), 1 - side * 0.7),
                          y: min(max(p.y - side / 2, -side * 0.3), 1 - side * 0.7), width: side, height: side)
        return ShotOption(kind: .subject, rect: rect, lens: lens, score: 0, notes: "your own")
    }

    /// Back to looking (the X).
    func cancelAim() {
        if sweep != nil { finishSweep(reason: "you went back"); return }
        guard target != nil else { return }
        endAim(reason: "you went back", zoomOut: true)
    }

    /// Your exposure wins over face metering until the scene changes.
    func userSetExposure() {
        faceExposure.userTapped()
        tapFingerprint = lastFingerprint
        lastFaceOutput = nil
        shotLog.add("You set the exposure by tapping: face metering off until the scene changes")
    }

    /// The shutter was pressed (button, volume, Camera Control). Logs the time only.
    func recordShot(time: Double) {
        if let t = times.current, t.shot == nil {
            times.shot(at: time)
            shotLog.add(String(format: "SHOT · %.1f s after picking · %@", time - t.picked, aim?.ready == true ? "Ready" : "not lined up yet"))
        } else {
            shotLog.add("SHOT · \(target == nil ? "whole view, nothing picked" : "again")")
        }
    }

    // MARK: - Auto

    /// The shutter was pressed. Auto with shots on offer: starts (or stops) the set.
    /// Otherwise: a photo, right now (the caller takes it).
    func shutterPressed(time: Double) -> ShutterAction {
        if sweep != nil {
            finishSweep(reason: "you pressed stop")
            return .stoppedSet
        }
        if autoMode, target == nil, running, !AutoSweep.plan(options).isEmpty {
            startSweep(time: time)
            return .startedSet
        }
        return .photo
    }

    private func startSweep(time: Double) {
        let plan = AutoSweep.plan(options)
        guard !plan.isEmpty else { return }
        sweepCount += 1
        var s = Sweep(number: sweepCount, plan: plan)
        for o in plan { s.rects[o.id] = o.rect }
        sweep = s
        setRunning = true
        setProgress = 0
        shotLog.add("AUTO SET #\(sweepCount): \(plan.map { "\($0.kind.rawValue) \(lensText($0.lens))" }.joined(separator: ", "))")
        places.hold(plan.map { (id: $0.id, rect: $0.rect, lens: $0.lens) })
        aimAtSweepShot(time: time)
    }

    private func aimAtSweepShot(time: Double) {
        guard var s = sweep, s.index < s.plan.count, let camera else { return }
        var o = s.plan[s.index]
        o.rect = s.rects[o.id] ?? o.rect
        s.targetStart = time
        s.wordsUntil = time + 1.2
        s.trigger.reset()
        sweep = s
        target = o
        guide = AimGuide(lens: o.lens)
        aimStartTurn = (motion.snapshot.turnX, motion.snapshot.turnY)
        let n = times.picked(at: time, how: "auto \(s.index + 1) of \(s.plan.count)")
        stage = .aiming
        LockFeedback.shared.prepare()
        shotLog.add(String(format: "PICK #%d (auto %d of %d): %@ · %@ lens from %.1f× · %@", n, s.index + 1, s.plan.count,
                           o.kind.rawValue, lensText(o.lens), camera.zoom, o.notes))
        updateAim(rect: o.rect, zoom: camera.zoom, time: time)
    }

    /// One shot of the set is lined up and steady: take it, zoom out, go to the next.
    private func sweepShoot(time: Double) {
        guard var s = sweep, let t = target else { return }
        s.taken += 1
        setProgress = s.taken
        times.shot(at: time)
        shotLog.add(String(format: "AUTO SHOT %d of %d · %.1f s after its pick", s.index + 1, s.plan.count, time - s.targetStart))
        onAutoCapture?(t.score)
        nextSweepShot(&s, time: time)
    }

    private func nextSweepShot(_ s: inout Sweep, time: Double) {
        if let c = times.current { shotLog.add(FindTimes.line(c)) }
        s.index += 1
        guard s.index < s.plan.count else {
            sweep = s
            finishSweep(reason: "set done")
            return
        }
        // Zoom back out, then point to the next.
        s.pausedUntil = time + 0.9
        sweep = s
        aim = nil
        guide = nil
        target = nil
        goWide(smooth: true)
        showTip()
        let number = s.number
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.sweep?.number == number else { return }
            self.aimAtSweepShot(time: CACurrentMediaTime())
        }
    }

    private func finishSweep(reason: String) {
        guard let s = sweep else { return }
        sweep = nil
        setRunning = false
        shotLog.add("AUTO SET #\(s.number) ended (\(reason)): \(s.taken) of \(s.plan.count) taken")
        endAim(reason: reason, zoomOut: true)
        onSetEnded?()
    }

    // MARK: - Aiming

    private func startAim(_ option: ShotOption, how: String, time: Double) {
        guard let camera else { return }
        var o = option
        if o.id == 0 { o.id = -1 }   // Your own.
        target = o
        guide = AimGuide(lens: o.lens)
        aimStartTurn = (motion.snapshot.turnX, motion.snapshot.turnY)
        let n = times.picked(at: time, how: how)
        places.hold([(id: o.id, rect: o.rect, lens: o.lens)])
        stage = .aiming
        LockFeedback.shared.prepare()
        UISelectionFeedbackGenerator().selectionChanged()
        shotLog.add(String(format: "PICK #%d (%@): %@ · %@ lens from %.1f× · %@", n, how, o.kind.rawValue,
                           lensText(o.lens), camera.zoom, o.notes))
        updateAim(rect: o.rect, zoom: camera.zoom, time: time)
    }

    private func endAim(reason: String, zoomOut: Bool) {
        if let t = times.current {
            shotLog.add(FindTimes.line(t) + " · ended: \(reason)")
            times.end()
            shotLog.add(times.summary)
        }
        target = nil
        guide = nil
        aim = nil
        label = nil
        places.clear()
        board.clear()
        options = []
        steadySince = nil
        stage = .looking
        if zoomOut { goWide(smooth: true) }
        showTip()
    }

    private func updateAim(rect: CGRect, zoom: CGFloat, time: Double) {
        guard var g = guide, var t = target else { return }
        t.rect = rect
        target = t
        let wasPhase = g.phase
        let out = g.update(target: rect, zoom: zoom, time: time)
        guide = g
        if let z = out.zoomTo, let camera {
            // ONE smooth zoom to the target's lens.
            camera.guideZoom(to: z, rate: 2.2)
            times.zoomStarted(at: time)
            shotLog.add(String(format: "  zoom once: %.1f× → %@", zoom, lensText(z)))
        }
        if wasPhase == .zooming, out.phase == .lined {
            times.zoomDone(at: time)
            shotLog.add(String(format: "  zoom done at %.1f×", zoom))
        }
        if out.becameReady {
            readyCount += 1
            LockFeedback.shared.locked(sound: sounds)
            if let after = times.ready(at: time) {
                shotLog.add(String(format: "READY %.1f s after picking (goal 3 s) · hold %@", after, lastHolds[t.id]?.rawValue ?? "-"))
                shotLog.add(times.summary)
            }
        }
        let new = Aim(target: rect, goal: out.goal, offScreen: out.offScreen, ready: out.ready, phase: out.phase, cue: out.cue)
        if new != aim { aim = new }
        showTip()
    }

    // MARK: - Frames

    /// From the place tracker (up to 30 a second).
    private func handle(_ u: PlaceTracker.Update) {
        guard running else { return }
        trackerMs += (u.ms - trackerMs) * 0.2
        gyroGain = u.gyroGain
        lastHolds = u.holds
        lastScores = u.scores
        if var s = sweep {
            for (id, r) in u.rects { s.rects[id] = r }
            sweep = s
        }
        if let t = target, let r = u.rects[t.id] {
            // First move after picking.
            if let start = aimStartTurn, times.current?.firstMove == nil {
                let m = motion.snapshot
                if abs(m.turnX - start.x) + abs(m.turnY - start.y) > 0.02 { times.firstMove(at: u.time) }
            }
            updateAim(rect: r, zoom: u.zoom, time: u.time)
            // Auto set: shoots by itself once lined up and steady; skips a shot it can't line up.
            if var s = sweep, u.time >= s.pausedUntil {
                // A person in the shot: not moving fast, eyes not closed (waits a moment for that).
                let person = t.subjectID.flatMap { id in lastSubjects.first { $0.id == id } }
                let subjectOK = person.map { $0.speed < 0.3 && $0.eyesOpen != false } ?? true
                if s.trigger.update(ready: aim?.ready == true, rotationRate: motion.snapshot.rotationRate,
                                    subjectOK: subjectOK, time: u.time) {
                    sweep = s
                    sweepShoot(time: u.time)
                } else if u.time - s.targetStart > Self.sweepShotTimeout {
                    shotLog.add("  skipped: not lined up in \(Int(Self.sweepShotTimeout)) s")
                    nextSweepShot(&s, time: u.time)
                } else {
                    sweep = s
                }
            }
        } else if target == nil, sweep == nil, !options.isEmpty {
            board.move(u.rects)
            let moved = board.options
            if moved != options { options = moved }
        }
    }

    /// From the analyzer (a few times a second): who's there, steady or not, and the shots.
    private func handle(_ observation: FrameObservation, ms: Double) {
        guard running, let camera else { return }
        analysisMs += (ms - analysisMs) * 0.2
        lastFingerprint = observation.fingerprint
        lastFaces = observation.faces
        if !observation.sceneLabels.isEmpty { lastSceneLabels = observation.sceneLabels }
        let snapshot = motion.snapshot
        let stable = stabilizer.update(observation)
        lastSubjects = stable

        let steady = snapshot.rotationRate < Self.steadyRate
        if steady {
            if steadySince == nil { steadySince = observation.time; times.steady(at: observation.time) }
        } else {
            steadySince = nil
            times.moving()
        }

        if target == nil, sweep == nil, let since = steadySince, observation.time - since >= Self.steadyFor,
           observation.time - lastScoring >= 0.5 {
            lastScoring = observation.time
            score(time: observation.time, zoom: camera.zoom)
        }

        // Faster shutter when things move.
        let subjectSpeed = stable.map(\.speed).max() ?? 0
        let before = shutterPolicy.level
        let level = shutterPolicy.update(motion: max(snapshot.rotationRate, subjectSpeed * 0.5, observation.frameChange * 4))
        if level != before { camera.setMaxExposure(level.maxExposure) }

        // Face exposure: meter for the face in the target (or the best frame).
        let light = camera.light.state
        if let tap = tapFingerprint, ImageMetrics.distance(tap, observation.fingerprint) > 20 {
            releaseFaceExposure(reason: "scene changed")
        }
        let face = Self.subjectFace(in: (target ?? options.first)?.rect, faces: observation.faces)
        camera.light.setFaceLuma(face?.luma)
        let out = faceExposure.update(faceLuma: face?.luma, faceCenter: face.map { CGPoint(x: $0.box.midX, y: $0.box.midY) },
                                      time: observation.time, dim: light.dim)
        applyFaceExposure(out)
        updateDebug(observation: observation, snapshot: snapshot, level: level)
    }

    /// Scores the view and offers the frames (only while steady and nothing is picked).
    private func score(time: Double, zoom: CGFloat) {
        guard let camera else { return }
        let image = places.latestImage
        let input = ShotFinder.Input(subjects: lastSubjects, landscape: lastSubjects.contains(where: \.isScene) ? 0.8 : 0,
                                     image: image?.image, zoom: zoom, lenses: lensChoices(camera),
                                     faces: lastFaces.map(\.box))
        let fresh = ShotFinder.options(input)
        let wasEmpty = options.isEmpty
        let changed = board.offer(fresh)
        if changed {
            options = board.options
            places.hold(options.map { (id: $0.id, rect: $0.rect, lens: $0.lens) })
            if wasEmpty, !options.isEmpty {
                let after = times.framesShown(at: time)
                shotLog.add(String(format: "FRAMES %@ · %d on offer · best: %@ %@ (%.2f) · %@",
                                   after.map { String(format: "%.1f s after holding still (goal 1 s)", $0) } ?? "",
                                   options.count, options[0].kind.rawValue, lensText(options[0].lens), options[0].score,
                                   options[0].notes))
                for o in options.dropFirst() {
                    shotLog.add(String(format: "  also: %@ %@ (%.2f) · %@", o.kind.rawValue, lensText(o.lens), o.score, o.notes))
                }
            }
            if !options.isEmpty { askPicker(time: time) }
            stage = options.isEmpty ? .looking : .options
        }
        if options.isEmpty {
            if noOptionsSince == nil { noOptionsSince = time }
        } else {
            noOptionsSince = nil
        }
        showTip()
    }

    /// Asks the picker (on-device model) to choose among the frames, name the shot and give a
    /// tip. Never waited for: the rules' best frame is shown at once and stays if the model is
    /// slow, unsure or missing. It sees the real view with the frames numbered on it.
    private func askPicker(time: Double) {
        let ids = options.map(\.id)
        guard ids != pickerAsked, picker.isAvailable, !(picker is RuleShotPicker) else { return }
        pickerAsked = ids
        pickerStarted = CACurrentMediaTime()
        pickerStill = steadySince
        let frames = options.map(\.rect)
        let base = PickerFacts(options: options, sceneLabels: lastSceneLabels, image: nil)
        let picker = picker
        snapshot.request { [weak self] view in
            guard let self, self.pickerAsked == ids else { return }
            let snapMs = (CACurrentMediaTime() - self.pickerStarted) * 1000
            Task.detached(priority: .userInitiated) { [weak self] in
                var facts = base
                facts.image = view.flatMap { ModelSketch.numbered($0, frames: frames) }
                let askedAt = CACurrentMediaTime()
                let answer = await picker.answer(facts)
                let modelS = CACurrentMediaTime() - askedAt
                let sawImage = facts.image != nil, usedImage = picker.lastUsedImage
                await MainActor.run {
                    self?.received(answer, for: ids, modelSeconds: modelS, snapshotMs: snapMs, sawImage: sawImage,
                                   usedImage: usedImage)
                }
            }
        }
    }

    private func received(_ answer: PickerAnswer?, for ids: [Int], modelSeconds: Double, snapshotMs: Double,
                          sawImage: Bool, usedImage: Bool) {
        let total = CACurrentMediaTime() - pickerStarted
        let rules = options.first.map { o in String(format: "#1 %@ %@ (%.2f)", o.kind.rawValue, lensText(o.lens), o.score) } ?? "-"
        let input = usedImage ? "image + words" : (sawImage ? "words only (image not accepted)" : "words only")
        guard let answer else {
            shotLog.add(String(format: "PICK rules %@ · model: no answer · model %.1f s (%@) · kept rules", rules, modelSeconds, input))
            return
        }
        // Its choice only counts while the same frames are on offer, before you pick, and
        // only if you haven't moved since it was asked: the frame never changes once you move.
        var verdict = "agrees"
        if let c = answer.choice, c > 0 {
            if options.map(\.id) != ids { verdict = "kept rules (frames changed)" }
            else if target != nil || sweep != nil { verdict = "kept rules (you had picked)" }
            else if steadySince == nil || steadySince != pickerStill { verdict = "kept rules (you moved)" }
            else if total > 6 { verdict = "kept rules (too late)" }
            else if c >= ids.count { verdict = "kept rules (no such frame)" }
            else {
                board.promote(id: ids[c])
                options = board.options
                verdict = "USED model's pick"
            }
        } else if answer.choice == nil {
            verdict = "no pick"
        }
        shotLog.add(String(format: "PICK rules %@ · model #%@ \"%@\" tip \"%@\" · model %.1f s, view %.0f ms (%@) · %@",
                           rules, answer.choice.map { "\($0 + 1)" } ?? "-", answer.label ?? "-", answer.tip ?? "-",
                           modelSeconds, snapshotMs, input, verdict))
        guard options.map(\.id).sorted() == ids.sorted() else { return }
        if target == nil || target?.id == options.first?.id { label = answer.label }
        modelTip = answer.tip
        showTip()
    }

    private var modelTip: String?

    private func showTip() {
        let text: String
        let now = CACurrentMediaTime()
        if let s = sweep, s.index < s.plan.count, now < s.wordsUntil || aim == nil {
            text = AutoSweep.words(for: s.plan[s.index], index: s.index, count: s.plan.count)
        } else if let aim {
            text = aim.cue == .ready ? (sweep != nil ? "Ready. Hold still." : "Ready. Press the button.") : aim.cue.rawValue
        } else if !options.isEmpty {
            let n = AutoSweep.plan(options).count
            let hint = autoMode ? (n == 1 ? "1 shot here. Press once." : "\(n) shots here. Press once.") : "Tap a dot, or just press"
            // Auto always says to press; the model's tip is for Manual.
            text = coaching && !autoMode ? (modelTip ?? hint) : hint
        } else if let since = noOptionsSince, CACurrentMediaTime() - since > 1.5 {
            text = "Tap what you want to shoot"
        } else {
            text = "Hold still…"
        }
        if text != tip { tip = text }
    }

    /// Lenses a target may use: 1×, 2×, 4×, 8×, within what this camera does well.
    private func lensChoices(_ camera: CameraService) -> [CGFloat] {
        let maxZoom = camera.maxGuideZoom
        let list: [CGFloat] = camera.position == .front ? [1, 1.5] : [1, 2, 4, 8]
        return list.filter { $0 <= maxZoom + 0.01 }
    }

    private func lensText(_ z: CGFloat) -> String {
        z < 1 ? String(format: "%.1f×", z) : (z.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(z))×" : String(format: "%.1f×", z))
    }

    // MARK: - Light and heat

    private func applyThermalState() {
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let rate = running ? ThermalPolicy.analysisRate(thermalState: thermal) : 0
        analyzer.setRate(rate)
        places.setMaxRate(thermal <= 1 ? 30 : 15)
        shotLog.add("Heat level \(thermal): analysis \(Int(rate))/s, holding \(thermal <= 1 ? 30 : 15)/s")
    }

    /// The biggest face inside `frame` (the target or the best frame).
    nonisolated static func subjectFace(in frame: CGRect?, faces: [FaceSample]) -> FaceSample? {
        guard let frame else { return nil }
        return faces
            .filter { frame.insetBy(dx: -0.01, dy: -0.01).contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
            .max { $0.box.area < $1.box.area }
    }

    private func releaseFaceExposure(reason: String?) {
        let wasOwned = faceExposure.userOwnsExposure
        faceExposure.release()
        tapFingerprint = nil
        lastFaceOutput = nil
        camera?.setFaceExposure(devicePoint: nil, bias: 0)
        if let reason, wasOwned { shotLog.add("Face metering back on (\(reason))") }
    }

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
        guard pointMoved || biasChanged || last == nil else { return }
        if (last?.meterPoint == nil) != (out.meterPoint == nil) {
            shotLog.add(out.meterPoint == nil ? "Face gone: normal metering" : "Metering for the face")
        }
        if let camera {
            camera.setFaceExposure(devicePoint: out.meterPoint.map { camera.devicePoint(fromUpright: $0) }, bias: out.bias)
        }
        lastFaceOutput = out
    }

    // MARK: - Debug

    private func updateDebug(observation: FrameObservation, snapshot: MotionService.Snapshot, level: MotionShutterPolicy.Level) {
        let now = CACurrentMediaTime()
        guard now - lastDebug > 0.5 else { return }
        lastDebug = now
        let holdText = lastHolds.sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value.rawValue) \(String(format: "%.2f", lastScores[$0.key] ?? 0))" }
            .joined(separator: " ")
        debugLines = [
            "Stage: \(stage.rawValue) · options \(options.count) · \(aim.map { "\($0.phase.rawValue)\($0.ready ? " READY" : "")" } ?? "-")",
            "Holding: \(holdText.isEmpty ? "-" : holdText) · \(String(format: "%.0f ms", trackerMs)) · gyro gain \(String(format: "%.2f/%.2f", gyroGain.x, gyroGain.y))",
            times.summary,
            "Labels: \(picker.name)\(label.map { " · \"\($0)\"" } ?? "")",
            String(format: "Analysis %.0f ms · %d raw · %d steady · zoom %.1f×", analysisMs, observation.candidates.count,
                   lastSubjects.count, camera?.zoom ?? 0),
            String(format: "Turning %.2f rad/s · brightness %.2f · shutter %@", snapshot.rotationRate,
                   observation.brightness, level.rawValue)
        ]
    }
}
