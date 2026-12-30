import Combine
import QuartzCore
import SwiftUI

/// Find the shot.
///
/// **Looking:** hold the phone still; "Finding your shot"; it scores many lens-sized frames
/// (exactly what 0.5×, 1×, 2×… would see, `ShotFinder`), lets the on-device model improve the
/// pick for up to a second, then shows the best one plus dots for up to 3 others, ONCE. The
/// result is frozen (`LookSession`): it looks again only on Look again, or when you clearly
/// point somewhere else for over a second.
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
    /// A message from UNDERSTAND (bad key, quota…) is in the tip line now (shown even with
    /// coaching off, for a few seconds).
    @Published private(set) var showingNotice = false

    /// Auto (one press takes a set) or Manual (you press for each photo; never shoots by itself).
    var autoMode = true {
        didSet {
            guard autoMode != oldValue else { return }
            if sweep != nil { finishSweep(reason: "switched to Manual") }
            cancelPendingSet(reason: "switched mode")
            chosen = nil
            ShotLog.add(.capture, autoMode ? "Mode: Auto" : "Mode: Manual")
            showTip()
        }
    }
    /// Auto set running: how many taken so far, and how many it plans.
    @Published private(set) var setProgress = 0
    @Published private(set) var setCount = SetPlanner.steps.count
    @Published private(set) var setRunning = false
    /// Steady and finding (the words say "Finding your shot").
    @Published private(set) var finding = false
    /// Auto: the subject you tapped for the whole set (its frame), nil = the best one.
    @Published private(set) var chosen: ShotOption?
    /// Auto takes a photo: the screen calls the camera exactly like the shutter does. The
    /// argument is how good the shot was judged (to pick the best of the set).
    var onAutoCapture: ((Double) -> Void)?
    /// The Auto set ended (all taken, or stopped).
    var onSetEnded: (() -> Void)?

    enum ShutterAction { case photo, startedSet, stoppedSet, cancelledSet }

    private struct Sweep {
        var number: Int
        var subject: Int?
        var chosen: ShotOption?
        /// Which step, photos taken and skipped, and how many the set will have (pure, tested).
        var plan = SetPlanner.Progress()
        var index: Int { plan.index }
        var taken: Int { plan.taken }
        var skipped: Int { plan.skipped }
        /// The view when the set began (wide, before any zoom): the new angle counts a clear
        /// change of the picture since then as a move. nil = not known.
        var baseFingerprint: UInt64?
        /// The view when the new-angle step began (after zooming back out).
        var angleFingerprint: UInt64?
        /// After the pause between shots: waiting for a frame analysed at the widest zoom
        /// before planning the next shot.
        var waitWide = false
        var wideAnalysed = false
        /// How many times the current shot couldn't be lined up (each asks for an easier one).
        var easier = 0
        var targetStart = 0.0
        var pausedUntil = 0.0
        var wordsUntil = 0.0
        /// The current shot is the whole view as it is (no frame to line up).
        var wholeView = false
        var trigger = AutoSweep.Trigger()
        var angle = SetPlanner.AngleTrigger()
        var cue = ""
        /// The frames already taken, in the wide view (the whole view = the full rect): a step
        /// that would repeat one is skipped, never re-shot.
        var frames: [CGRect] = []
        /// When the current shot became Ready (timing log).
        var readyAt: Double?
        var step: SetPlanner.Step { plan.step }
        /// The first try at a shot gets 8 s; each easier one 4 s (a set never drags on).
        var timeout: Double { easier == 0 ? FindCamera.sweepShotTimeout : FindCamera.sweepShotTimeout / 2 }
    }
    /// Auto: pressed before anything was found; starts as soon as it is.
    private var setPending = false
    private var setPendingSince = 0.0
    /// Pressed but nothing found for this long (a blank wall, the dark): start with the whole view.
    static let pendingGiveUp = 3.0
    /// Runs the set's clock (timeouts, whole-view shots) even when camera frames slow down.
    private var setTimer: Timer?
    private var sweep: Sweep?
    private var sweepCount = 0
    /// Give up on one shot of the set after this long without lining up.
    nonisolated static let sweepShotTimeout = 8.0
    /// Between shots of a set: zoom back out, then the next shot.
    nonisolated static let setPause = 0.5
    /// After the pause: wait at most this long for a frame analysed at the widest zoom.
    nonisolated static let wideWait = 1.0
    /// How fast the guide's one zoom ramps (doublings per second).
    nonisolated static let guideZoomRate: Float = 3.5

    /// Coaching on (Options drawer): the model's tips and the guide's words. Off = short words only.
    var coaching = true
    /// Sounds on (Options drawer). The haptic always plays.
    var sounds = true

    let analyzer = FrameAnalyzer()
    let motion = MotionService()
    let places: PlaceTracker
    /// A colour picture of the view for the on-device model (only when asked).
    let snapshot = FrameSnapshot()
    /// UNDERSTAND: reads the scene once per look (Gemini → Apple → rules). Compare uses the
    /// same instance.
    let understanding: SceneUnderstanding
    /// The newest colour still of the view (the last look, or the options drawer opening), for
    /// Compare. Kept in memory only; never logged or saved.
    private(set) var latestStill: CGImage?
    private(set) var picker: ShotPicker
    private weak var camera: CameraService?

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
    private var look = LookSession()
    /// The rules' answer while the model may still improve it (not shown yet).
    private var pendingOptions: [ShotOption] = []
    private var pendingNotes: [String] = []
    private var pickerStarted = 0.0
    /// Where the phone pointed when the result was shown (to notice pointing elsewhere).
    private var shownTurn: (x: Double, y: Double)?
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

    init(picker: ShotPicker? = nil, understanding: SceneUnderstanding? = nil) {
        places = PlaceTracker(motion: motion)
        self.understanding = understanding ?? SceneUnderstanding()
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
        ShotLog.add(.see, "Find the shot started · labels: \(picker.name) (on-device model \(note))")
        // Which reader will be tried (never the key itself, only whether one is saved).
        let model = UnderstandSettings.model
        let consent = UnderstandSettings.consent.map { $0 ? "yes" : "no" } ?? "not asked"
        ShotLog.add(.understand, "Scene reading (Gemini/Apple): \(UnderstandSettings.sceneReadingOn ? "on" : "off (debug switch): build 63 picker only")")
        ShotLog.add(.understand, "Shot ideas: \(model.rawValue) · send to Google: \(consent) · key \(KeyStore.load() != nil ? "saved" : "none") · Apple's reader \(AppleSceneReader().isAvailable ? "here" : "not on this iPhone")")
        showTip()
    }

    func stop() {
        guard running else { return }
        if sweep != nil { finishSweep(reason: "camera stopped") }
        cancelPendingSet(reason: "camera stopped")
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
        look.reset()
        cancelUnderstanding()
        stillWaiters = []
        notice = nil
        showingNotice = false
        setPending = false
        chosen = nil
        stage = .looking
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        ShotLog.add(.see, "Find the shot stopped · \(times.summary)")
    }

    /// The camera switched (front/back): start looking again.
    func cameraChanged() {
        if sweep != nil { finishSweep(reason: "camera switched") }
        cancelPendingSet(reason: "camera switched")
        chosen = nil   // Subject numbers start again on the other camera.
        if target != nil { endAim(reason: "camera switched", zoomOut: false) }
        stabilizer = SubjectStabilizer()
        clearLook(reason: "camera switched")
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
        // A dot or a frame on offer, or your own: what you tapped, at the right lens.
        let hit = optionHit(p)
        guard let pick = hit ?? ownShot(at: p) else { return false }
        let how = hit == nil ? "tapped your own" : (hit?.id == options.first?.id ? "tapped the frame" : "tapped a dot")
        if autoMode {
            // Auto: the tap chooses the subject for the whole set; one press takes it.
            chosen = pick
            if let id = hit?.id { board.promote(id: id); options = board.options }
            UISelectionFeedbackGenerator().selectionChanged()
            ShotLog.add(.choose, "AUTO subject chosen (\(how)): \(pick.kind.rawValue) \(lensText(pick.lens)) · subject \(pick.subjectID.map(String.init) ?? "-")")
            if setPending { startSweep(time: time) }
            showTip()
            return true
        }
        startAim(pick, how: how, time: time)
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

    /// Look again (the button beside the shutter): drops the frozen result, the shot you
    /// picked or the set, and finds a new one.
    func lookAgain() {
        if sweep != nil || setPending { setPending = false; finishSweep(reason: "you asked to look again") }
        if target != nil { endAim(reason: "you asked to look again", zoomOut: true) }
        chosen = nil
        clearLook(reason: "you asked")
    }

    /// Ends the set (or a press waiting to start one), e.g. when the library opens over the camera.
    func stopSet(reason: String) {
        if sweep != nil { finishSweep(reason: reason) }
        cancelPendingSet(reason: reason)
    }

    private func cancelPendingSet(reason: String) {
        guard setPending else { return }
        setPending = false
        setRunning = false
        stopSetTimer()
        ShotLog.add(.capture, "AUTO SET cancelled before it started (\(reason))")
        onSetEnded?()
        showTip()
    }

    private func startSetTimer() {
        guard setTimer == nil else { return }
        setTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.setTick(time: CACurrentMediaTime()) }
        }
    }

    private func stopSetTimer() {
        setTimer?.invalidate()
        setTimer = nil
    }

    /// The set's clock: whole-view shots, shots that can't be lined up, and a press that's been
    /// waiting too long for something to be found. Never hangs on missing camera frames.
    private func setTick(time: Double) {
        if setPending, time - setPendingSince > Self.pendingGiveUp {
            ShotLog.add(.capture, "AUTO SET: nothing found in \(Int(Self.pendingGiveUp)) s, starting with the whole view")
            startSweep(time: time)
            return
        }
        guard let s = sweep, time >= s.pausedUntil else { return }
        if s.waitWide {
            planAfterPause(time: time, analysedZoom: nil)
        } else if s.wholeView {
            sweepWholeView(time: time)
        } else if time - s.targetStart > s.timeout {
            easierSweepShot(time: time)
        }
    }

    /// Something to look again at (a result, a pick or a set).
    var canLookAgain: Bool { !options.isEmpty || target != nil || sweep != nil || setPending }

    /// Your exposure wins over face metering until the scene changes.
    func userSetExposure() {
        faceExposure.userTapped()
        tapFingerprint = lastFingerprint
        lastFaceOutput = nil
        ShotLog.add(.see, "You set the exposure by tapping: face metering off until the scene changes")
    }

    /// The shutter was pressed (button, volume, Camera Control). Logs the time only.
    func recordShot(time: Double) {
        if let t = times.current, t.shot == nil {
            times.shot(at: time)
            ShotLog.add(.capture, String(format: "SHOT · %.1f s after picking · %@", time - t.picked, aim?.ready == true ? "Ready" : "not lined up yet"))
        } else {
            ShotLog.add(.capture, "SHOT · \(target == nil ? "whole view, nothing picked" : "again")")
        }
    }

    // MARK: - Auto

    /// The shutter was pressed. Auto: starts (or stops) the set, even before anything is
    /// found (it starts as soon as it is). Manual: a photo, right now (the caller takes it).
    func shutterPressed(time: Double) -> ShutterAction {
        if setPending {
            setPending = false
            setRunning = false
            stopSetTimer()
            ShotLog.add(.capture, "AUTO SET cancelled before it started")
            showTip()
            return .cancelledSet
        }
        if sweep != nil {
            finishSweep(reason: "you pressed stop")
            return .stoppedSet
        }
        if autoMode, target == nil, running {
            if options.isEmpty {
                setPending = true
                setPendingSince = time
                startSetTimer()
                setRunning = true
                setProgress = 0
                setCount = SetPlanner.Progress().count   // Not the last set's count.
                ShotLog.add(.capture, "AUTO SET pressed before a shot was found: starts as soon as one is")
                showTip()
            } else {
                startSweep(time: time)
            }
            return .startedSet
        }
        return .photo
    }

    private func startSweep(time: Double) {
        setPending = false
        sweepCount += 1
        let pick = chosen ?? options.first
        sweep = Sweep(number: sweepCount, subject: pick?.subjectID, chosen: pick,
                      baseFingerprint: lastFingerprint != 0 ? lastFingerprint : nil)
        startSetTimer()
        setRunning = true
        setProgress = 0
        setCount = SetPlanner.Progress().count
        ShotLog.add(.capture, "AUTO SET #\(sweepCount): \(SetPlanner.steps.map(\.rawValue).joined(separator: ", ")) · subject \(pick?.subjectID.map(String.init) ?? "best") (\(chosen == nil ? "best" : "you chose"))")
        aimAtSweepShot(time: time)
    }

    /// Lines up the set's next shot, chosen from what the camera sees now.
    private func aimAtSweepShot(time: Double) {
        guard var s = sweep, !s.plan.done, let camera else { return }
        let step = s.step
        let fresh = ShotFinder.candidates(finderInput(zoom: camera.zoom))
        var o = SetPlanner.frame(for: step, subject: s.subject, candidates: fresh, easier: s.easier, avoid: s.frames)
        // You tapped something it hadn't detected: that frame is the subject shot.
        if s.subject == nil, let mine = s.chosen, mine.notes == "your own", s.easier == 0 {
            if step == .subject { o = mine }
            // Its detail: the middle of what you tapped, at twice the lens.
            if step == .detail, mine.lens * 2 <= (lensChoices(camera).last ?? mine.lens) + 0.01 {
                let r = mine.rect.insetBy(dx: mine.rect.width / 4, dy: mine.rect.height / 4)
                o = ShotOption(kind: .detail, rect: r, lens: mine.lens * 2, score: mine.score, notes: "your own, closer")
            }
        }
        // Never the same photo twice (your own frame too).
        if let f = o, !s.frames.allSatisfy({ SetPlanner.clearlyDifferent(f.rect, $0) }) { o = nil }
        // The whole view is already lined up at the widest zoom: no frame to follow.
        if let f = o, f.rect.width >= 0.999 { o = nil }
        // Nothing new here: the whole view again would repeat a photo. Skip the step.
        // (The new angle is a whole view after you move: always new.)
        if o == nil, step != .angle, SetPlanner.wholeViewTaken(s.frames) {
            sweep = s
            skipSweepStep(time: time, why: "nothing different from the photos already taken")
            return
        }
        s.targetStart = time
        s.readyAt = nil
        s.wordsUntil = time + 1.2
        s.trigger.reset()
        s.angle.reset()
        let subjectBox = s.subject.flatMap { id in lastSubjects.first { $0.id == id }?.box }
        s.cue = step == .angle ? SetPlanner.angleCue(subjectBox: subjectBox) : step.words
        // Photo number of the photos this set will have (after a skip: "3 of 3", never "4 of 3").
        let n = times.picked(at: time, how: "auto \(s.taken + 1) of \(s.plan.count)")
        if var o {
            if o.id <= 0 { o.id = 1000 + s.index }
            s.wholeView = false
            sweep = s
            target = o
            guide = AimGuide(lens: o.lens)
            aimStartTurn = (motion.snapshot.turnX, motion.snapshot.turnY)
            places.hold([(id: o.id, rect: o.rect, lens: o.lens)])
            stage = .aiming
            LockFeedback.shared.prepare()
            ShotLog.add(.choose, String(format: "PICK #%d (auto %d of %d, %@%@): %@ · %@ lens from %.1f× · %@", n, s.taken + 1, s.plan.count,
                               step.rawValue, s.easier > 0 ? ", easier" : "", o.kind.rawValue, lensText(o.lens), camera.zoom, o.notes))
            updateAim(rect: o.rect, zoom: camera.zoom, time: time)
        } else {
            s.wholeView = true
            sweep = s
            target = nil
            aim = nil
            guide = nil
            places.clear()
            stage = .aiming
            ShotLog.add(.choose, String(format: "PICK #%d (auto %d of %d, %@): the whole view as it is · %@", n, s.taken + 1,
                               s.plan.count, step.rawValue, s.cue))
        }
        showTip()
    }

    /// The whole-view shots of the set (the scene as it is, the new angle): checked on every
    /// analysed frame.
    private func sweepWholeView(time: Double) {
        guard var s = sweep, s.wholeView, time >= s.pausedUntil else { return }
        let m = motion.snapshot
        let go: Bool
        if s.step == .angle {
            // A step to the side or a lower phone without tilting still changes the picture: it
            // counts once the view differs clearly from the set's first view AND from the view
            // when this step began (so drift from lining up earlier shots isn't a move).
            if s.angleFingerprint == nil, lastFingerprint != 0 { s.angleFingerprint = lastFingerprint }
            let sinceSet = s.baseFingerprint.map { ImageMetrics.distance($0, lastFingerprint) }
            let sinceStep = s.angleFingerprint.map { ImageMetrics.distance($0, lastFingerprint) } ?? 0
            let change = lastFingerprint == 0 ? 0 : min(sinceSet ?? sinceStep, sinceStep)
            let movedBefore = s.angle.moved
            go = s.angle.update(time: time, turnX: m.turnX, turnY: m.turnY, rotationRate: m.rotationRate, imageChange: change)
            if !movedBefore, s.angle.moved {
                ShotLog.add(.guide, "  new angle: moved (picture changed \(sinceSet.map(String.init) ?? "?") of 64 since the set began, \(sinceStep) since this step; \(s.angle.moveImage) counts)")
            }
            if !go, s.angle.expired(time: time) {
                // No real move: the same view again would repeat the first photo.
                sweep = s
                skipSweepStep(time: time, why: "the phone didn't move to a new angle")
                return
            }
        } else {
            go = s.trigger.update(ready: true, rotationRate: m.rotationRate, time: time)
                || time - s.targetStart > s.timeout
        }
        sweep = s
        if go { sweepShoot(time: time, zoom: camera?.zoom) }
    }

    /// One shot of the set is lined up and steady: take it, zoom out, go to the next.
    /// `zoom`: the zoom the photo is taken at (to remember what it shows in the wide view).
    private func sweepShoot(time: Double, zoom: CGFloat?) {
        guard var s = sweep else { return }
        times.shot(at: time)
        // Remember what this photo really shows: the whole view at the zoom it was taken at, in
        // the wide view (not the target box: the zoom may not have reached the lens), so no
        // later step repeats it.
        let wide = max(camera?.minDisplayZoom ?? 0.5, 0.5)
        let shotZoom = zoom ?? camera?.zoom ?? wide
        s.frames.append(SetPlanner.inWideView(CGRect(x: 0, y: 0, width: 1, height: 1), zoom: shotZoom, wideZoom: wide))
        let readyText = s.readyAt.map { String(format: "%.2f s", max(0, time - $0)) } ?? "- (whole view)"
        ShotLog.add(.capture, String(format: "AUTO SHOT %d of %d (%@) at %.1f× · %.1f s after its pick · ready→trigger %@", s.taken + 1,
                                     s.plan.count, s.step.rawValue, shotZoom, time - s.targetStart, readyText))
        s.plan.took()
        setProgress = s.taken
        onAutoCapture?(target?.score ?? 0.5)
        nextSweepShot(&s, time: time)
    }

    private func nextSweepShot(_ s: inout Sweep, time: Double) {
        if let c = times.current { ShotLog.add(.guide, FindTimes.line(c)) }
        s.easier = 0
        guard !s.plan.done else {
            sweep = s
            finishSweep(reason: "set done")
            return
        }
        // Zoom back out, then the next shot from what the camera sees then (once a frame at
        // the widest zoom has been analysed: see `planAfterPause`).
        s.wholeView = false
        s.trigger.reset()
        s.angle.reset()
        s.readyAt = nil
        s.targetStart = time + Self.setPause
        s.pausedUntil = time + Self.setPause
        s.waitWide = true
        s.wideAnalysed = false
        sweep = s
        aim = nil
        guide = nil
        target = nil
        places.clear()
        goWide(smooth: true)
        showTip()
        let number = s.number
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.setPause) { [weak self] in
            guard let self, self.sweep?.number == number else { return }
            self.planAfterPause(time: CACurrentMediaTime(), analysedZoom: nil)
        }
    }

    /// After the pause between shots, the next shot is planned only from a frame analysed at
    /// the widest zoom (subjects seen while still zoomed in would aim it at the wrong place and
    /// break the repeat check). Called on the pause's end, every analysed frame (with that
    /// frame's own zoom) and the set's clock; gives up after `wideWait` and plans with what it has.
    private func planAfterPause(time: Double, analysedZoom: CGFloat?) {
        guard var s = sweep, s.waitWide else { return }
        let wide = max(camera?.minDisplayZoom ?? 0.5, 0.5)
        let frameZoom = analysedZoom ?? places.latestImage?.zoom ?? camera?.zoom ?? wide
        // The first analysed frame whose own zoom is the widest (its subjects are now
        // `lastSubjects`). Counted during the pause too.
        if let z = analysedZoom, z <= wide * 1.03 { s.wideAnalysed = true }
        guard time >= s.pausedUntil else { sweep = s; return }
        let gaveUp = time - s.pausedUntil >= Self.wideWait
        guard s.wideAnalysed || gaveUp else { sweep = s; return }
        s.waitWide = false
        sweep = s
        ShotLog.add(.guide, String(format: "  next shot planned at %.2f× (%@, %.2f s after the pause)", frameZoom,
                                   s.wideAnalysed ? "a frame analysed at the widest zoom"
                                       : String(format: "no frame analysed at %.1f× within %.0f s: planned anyway", wide, Self.wideWait),
                                   max(0, time - s.pausedUntil)))
        aimAtSweepShot(time: time)
    }

    /// This step would repeat a photo already taken (or the new angle never came): skip it and
    /// go straight to the next. The set may end with fewer photos; the slots follow `setCount`.
    private func skipSweepStep(time: Double, why: String) {
        guard var s = sweep else { return }
        ShotLog.add(.choose, "AUTO SKIP \(s.step.rawValue) (\(why))")
        s.plan.skip()
        setCount = s.plan.count
        s.easier = 0
        s.wholeView = false
        s.trigger.reset()
        s.angle.reset()
        s.readyAt = nil
        s.targetStart = time
        aim = nil
        guide = nil
        target = nil
        guard !s.plan.done else {
            sweep = s
            finishSweep(reason: "set done")
            return
        }
        sweep = s
        aimAtSweepShot(time: time)
    }

    /// The current shot couldn't be lined up: ask for an easier one (never end the set early).
    private func easierSweepShot(time: Double) {
        guard var s = sweep else { return }
        s.easier += 1
        ShotLog.add(.guide, "  not lined up in \(Int(s.timeout)) s: trying an easier \(s.step.rawValue) shot")
        sweep = s
        aim = nil
        guide = nil
        target = nil
        places.clear()
        aimAtSweepShot(time: time)
    }

    private func finishSweep(reason: String) {
        setRunning = false
        setPending = false
        stopSetTimer()
        guard let s = sweep else { onSetEnded?(); return }
        sweep = nil
        chosen = nil
        ShotLog.add(.capture, "AUTO SET #\(s.number) ended (\(reason)): \(s.taken) taken, \(s.skipped) skipped as repeats")
        if target != nil { endAim(reason: reason, zoomOut: true) } else { goWide(smooth: true); clearLook(reason: reason) }
        onSetEnded?()
    }

    // MARK: - Aiming

    private func startAim(_ option: ShotOption, how: String, time: Double) {
        guard let camera else { return }
        var o = option
        if o.id == 0 { o.id = -1 }   // Your own.
        // A pick ends any look still being found (a late model answer can't change it).
        look.reset()
        finding = false
        pendingOptions = []
        target = o
        // Its idea's name and tip first, then the guide's words (Manual, coaching on).
        aimIdeaUntil = ideaByID[o.id] != nil ? CACurrentMediaTime() + UnderstandWiring.aimIdeaSeconds : 0
        guide = AimGuide(lens: o.lens)
        aimStartTurn = (motion.snapshot.turnX, motion.snapshot.turnY)
        let n = times.picked(at: time, how: how)
        places.hold([(id: o.id, rect: o.rect, lens: o.lens)])
        stage = .aiming
        LockFeedback.shared.prepare()
        UISelectionFeedbackGenerator().selectionChanged()
        ShotLog.add(.choose, String(format: "PICK #%d (%@): %@ · %@ lens from %.1f× · %@", n, how, o.kind.rawValue,
                           lensText(o.lens), camera.zoom, o.notes))
        updateAim(rect: o.rect, zoom: camera.zoom, time: time)
    }

    private func endAim(reason: String, zoomOut: Bool) {
        if let t = times.current {
            ShotLog.add(.guide, FindTimes.line(t) + " · ended: \(reason)")
            times.end()
            ShotLog.add(.guide, times.summary)
        }
        target = nil
        guide = nil
        aim = nil
        if zoomOut { goWide(smooth: true) }
        clearLook(reason: nil)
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
            camera.guideZoom(to: z, rate: Self.guideZoomRate)
            times.zoomStarted(at: time)
            ShotLog.add(.guide, String(format: "  zoom once: %.1f× → %@", zoom, lensText(z)))
        }
        if wasPhase == .zooming, out.phase == .lined {
            times.zoomDone(at: time)
            ShotLog.add(.guide, String(format: "  zoom done at %.1f×", zoom))
        }
        if out.becameReady {
            readyCount += 1
            if sweep != nil, sweep?.readyAt == nil { sweep?.readyAt = time }
            LockFeedback.shared.locked(sound: sounds)
            if let after = times.ready(at: time) {
                ShotLog.add(.guide, String(format: "READY %.1f s after picking (goal 3 s) · hold %@", after, lastHolds[t.id]?.rawValue ?? "-"))
                ShotLog.add(.guide, times.summary)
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
                    sweepShoot(time: u.time, zoom: u.zoom)
                } else if u.time - s.targetStart > s.timeout {
                    sweep = s
                    easierSweepShot(time: u.time)
                } else {
                    sweep = s
                }
            }
        } else if target == nil, sweep == nil, !options.isEmpty {
            board.move(u.rects, smoothing: 0.35)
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

        // Find once, then hold it (LookSession): never re-scored while it's shown.
        if target == nil, sweep == nil {
            let turn = shownTurn.map { abs(snapshot.turnX - $0.x) + abs(snapshot.turnY - $0.y) } ?? 0
            let onScreen = options.first.map { o in
                o.rect.midX > -0.02 && o.rect.midX < 1.02 && o.rect.midY > -0.02 && o.rect.midY < 1.02
            } ?? true
            switch look.update(time: observation.time, steady: steady, turnSinceShown: turn, bestOnScreen: onScreen) {
            case .find(let token): find(token: token, time: observation.time, zoom: camera.zoom)
            case .show(let token): show(token: token, time: observation.time, why: "rules (model had 1 s)")
            case .lookAgain(let reason): clearLook(reason: reason)
            case .none:
                if finding, look.findingToken == nil { finding = false; showTip() }
            }
        }
        sweepWholeView(time: observation.time)
        // Between set shots: this frame's subjects (just stored) may be the first ones seen at
        // the widest zoom (the frame's own zoom says so).
        planAfterPause(time: CACurrentMediaTime(), analysedZoom: observation.zoom)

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

    private func finderInput(zoom: CGFloat) -> ShotFinder.Input {
        ShotFinder.Input(subjects: lastSubjects, landscape: lastSubjects.contains(where: \.isScene) ? 0.8 : 0,
                         image: places.latestImage?.image, zoom: zoom, lenses: camera.map { lensChoices($0) } ?? [1],
                         faces: lastFaces.map(\.box))
    }

    /// Steady: the rules' answer now (instant), then the model gets up to a second to improve
    /// it before anything is shown.
    private func find(token: Int, time: Double, zoom: CGFloat) {
        let input = finderInput(zoom: zoom)
        let all = ShotFinder.candidates(input, wayOut: true)   // The picker's own pass (same as options()).
        let fresh = ShotFinder.choose(all, input: input)
        guard !fresh.isEmpty else {
            look.reset()
            if noOptionsSince == nil { noOptionsSince = time }
            showTip()
            return
        }
        noOptionsSince = nil
        pendingOptions = fresh
        pendingNotes = ShotFinder.explain(fresh)
        finding = true
        modelTip = nil
        label = nil
        ShotLog.add(.choose, "FIND #\(token): \(all.count) frames scored, best \(fresh.count) (why each won:)")
        for line in pendingNotes { ShotLog.add(.choose, "  " + line) }
        showTip()

        // UNDERSTAND, beside the rules (never in their way): ONE still → SceneUnderstanding.
        // Apple's on-device model is asked once per still: when the reader will use it, the old
        // picker isn't asked; otherwise (Gemini expected, or no Apple reader) the picker runs
        // as in build 63 and its words count only if no reading comes.
        // Debug switch off: no reading at all, build 63 (the old picker with the picture).
        let plan = UnderstandSettings.sceneReadingOn ? understandPlan() : nil
        if let plan { beginUnderstanding(token: token, plan: plan) } else { cancelUnderstanding() }
        // The old picker only with the picture: without image input the rules decide (its
        // words-only answers were generic).
        let takesImages = picker is OnDeviceShotPicker ? OnDeviceImagePrompt.supported : true
        let usePicker = picker.isAvailable && !(picker is RuleShotPicker) && takesImages
            && !(plan?.appleReads ?? false) && !(plan?.reuse ?? false)
        let started = CACurrentMediaTime()
        if usePicker { pickerStarted = started }
        if usePicker || plan != nil {
            takeStill { [weak self] view in
                guard let self else { return }
                let snapMs = (CACurrentMediaTime() - started) * 1000
                if usePicker, self.look.findingToken == token { self.askPicker(token: token, view: view, snapshotMs: snapMs) }
                if let plan { self.understand(view, token: token, plan: plan) }
            }
        }
        if !usePicker, case .show(let t) = look.ready(token: token) {
            let why = plan?.appleReads == true ? "rules (Apple's model reads the scene instead of picking)"
                : (plan?.reuse == true ? "rules (same scene: the last reading is reused)" : "rules")
            show(token: t, time: time, why: why)
        }
    }

    /// Shows the result once. Frozen from here on.
    private func show(token: Int, time: Double, why: String) {
        finding = false
        guard !pendingOptions.isEmpty else { look.reset(); showTip(); return }
        board.clear()
        board.offer(pendingOptions)
        options = board.options
        places.hold(options.map { (id: $0.id, rect: $0.rect, lens: $0.lens) })
        stage = .options
        let m = motion.snapshot
        shownTurn = (m.turnX, m.turnY)
        let after = times.framesShown(at: time)
        ShotLog.add(.choose, String(format: "SHOWN #%d %@· %d on offer · best: %@ %@ (%.2f) · picked by %@ · frozen until you look again",
                           token, after.map { String(format: "%.1f s after holding still · ", $0) } ?? "", options.count,
                           options[0].kind.rawValue, lensText(options[0].lens), options[0].score, why))
        pendingOptions = []
        // A reading that came before the frames were shown (fast Gemini): place it now.
        if let r = reading, understandLook.token == token { applyIdeas(r, token: token) }
        if setPending { startSweep(time: CACurrentMediaTime()) }
        showTip()
    }

    /// Drops the result (and any pick) and starts looking again.
    private func clearLook(reason: String?) {
        if let reason, !options.isEmpty || finding { ShotLog.add(.choose, "LOOK AGAIN: \(reason)") }
        if reason != nil, sweep == nil, !setPending { chosen = nil }
        look.reset()
        finding = false
        pendingOptions = []
        board.clear()
        options = []
        cancelUnderstanding()
        label = nil
        modelTip = nil
        shownTurn = nil
        if target == nil, sweep == nil { places.clear() }
        steadySince = nil
        stage = .looking
        showTip()
    }

    /// Asks the on-device model which frame a person would want to post, with the real view
    /// and the frames numbered on it. Its answer only counts if it comes before the result is
    /// shown (about a second); later answers are logged and dropped.
    /// (The still comes from `takeStill`, shared with UNDERSTAND: one still per look.)
    private func askPicker(token: Int, view: CGImage?, snapshotMs snapMs: Double) {
        let frames = pendingOptions.map(\.rect)
        let base = PickerFacts(options: pendingOptions, sceneLabels: lastSceneLabels, image: nil)
        let picker = picker
        usedPicker = true
        Task.detached(priority: .userInitiated) { [weak self] in
            var facts = base
            facts.image = view.flatMap { ModelSketch.numbered($0, frames: frames) }
            let askedAt = CACurrentMediaTime()
            let answer = await picker.answer(facts)
            let modelS = CACurrentMediaTime() - askedAt
            let sawImage = facts.image != nil, usedImage = picker.lastUsedImage
            await MainActor.run {
                self?.received(answer, token: token, modelSeconds: modelS, snapshotMs: snapMs, sawImage: sawImage,
                               usedImage: usedImage)
            }
        }
    }

    private func received(_ answer: PickerAnswer?, token: Int, modelSeconds: Double, snapshotMs: Double,
                          sawImage: Bool, usedImage: Bool) {
        let rules = pendingOptions.first.map { o in String(format: "#1 %@ %@ (%.2f)", o.kind.rawValue, lensText(o.lens), o.score) } ?? "-"
        let input = usedImage ? "image + words" : (sawImage ? "words only (image not accepted)" : "words only")
        let inTime = look.inTime(token: token, time: CACurrentMediaTime())
        guard let answer else {
            ShotLog.add(.understand, String(format: "PICK rules %@ · model: no answer · model %.1f s (%@) · kept rules", rules, modelSeconds, input))
            if inTime, case .show(let t) = look.ready(token: token) { show(token: t, time: CACurrentMediaTime(), why: "rules (model gave no answer)") }
            return
        }
        var verdict = "agrees"
        if !inTime {
            verdict = "too late (result already shown; nothing changes)"
        } else if let c = answer.choice, c > 0 {
            if c >= pendingOptions.count { verdict = "kept rules (no such frame)" }
            else {
                let o = pendingOptions.remove(at: c)
                pendingOptions.insert(o, at: 0)
                verdict = "USED model's pick"
            }
        } else if answer.choice == nil {
            verdict = "no pick"
        }
        ShotLog.add(.understand, String(format: "PICK rules %@ · model #%@ \"%@\" tip \"%@\" · model %.1f s, view %.0f ms (%@) · %@",
                           rules, answer.choice.map { "\($0 + 1)" } ?? "-", answer.label ?? "-", answer.tip ?? "-",
                           modelSeconds, snapshotMs, input, verdict))
        guard inTime else {
            // Past the window: the rules' result shows as it is (if it hasn't already).
            if case .show(let t) = look.ready(token: token, time: CACurrentMediaTime()) {
                show(token: t, time: CACurrentMediaTime(), why: "rules (model too slow)")
            }
            return
        }
        // Shown only if no scene reading takes over (UnderstandWiring.pill / pickerTip).
        pickerLabel = answer.label
        pickerTip = answer.tip
        refreshWords()
        if case .show(let t) = look.ready(token: token) {
            show(token: t, time: CACurrentMediaTime(), why: verdict == "USED model's pick" ? "the on-device model" : "rules (model agreed)")
        }
    }

    private var modelTip: String?

    // MARK: - Understand

    /// What this look's reading will try, decided at the still moment.
    private struct UnderstandPlan {
        var model: SceneModel
        var consent: Bool
        var key: String?
        /// Gemini is expected to be asked (online model, consent, key, network, budget).
        var gemini: Bool
        /// Same scene as the last Gemini reading within 60 s: it is reused at once (no call).
        var reuse: Bool
        /// Apple's reader will be asked first-hand (no Gemini expected, Apple's model here).
        var appleReads: Bool
        /// The view's picture fingerprint when the look began (same-scene reuse).
        var fingerprint: UInt64
    }

    private var understandLook = UnderstandLook()
    /// The reading in charge of this look (the first fresh one), nil = rules.
    private var reading: SceneReading?
    /// Ideas on the options (and the target picked from them), by option id.
    private var ideaByID: [Int: SceneReading.Idea] = [:]
    /// The old on-device picker's words, shown only when no reading takes over.
    private var pickerLabel: String?
    private var pickerTip: String?
    /// Hold the picker's words back until the reading is in (Gemini expected).
    private var holdPickerWords = false
    private var usedPicker = false
    private var notice: (text: String, until: Double)?
    private var aimIdeaUntil = 0.0
    private var stillWaiters: [(CGImage?) -> Void] = []
    private var stillAskedAt = 0.0

    private func understandPlan() -> UnderstandPlan {
        let model = UnderstandSettings.model
        let consent = UnderstandSettings.consent == true
        // Only read from the Keychain when it could be used; the key is never logged.
        let key = model.isOnline ? KeyStore.load() : nil
        let fingerprint = lastFingerprint
        var gemini = false, reuse = false
        if model.isOnline, consent, key != nil, NetworkWatch.shared.isOnline {
            switch understanding.geminiDecision(fingerprint: fingerprint) {
            case .call: gemini = true
            case .reuse: reuse = true
            default: break   // Over the budget: Apple's model (SceneUnderstanding logs why).
            }
        }
        let appleReads = !gemini && !reuse && AppleSceneReader().isAvailable
        return UnderstandPlan(model: model, consent: consent, key: key, gemini: gemini, reuse: reuse,
                              appleReads: appleReads, fingerprint: fingerprint)
    }

    /// A new look: everything from the last one is stale.
    private func beginUnderstanding(token: Int, plan: UnderstandPlan) {
        understanding.reset()
        understandLook.begin(token: token, time: CACurrentMediaTime())
        reading = nil
        ideaByID = [:]
        pickerLabel = nil
        pickerTip = nil
        usedPicker = false
        holdPickerWords = plan.gemini
        // "Finding your shot…" only if nothing has come after half a second.
        DispatchQueue.main.asyncAfter(deadline: .now() + UnderstandLook.findingAfter + 0.02) { [weak self] in
            self?.showTip()
        }
    }

    /// Look again, a pick that ended, the camera stopping: answers on their way are dropped.
    private func cancelUnderstanding() {
        understanding.reset()
        understandLook.cancel()
        reading = nil
        ideaByID = [:]
        pickerLabel = nil
        pickerTip = nil
        holdPickerWords = false
        aimIdeaUntil = 0
    }

    /// One camera still for everyone who asks now (FrameSnapshot keeps only one request, so
    /// the picker, UNDERSTAND and Compare share it). Asks again if the last ask got no frame
    /// within a second (camera paused).
    private func takeStill(_ done: @escaping (CGImage?) -> Void) {
        let now = CACurrentMediaTime()
        let waiting = !stillWaiters.isEmpty && now - stillAskedAt < 1
        stillWaiters.append(done)
        guard !waiting else { return }
        stillAskedAt = now
        snapshot.request { [weak self] image in
            guard let self else { return }
            if let image { self.latestStill = image }
            let waiters = self.stillWaiters
            self.stillWaiters = []
            for w in waiters { w(image) }
        }
    }

    /// The options drawer opened: a fresh still for Compare (taken from the next frame).
    func refreshStill() {
        guard running else { return }
        takeStill { _ in }
    }

    /// Reads the still off the main path; the answer comes back in `understood`.
    private func understand(_ view: CGImage?, token: Int, plan: UnderstandPlan) {
        guard understandLook.token == token, !understandLook.answered else { return }
        guard let view else {
            understandLook.markAnswered()
            understanding.freeze()
            ShotLog.add(.understand, "READ #\(token): no still from the camera · rules only")
            refreshWords()
            showTip()
            return
        }
        let understanding = understanding
        Task { @MainActor [weak self] in
            let outcome = await understanding.read(still: view, model: plan.model, consentGiven: plan.consent, key: plan.key,
                                                   fingerprint: plan.fingerprint)
            self?.understood(outcome, token: token, plan: plan)
        }
    }

    /// The first fresh answer for this look is applied once, then frozen. Anything else is
    /// only logged.
    private func understood(_ outcome: SceneUnderstanding.Outcome, token: Int, plan: UnderstandPlan) {
        let source = outcome.source?.rawValue ?? "rules"
        let caption = outcome.reading?.caption.map { "\"\($0)\"" } ?? "no caption"
        guard understandLook.accepts(token: token, fresh: outcome.fresh) else {
            ShotLog.add(.understand, "READ #\(token): late \(source) answer after \(outcome.ms) ms, not shown (\(caption))")
            return
        }
        understandLook.markAnswered()
        understanding.freeze()
        if let message = outcome.userMessage { showNotice(message) }
        let gemini = outcome.geminiFailure.map { " · gemini not used: \($0)" } ?? ""
        if let r = outcome.reading {
            reading = r
            let ideas = r.ideas.map { "\($0.name) (\($0.distance.rawValue), \($0.height.rawValue))" }.joined(separator: ", ")
            ShotLog.add(.understand, "READ #\(token): \(source) in \(outcome.ms) ms · \(caption) · ideas: \(ideas)\(gemini)")
            if usedPicker, r.source == .apple {
                ShotLog.add(.understand, "  (Apple's model was asked twice: the picker, then the reader after Gemini failed)")
            }
            // Frames not shown yet (the picker's second): `show` places it.
            if !options.isEmpty { applyIdeas(r, token: token) }
        } else {
            let words = pickerLabel != nil || pickerTip != nil ? " · on-device picker's words kept" : ""
            ShotLog.add(.understand, "READ #\(token): rules only (\(outcome.ms) ms)\(gemini)\(words)")
        }
        refreshWords()
        showTip()
    }

    /// CHOOSE: the reading's ideas on real frames. Shown dots never move or change: an idea
    /// only names a dot already on screen; ideas with no shown dot are dropped (logged).
    private func applyIdeas(_ r: SceneReading, token: Int) {
        guard let camera, !options.isEmpty else { return }
        guard target == nil, sweep == nil else {
            ShotLog.add(.understand, "PLACE #\(token): a shot was already picked; ideas not placed")
            return
        }
        let input = finderInput(zoom: camera.zoom)
        let plan = IdeaPlacer.plan(r, candidates: ShotFinder.candidates(input), input: input, firstPick: options.first)
        let result = UnderstandWiring.attach(plan, reading: r, to: options)
        ideaByID = [:]
        for (i, idea) in result.ideas where i < options.count { ideaByID[options[i].id] = idea }
        let dropped = result.dropped.isEmpty ? "" : " · dropped: " + result.dropped.joined(separator: ", ")
        ShotLog.add(.understand, "PLACE #\(token): \(plan.placed.count) of \(r.ideas.count) ideas on real frames, \(ideaByID.count) on screen (dots unchanged)\(dropped)")
        for (i, o) in options.enumerated() {
            guard let idea = ideaByID[o.id] else { continue }
            ShotLog.add(.choose, "IDEA \"\(idea.name)\" → \(i == 0 ? "first pick" : "dot \(i)") #\(o.id): \(o.kind.rawValue) \(lensText(o.lens)) (\(idea.distance.rawValue))")
        }
    }

    /// The pill and the picker's tip follow the reading (UnderstandWiring). While aiming the
    /// words stay as they are (aiming ends with a new look).
    private func refreshWords() {
        guard target == nil else { return }
        let answered = understandLook.answered
        let newLabel = UnderstandWiring.pill(reading: reading, answered: answered, holdPicker: holdPickerWords,
                                             pickerLabel: pickerLabel)
        if newLabel != label { label = newLabel }
        modelTip = UnderstandWiring.pickerTip(reading: reading, answered: answered, holdPicker: holdPickerWords,
                                              tip: pickerTip)
    }

    private func showNotice(_ text: String) {
        notice = (text, CACurrentMediaTime() + UnderstandWiring.noticeSeconds)
        ShotLog.add(.understand, "Told the user: \(text)")
        showTip()
        DispatchQueue.main.asyncAfter(deadline: .now() + UnderstandWiring.noticeSeconds + 0.05) { [weak self] in
            guard let self, let n = self.notice, CACurrentMediaTime() >= n.until else { return }
            self.notice = nil
            self.showTip()
        }
    }

    private func showTip() {
        let text: String
        var noticeOn = false
        let now = CACurrentMediaTime()
        if setPending {
            text = "Hold still. It starts by itself."
        } else if let s = sweep, !s.plan.done, s.wholeView || now < s.wordsUntil || aim == nil {
            text = s.cue
        } else if let message = UnderstandWiring.notice(notice, now: now) {
            // Bad key, no key, quota…: once, a few seconds, then the normal tip.
            text = message
            noticeOn = true
        } else if let aim {
            if aim.cue != .ready, sweep == nil, !autoMode, coaching, now < aimIdeaUntil,
               let id = target?.id, let idea = ideaByID[id] {
                text = UnderstandWiring.ideaText(idea)
            } else {
                text = aim.cue == .ready ? (sweep != nil ? "Ready. Hold still." : "Ready. Press the button.") : aim.cue.rawValue
            }
        } else if finding {
            text = UnderstandWiring.findingText
        } else if !options.isEmpty {
            // Auto always says to press; the selected frame's idea (or the picker's tip) is for Manual.
            text = UnderstandWiring.offerTip(auto: autoMode, coaching: coaching,
                                             selectedIdea: options.first.flatMap { ideaByID[$0.id] },
                                             waiting: understandLook.waiting(now: now), pickerTip: modelTip)
        } else if let since = noOptionsSince, CACurrentMediaTime() - since > 1.5 {
            text = "Tap what you want to shoot"
        } else {
            text = "Hold still…"
        }
        if text != tip { tip = text }
        if noticeOn != showingNotice { showingNotice = noticeOn }
    }

    /// The tip line when shots are on offer (chosen or not, Auto says the same thing).
    nonisolated static func optionsHint(auto: Bool) -> String {
        auto ? "Press once for a full set." : "Tap a dot, or just press"
    }

    /// Lenses a shot may use: the ultra-wide itself (the whole view), 1×, 1.4×, 2×, 3×, 4×, 8×,
    /// within what this camera does well.
    private func lensChoices(_ camera: CameraService) -> [CGFloat] {
        let maxZoom = camera.maxGuideZoom
        var list: [CGFloat] = camera.position == .front ? [1, 1.5] : [1, 1.4, 2, 3, 4, 8]
        // The ultra-wide itself, and 0.7× (a framed crop of it, for things too big for 1×).
        if camera.position != .front, camera.minDisplayZoom < 0.99 {
            list.insert(contentsOf: camera.minDisplayZoom < 0.69 ? [camera.minDisplayZoom, 0.7] : [camera.minDisplayZoom], at: 0)
        }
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
        ShotLog.add(.see, "Heat level \(thermal): analysis \(Int(rate))/s, holding \(thermal <= 1 ? 30 : 15)/s")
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
        if let reason, wasOwned { ShotLog.add(.see, "Face metering back on (\(reason))") }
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
            ShotLog.add(.see, out.meterPoint == nil ? "Face gone: normal metering" : "Metering for the face")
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
