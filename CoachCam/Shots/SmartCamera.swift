import Combine
import QuartzCore
import SwiftUI

/// Release 1's one smart camera.
///
/// **Pick:** frames in → steady subjects → up to 3 options (live previews, best first).
/// **Guide:** you pick one (or tap anything): the other options hide, the camera follows that
/// subject frame by frame (`SubjectTracker` + `TargetLock`), shows the target frame and a line
/// to it, zooms in with the real lenses as you line up (`GuidePlanner`), and **locks** with a
/// soft haptic and sound. With hands-free on, it takes the photo once locked.
///
/// Also asks for faster shutter speeds when things move, meters for faces, and slows down when
/// the phone is hot. Everything here runs on the main thread; heavy work is in the analyzer and
/// the tracker.
@MainActor
final class SmartCamera: ObservableObject {
    enum Mode: Equatable { case pick, guide }

    /// What the guide shows, in the current view (0–1).
    struct GuideView: Equatable {
        var frame: CGRect
        var subject: CGRect
        var cue: GuidePlanner.Cue?
        var showWords: Bool
        var locked: Bool
        var searching: Bool
        /// "Follow the line", the first 3 guides ever.
        var followHint: Bool
        /// Counts locks, for the snap animation.
        var lockCount: Int
        var isScene: Bool
    }

    enum TapResult { case picked, back, focus }

    /// The options on offer (first = best). Empty = nothing to suggest.
    @Published private(set) var shots: [Shot] = []
    /// Live preview pictures, by shot id.
    @Published private(set) var previews: [String: UIImage] = [:]
    @Published private(set) var mode: Mode = .pick
    @Published private(set) var guide: GuideView?
    /// 0–1: how full the outline is (hands-free, once locked).
    @Published private(set) var meter = 0.0
    /// One short hint ("Find more light", "Hold still").
    @Published private(set) var hint: String?
    @Published private(set) var tooHot = false
    /// Brief highlight of the frame when hands-free takes a photo.
    @Published private(set) var justCaptured = false
    /// Live numbers for the debug screen (twice a second).
    @Published private(set) var debugLines: [String] = []

    /// Hands-free: takes the photo once the frame locks. Set by the screen.
    var handsFree = false {
        didSet {
            guard handsFree != oldValue else { return }
            decider.reset()
            meter = 0
            hint = nil
            shotLog.add("Hands-free \(handsFree ? "ON" : "off")")
        }
    }
    /// Why hands-free is paused although it's on (Settings or the photo open…). nil = not paused.
    var pausedBecause: String? {
        didSet {
            guard pausedBecause != oldValue else { return }
            decider.reset()
            meter = 0
            if handsFree { shotLog.add(pausedBecause.map { "Hands-free paused: \($0)" } ?? "Hands-free resumed") }
        }
    }
    /// The lock sound (Settings). The haptic always plays.
    var lockSound = true
    /// Debug switch: off = the guide shows the frame and line but never zooms.
    var guideZoomEnabled = true
    /// Hands-free takes a photo: the screen calls the camera exactly like the shutter does.
    var onAutoCapture: ((Shot) -> Void)?

    let analyzer = FrameAnalyzer()
    let tracker = SubjectTracker()
    let motion = MotionService()
    private weak var camera: CameraService?
    private let shotLog = ShotLog.shared

    private var stabilizer = SubjectStabilizer()
    private var planner = ShotPlanner()
    private var decider = CaptureDecider()
    private var shutterPolicy = MotionShutterPolicy()
    private var faceExposure = FaceExposurePolicy()
    private var lastFaceOutput: FaceExposurePolicy.Output?
    private var tapFingerprint: UInt64?
    private var running = false
    private var lastSubjects: [StableSubject] = []
    private var lastCandidates: [Candidate] = []
    private var lastFingerprint: UInt64 = 0
    private var setFingerprint: UInt64?
    private var elsewhereSince: Double?
    private var lastShotsKey = ""
    private var lastResult: CaptureDecider.Result?
    private var lastWaitLog = 0.0
    private var autoCaptures = 0
    private var analysisMs = 0.0
    private var lastDebugUpdate = 0.0
    private var thermalObserver: NSObjectProtocol?

    // Guide
    private var session: GuideSession?
    private var guideCount = 0
    private var guidesLockedFast = 0
    private var guidesEnded = 0
    private var totalLosses = 0
    private var totalRefused = 0

    init() {
        analyzer.onObservation = { [weak self] observation, ms in
            MainActor.assumeIsolated { self?.handle(observation, ms: ms) }
        }
        analyzer.onPreviews = { [weak self] images in
            MainActor.assumeIsolated { self?.receivePreviews(images) }
        }
        tracker.onResult = { [weak self] result in
            MainActor.assumeIsolated { self?.handleTrack(result) }
        }
    }

    // MARK: Start / stop

    func start(camera: CameraService) {
        guard !running else { return }
        self.camera = camera
        running = true
        motion.start()
        let analyzer = analyzer, tracker = tracker
        camera.frameHandler = { sampleBuffer, info in
            analyzer.consider(sampleBuffer, info: info)
            tracker.consider(sampleBuffer, info: info, zoom: info.zoom)
        }
        if thermalObserver == nil {
            thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.applyThermalState() }
            }
        }
        applyThermalState()
        shotLog.add("Smart camera started (hands-free \(handsFree ? "on" : "off"))")
    }

    func stop() {
        guard running else { return }
        endGuide(reason: "camera stopped", restoreZoom: false)
        running = false
        camera?.frameHandler = nil
        camera?.setMaxExposure(nil)
        releaseFaceExposure(reason: nil)
        analyzer.setRate(0)
        analyzer.setPreviewRects([:])
        tracker.stop()
        motion.stop()
        resetDecisions()
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        shotLog.add("Smart camera stopped")
    }

    // MARK: Your input

    /// You tapped preview `index`: follow that shot.
    func pick(index: Int) {
        guard mode == .pick, shots.indices.contains(index) else { return }
        startGuide(shots[index], how: "preview \(index + 1) of \(shots.count)")
    }

    /// Tap on the viewfinder (upright point).
    /// - Pick: whatever you tap becomes the shot (a subject, or the spot you tapped).
    /// - Guide: another subject becomes the shot; inside the frame focuses; anywhere else goes back.
    func tap(atUpright point: CGPoint, time: Double) -> TapResult {
        let hit = lastSubjects
            .filter { !$0.isScene && $0.box.insetBy(dx: -0.02, dy: -0.02).contains(point) }
            .min { $0.box.area < $1.box.area }
        if mode == .guide, let session {
            if let hit, !session.memberIDs.contains(hit.id) {
                startGuide(planner.single(hit, among: lastSubjects, zoomRoom: zoomRoom), how: "you tapped another subject")
                return .picked
            }
            if let g = guide, g.frame.contains(point) { return .focus }
            endGuide(reason: "you tapped outside the frame", restoreZoom: true)
            return .back
        }
        if let hit {
            startGuide(planner.single(hit, among: lastSubjects, zoomRoom: zoomRoom), how: "you tapped a subject")
        } else {
            // Anything else: the spot you tapped (about a sixth of the view wide).
            let box = CGRect(x: point.x - 0.08, y: point.y - 0.06, width: 0.16, height: 0.12)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            let spot = StableSubject(id: -100 - guideCount, kind: .object, box: box, confidence: 1, eyesOpen: nil, speed: 0)
            startGuide(planner.single(spot, among: lastSubjects + [spot], zoomRoom: zoomRoom), how: "you tapped a spot")
        }
        return .picked
    }

    /// The X: back to the options.
    func cancelGuide() {
        endGuide(reason: "you tapped X", restoreZoom: true)
    }

    /// You tapped empty space to set exposure: your exposure wins over face metering until you
    /// flip the camera, leave the app, or the scene changes.
    func userSetExposure() {
        faceExposure.userTapped()
        tapFingerprint = lastFingerprint
        lastFaceOutput = nil
        shotLog.add("You set the exposure by tapping: face metering off until the scene changes")
    }

    func cameraChanged() {
        endGuide(reason: "camera flipped", restoreZoom: false)
        releaseFaceExposure(reason: "camera changed")
    }

    /// What the shutter saves right now: the target framing if all of it is on screen (even if
    /// you haven't lined up yet), else the whole view with a short note. Options only (no pick):
    /// the whole view.
    func shutterFrame() -> (frame: CGRect?, note: String?) {
        guard mode == .guide, let g = guide else { return (nil, nil) }
        if g.isScene { return (nil, nil) }
        if GuidePlanner.whole(g.frame) || GuidePlanner.nearlyWhole(g.frame) {
            // A hair over the edge (hand shake): slide it back in, same framing.
            return (GuidePlanner.inside(g.frame), nil)
        }
        return (nil, "Got the whole view. Part was off screen.")
    }

    /// Every photo counts for the repeat rule, so hands-free doesn't copy what you just took.
    func recordCapture(time: Double, manual: Bool, frame: CGRect?) {
        decider.recordCapture(time: time, shotID: guideShot?.id ?? shots.first?.id,
                              focus: session?.lock.rect ?? shots.first?.focus ?? .zero, fingerprint: lastFingerprint)
        meter = 0
        hint = nil
        if manual {
            let state: String
            if let session, let g = guide {
                state = String(format: "guide #%d, %@, %.1f s after picking", session.number,
                               g.locked ? "LOCKED" : (frame != nil ? "not lined up yet, whole target on screen" : "target partly off screen"),
                               time - session.startTime)
            } else {
                state = "options showing, no pick"
            }
            shotLog.add("MANUAL shot · \(state) · saves \(frame.map { String(format: "the framing (%.0f%%×%.0f%% of the view)", $0.width * 100, $0.height * 100) } ?? "the whole view")")
        }
    }

    // MARK: Guide

    private struct GuideSession {
        var number: Int
        var shotID: String
        var memberIDs: [Int]
        var kind: SubjectKind
        var isScene: Bool
        var lock: TargetLock
        var planner = GuidePlanner()
        /// The frame relative to the tracked box: x, y, width, height in box units.
        var relative: CGRect
        var smoothed = SmoothedRect()
        var gyro: GyroShift
        var angle = -1
        var startTime: Double
        var floorZoom: CGFloat
        var startZoom: CGFloat
        var maxZoom: CGFloat
        var lastTurn: (x: Double, y: Double)?
        var firstLock: Double?
        var locked = false
        var firedThisLock = false
        var lockCount = 0
        var losses = 0
        var refusedJumps = 0
        var refusedLookalikes = 0
        var refusedDifferent = 0
        var lensChanges = 0
        var lastZoom: CGFloat
        var trackerMs = 0.0
        var trackerSteps = 0
        var lastPerfLog: Double
        var lastTrackTime = 0.0
        var lastTrackWall = CACurrentMediaTime()
        var quiet = false
        var lastAppearancePush = 0.0
        var followUntil: Double
        var lastPublish = 0.0
        var frame: CGRect
        var subject: CGRect
        var cue: GuidePlanner.Cue?
        var showWords = false

        func frame(for box: CGRect) -> CGRect {
            CGRect(x: box.minX + relative.minX * box.width, y: box.minY + relative.minY * box.height,
                   width: relative.width * box.width, height: relative.height * box.height)
        }
    }

    private var zoomRoom: CGFloat {
        guard let camera else { return 8 }
        return max(1, camera.maxGuideZoom / max(camera.zoom, 0.1))
    }

    private func startGuide(_ shot: Shot, how: String) {
        guard let camera else { return }
        if session != nil { endGuide(reason: "a new shot was picked", restoreZoom: false) }
        guideCount += 1
        let now = CACurrentMediaTime()
        let box = shot.focus
        let frame = shot.frame ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let relative = CGRect(x: (frame.minX - box.minX) / max(box.width, 1e-4),
                              y: (frame.minY - box.minY) / max(box.height, 1e-4),
                              width: frame.width / max(box.width, 1e-4), height: frame.height / max(box.height, 1e-4))
        let started = UserDefaults.standard.integer(forKey: SettingsKey.guidesStarted)
        // Only guides with a line count toward the 3 "Follow the line" hints.
        if !shot.isScene { UserDefaults.standard.set(started + 1, forKey: SettingsKey.guidesStarted) }
        let zoom = camera.zoom
        var s = GuideSession(number: guideCount, shotID: shot.id, memberIDs: shot.memberIDs, kind: shot.main.kind,
                             isScene: shot.isScene, lock: TargetLock(kind: shot.main.kind, rect: box, appearance: nil),
                             relative: relative, gyro: GyroShift(), startTime: now, floorZoom: zoom, startZoom: zoom,
                             maxZoom: guideZoomEnabled ? max(zoom, camera.maxGuideZoom) : zoom, lastZoom: zoom,
                             lastPerfLog: now, followUntil: started < 3 ? now + 2.5 : 0, frame: frame, subject: box)
        let snap = motion.snapshot
        s.lastTurn = (x: snap.turnX, y: snap.turnY)
        s.lastTrackTime = now      // A slow first tracker frame mustn't look like a loss.
        s.lastTrackWall = now
        session = s
        mode = .guide
        decider.reset()
        meter = 0
        analyzer.setPreviewRects([:])
        analyzer.setWantAppearance(true)
        LockFeedback.shared.prepare()
        if shot.isScene {
            shotLog.add("GUIDE #\(guideCount) started (\(how)): the whole scene, nothing to line up")
        } else {
            tracker.start(box: box)
            shotLog.add(String(format: "GUIDE #%d started (%@): %@ · subject %.0f%%×%.0f%% of the view · frame %.0f%%×%.0f%% · zoom %.1f× (max %.1f×)",
                               guideCount, how, describe(shot), box.width * 100, box.height * 100,
                               frame.width * 100, frame.height * 100, zoom, s.maxZoom))
        }
        publishGuide(force: true)
        if shot.isScene { lockNow(time: now) }
    }

    private func endGuide(reason: String, restoreZoom: Bool) {
        guard let s = session else { return }
        tracker.stop()
        analyzer.setWantAppearance(false)
        let now = CACurrentMediaTime()
        // Only guides that tracked a subject count toward the 3-second goal.
        if !s.isScene {
            guidesEnded += 1
            if s.firstLock.map({ $0 - s.startTime < 3 }) ?? false { guidesLockedFast += 1 }
        }
        let lockText = s.firstLock.map { String(format: "locked after %.2f s", $0 - s.startTime) }
            ?? String(format: "never locked (%.1f s)", now - s.startTime)
        shotLog.add(String(format: "GUIDE #%d ended (%@): %@ · losses %d · refused: %d jumps, %d look-alikes, %d different-looking · lens changes %d · zoom %.1f×→%.1f× · tracker %.0f ms avg over %d frames",
                           s.number, reason, lockText, s.losses, s.refusedJumps, s.refusedLookalikes, s.refusedDifferent,
                           s.lensChanges, s.startZoom, s.lastZoom, s.trackerMs, s.trackerSteps))
        shotLog.add("So far this session: \(guidesLockedFast) of \(guidesEnded) guides locked in under 3 s · \(totalLosses) losses · \(totalRefused) refused switches")
        session = nil
        guide = nil
        mode = .pick
        meter = 0
        decider.reset()
        if restoreZoom { camera?.setZoom(s.startZoom, smooth: true) }
        // Fresh options for where you are now.
        planner.reset()
        setFingerprint = nil
        publishShots()
    }

    private func handleTrack(_ r: SubjectTracker.Result) {
        guard running, var s = session, !s.isScene else { return }
        s.lastTrackTime = r.time
        s.lastTrackWall = CACurrentMediaTime()
        s.quiet = false
        if s.angle >= 0, r.angle != s.angle {
            endGuide(reason: "phone turned sideways", restoreZoom: false)
            return
        }
        if s.angle < 0 { s.angle = r.angle; s.gyro = GyroShift(angle: r.angle) }

        // The camera zoomed: the picture grew about its centre.
        if !r.seeded, r.previousZoom > 0, abs(r.zoom / r.previousZoom - 1) > 1e-4 {
            s.lock.zoomChanged(from: r.previousZoom, to: r.zoom)
            s.smoothed.zoom(by: r.zoom / r.previousZoom)
        }
        if let switchAt = camera?.lensSwitches.first(where: { (min(s.lastZoom, r.zoom)...max(s.lastZoom, r.zoom)).contains($0) }),
           abs(r.zoom - s.lastZoom) > 0.001 {
            s.lensChanges += 1
            shotLog.add(String(format: "  lens change at %.1f× (turning %.2f rad/s)", switchAt, motion.snapshot.rotationRate))
        }
        s.lastZoom = r.zoom

        // The phone turned: where the gyro says the picture moved.
        let snap = motion.snapshot
        let last = s.lastTurn ?? (x: snap.turnX, y: snap.turnY)
        s.lastTurn = (x: snap.turnX, y: snap.turnY)
        let raw = GyroShift.raw(rx: snap.turnX - last.x, ry: snap.turnY - last.y, fovX: r.fovX, fovY: r.fovY, angle: r.angle)
        let shift = s.gyro.shift(raw: raw)
        let before = s.lock.rect
        if s.lock.status != .tracking {
            s.lock.phoneMoved(dx: shift.dx, dy: shift.dy)
            s.smoothed.shift(dx: shift.dx, dy: shift.dy)
        }

        if r.seeded {
            s.lock.setAppearance(r.appearance)
            tracker.setSubjectAppearance(s.lock.appearance)
        } else {
            s.lock.trackerStep(box: r.box, confidence: r.confidence, similarity: r.similarity, time: r.time,
                               phoneShift: CGVector(dx: shift.dx, dy: shift.dy))
            if s.lock.status == .tracking, let box = r.box {
                s.gyro.learn(raw: raw, observed: (dx: Double(box.midX - before.midX), dy: Double(box.midY - before.midY)))
                if let a = r.appearance, let sim = r.similarity { s.lock.learnAppearance(a, similarity: sim, time: r.time) }
                if r.time - s.lastAppearancePush > 0.5 {
                    s.lastAppearancePush = r.time
                    tracker.setSubjectAppearance(s.lock.appearance)
                }
            }
            s.trackerSteps += 1
            s.trackerMs += (r.ms - s.trackerMs) * (s.trackerSteps == 1 ? 1 : 0.1)
        }
        if let seed = s.lock.takeReseed() { tracker.reseed(box: seed) }
        log(s.lock.takeEvents(), session: &s)

        session = s
        step(time: r.time, zoom: r.zoom)
    }

    /// One guide update: frame, zoom, cue, lock.
    private func step(time: Double, zoom: CGFloat) {
        guard var s = session, let camera else { return }
        let tracking = s.lock.status == .tracking
        let box = s.smoothed.filter(s.lock.rect, time: time)
        s.subject = box
        s.frame = s.frame(for: box)
        let out = s.planner.update(GuidePlanner.Input(
            time: time, frame: s.frame, zoom: zoom, floorZoom: s.floorZoom, maxZoom: s.maxZoom,
            lensSwitches: camera.lensSwitches, rotationRate: motion.snapshot.rotationRate, tracking: tracking,
            lost: s.lock.status == .lost))
        if abs(out.zoom - zoom) > 0.002 {
            camera.guideZoom(to: out.zoom, rate: out.zoom > zoom ? 2 : 3)
        }
        s.cue = out.cue
        s.showWords = out.showWords
        if out.justLocked {
            s.lockCount += 1
            s.locked = true
            s.firedThisLock = false
            if s.firstLock == nil {
                s.firstLock = time
                shotLog.add(String(format: "LOCKED in %.2f s after picking (guide #%d) · zoom %.1f× · frame fills %.0f%% of the view",
                                   time - s.startTime, s.number, zoom, max(s.frame.width, s.frame.height) * 100))
            } else {
                shotLog.add(String(format: "  locked again (%.1f s after picking)", time - s.startTime))
            }
            // The sound once per guide (re-locks after a drift only get the haptic).
            LockFeedback.shared.locked(sound: lockSound && s.lockCount == 1)
        } else if s.locked && !out.locked {
            s.locked = false
            meter = 0
            shotLog.add("  lock released (\(s.lock.status == .lost ? "subject lost" : "drifted off"))")
        }
        if time - s.lastPerfLog >= 5 {
            s.lastPerfLog = time
            shotLog.add(perfLine(s))
        }
        session = s
        publishGuide(force: out.justLocked || !out.locked && s.locked)
    }

    private func lockNow(time: Double) {
        guard var s = session else { return }
        s.locked = true
        s.lockCount += 1
        session = s
        LockFeedback.shared.locked(sound: lockSound)
        shotLog.add("LOCKED at once (the whole scene)")
        publishGuide(force: true)
    }

    private func publishGuide(force: Bool) {
        guard var s = session else { return }
        let now = CACurrentMediaTime()
        // About 30 times a second is plenty for a smooth frame.
        guard force || now - s.lastPublish >= 0.03 else { return }
        s.lastPublish = now
        session = s
        let view = GuideView(frame: s.frame, subject: s.subject, cue: s.cue, showWords: s.showWords, locked: s.locked,
                             searching: s.lock.status == .lost, followHint: now < s.followUntil,
                             lockCount: s.lockCount, isScene: s.isScene)
        if view != guide { guide = view }
    }

    private func log(_ events: [TargetLock.Event], session s: inout GuideSession) {
        for event in events {
            switch event {
            case .unsure(let why):
                shotLog.add(String(format: "  UNSURE (%@) %.1f s after picking", why, CACurrentMediaTime() - s.startTime))
            case .lost:
                s.losses += 1
                totalLosses += 1
                shotLog.add("  LOST: zooming out to look again")
            case .found(let after, let how):
                shotLog.add(String(format: "  found again after %.2f s (%@)", after, how))
            case .refusedJump:
                s.refusedJumps += 1
                totalRefused += 1
                shotLog.add("  REFUSED a jump: the tracker moved further than the phone did (possible wrong subject)")
            case .refusedLookalikes(let n):
                s.refusedLookalikes += 1
                totalRefused += 1
                shotLog.add("  REFUSED \(n) look-alikes: can't tell which is yours, still looking")
            case .lookalikeNearby:
                shotLog.add("  look-alike seen next to it: only finding it again right where it should be")
            case .refusedDifferent:
                s.refusedDifferent += 1
                totalRefused += 1
                shotLog.add("  REFUSED: the tracked box stopped looking like your subject (something in front?)")
            }
        }
    }

    private func perfLine(_ s: GuideSession) -> String {
        let m = Metrics.shared
        let thermal = ["nominal", "fair", "serious", "critical"]
        let heat = ProcessInfo.processInfo.thermalState.rawValue
        return String(format: "  PERF camera %.0f fps (dropped %d in the last second) · tracker %.0f ms per frame · analysis %.0f ms · heat %@",
                      m.fps, m.droppedLastSecond, s.trackerMs, analysisMs, thermal[min(max(heat, 0), 3)])
    }

    /// The guide's target as a shot (for hands-free: sharpness, stillness, eyes).
    private var guideShot: Shot? {
        guard let s = session else { return nil }
        let rect = s.lock.rect
        let match = lastSubjects.filter { $0.kind == s.kind && !$0.isScene }.max { $0.box.iou(rect) < $1.box.iou(rect) }
        let useMatch = match.map { $0.box.iou(rect) > 0.3 } ?? false
        let main = StableSubject(id: s.memberIDs.first ?? -2, kind: s.isScene ? .scene : s.kind, box: rect, confidence: 1,
                                 eyesOpen: useMatch ? match?.eyesOpen : nil, speed: useMatch ? match?.speed ?? 0 : 0)
        return Shot(id: "guide-\(s.number)", subjects: [main], main: main, focus: rect,
                    frame: s.isScene ? nil : s.frame, tooSmall: false)
    }

    // MARK: Frames (analysis, a few times a second)

    private func handle(_ observation: FrameObservation, ms: Double) {
        guard running else { return }
        analysisMs += (ms - analysisMs) * 0.2
        lastFingerprint = observation.fingerprint
        lastCandidates = observation.candidates
        let snapshot = motion.snapshot

        let stable = stabilizer.update(observation)
        lastSubjects = stable
        if mode == .pick {
            planner.update(stable, time: observation.time, zoomRoom: zoomRoom,
                           pointedElsewhere: pointedElsewhere(observation))
            publishShots()
        }

        // Guide: the detector can find the subject again after it was lost (and, while
        // tracking, watches for look-alikes next to it).
        if var s = session, !s.isScene {
            // The tracker went quiet (turned sideways, stalled): don't trust a stale box.
            let now = CACurrentMediaTime()
            var quietTime: Double?
            if s.lock.status != .lost, now - s.lastTrackWall > 0.5 {
                let t = s.lastTrackTime + (now - s.lastTrackWall)
                s.lock.trackerStep(box: nil, confidence: 0, similarity: nil, time: t)
                if s.lock.status == .unsure, !s.quiet { shotLog.add("  tracker went quiet for 0.5 s") }
                s.quiet = true
                quietTime = t
            }
            let appearance = s.lock.appearance
            s.lock.detections(observation.candidates.map { c in
                (box: c.box, kind: c.kind, similarity: appearance.flatMap { a in c.appearance.flatMap { Appearance.similarity(a, $0) } })
            }, time: observation.time)
            if let seed = s.lock.takeReseed() { tracker.reseed(box: seed) }
            log(s.lock.takeEvents(), session: &s)
            session = s
            if let quietTime, let zoom = camera?.zoom { step(time: quietTime, zoom: zoom) }
        }

        let shot = guideShot
        analyzer.subjectRegion.box = shot.flatMap { $0.isScene ? nil : $0.main.box }

        // Faster shutter when things move.
        let subjectSpeed = stable.map(\.speed).max() ?? 0
        let motionLevel = max(snapshot.rotationRate, subjectSpeed * 0.5, observation.frameChange * 4)
        let before = shutterPolicy.level
        let level = shutterPolicy.update(motion: motionLevel)
        if level != before { camera?.setMaxExposure(level.maxExposure) }

        // Face exposure: meter for the face of the person in the shot (or the best option).
        let light = camera?.light.state ?? LightPolicy.State()
        let reading = camera?.light.reading
        if let tap = tapFingerprint, ImageMetrics.distance(tap, observation.fingerprint) > 20 {
            releaseFaceExposure(reason: "scene changed")
        }
        let face = Self.subjectFace(shot ?? shots.first, faces: observation.faces)
        camera?.light.setFaceLuma(face?.luma)
        let faceOut = faceExposure.update(faceLuma: face?.luma, faceCenter: face.map { CGPoint(x: $0.box.midX, y: $0.box.midY) },
                                          time: observation.time, dim: light.dim)
        applyFaceExposure(faceOut)

        // Hands-free: only once the frame is locked and the subject is surely tracked, once per lock.
        let locked = (session?.locked ?? false) && session?.lock.status == .tracking
        let fired = session?.firedThisLock ?? false
        let input = CaptureDecider.Inputs.make(
            shot: shot, time: observation.time, rotationRate: snapshot.rotationRate,
            sharpness: observation.subjectSharpness, fingerprint: observation.fingerprint,
            paused: !handsFree || tooHot || pausedBecause != nil || !locked || fired,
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
                session?.firedThisLock = true
                shotLog.add(String(format: "HANDS-FREE SHOT #%d, %.1f s after the lock · %@", autoCaptures, result.waiting, terms(result.terms)))
                onAutoCapture?(shot)
            }
            justCaptured = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.justCaptured = false }
        case .wait(let reason):
            updateHint(reason: reason, result: result, faceTooDark: faceOut.faceTooDark)
            logWaiting(reason: reason, result: result, observation: observation)
        }
        updateDebug(observation: observation, snapshot: snapshot, level: level)
    }

    /// The picture changed completely for a moment (you pointed the camera elsewhere).
    private func pointedElsewhere(_ observation: FrameObservation) -> Bool {
        guard let base = setFingerprint else {
            setFingerprint = observation.fingerprint
            return false
        }
        if ImageMetrics.distance(base, observation.fingerprint) > 22 {
            let since = elsewhereSince ?? observation.time
            elsewhereSince = since
            if observation.time - since >= 0.6 {
                setFingerprint = observation.fingerprint
                elsewhereSince = nil
                return true
            }
        } else {
            elsewhereSince = nil
        }
        return false
    }

    private func publishShots() {
        let newShots = mode == .pick ? planner.shots : []
        if newShots != shots { shots = newShots }
        let key = newShots.map(\.id).joined(separator: "|")
        if key != lastShotsKey {
            lastShotsKey = key
            setFingerprint = lastFingerprint
            previews = previews.filter { id, _ in newShots.contains { $0.id == id } }
            if mode == .pick {
                shotLog.add(newShots.isEmpty ? "No options: the shutter saves the whole view"
                            : "Options: " + newShots.enumerated().map { "\($0.offset + 1)) \(describe($0.element))" }.joined(separator: "  "))
            }
        }
        if mode == .pick {
            analyzer.setPreviewRects(Dictionary(newShots.map { ($0.id, $0.shownFrame) }, uniquingKeysWith: { a, _ in a }))
        }
    }

    private func receivePreviews(_ images: [String: CGImage]) {
        guard mode == .pick else { return }
        var next = previews
        for (id, image) in images where shots.contains(where: { $0.id == id }) {
            next[id] = UIImage(cgImage: image)
        }
        previews = next
    }

    private func updateHint(reason: CaptureDecider.Reason, result: CaptureDecider.Result, faceTooDark: Bool) {
        var text: String?
        if faceTooDark {
            text = "Find more light"
        } else if handsFree, session?.locked == true, result.waiting > 2 {
            switch reason {
            case .phoneFast, .blurry, .wouldSmear: text = "Hold still"
            default: break
            }
        }
        if text != hint { hint = text }
    }

    /// Once a second while hands-free is waiting at a lock (and whenever the reason changes).
    private func logWaiting(reason: CaptureDecider.Reason, result: CaptureDecider.Result, observation: FrameObservation) {
        guard handsFree, session?.locked == true else { return }
        let now = observation.time
        guard now - lastWaitLog >= 1 else { return }
        lastWaitLog = now
        let why: String
        switch reason {
        case .filling: why = "held back by: \(result.terms.score >= 0.7 ? "nothing (filling)" : result.terms.weakest)"
        case .paused: why = "paused: " + (tooHot ? "phone is hot" : pausedBecause ?? (session?.firedThisLock == true ? "already took this one" : "hands-free off"))
        default: why = "blocked: \(reason.rawValue)"
        }
        shotLog.add(String(format: "  hands-free waiting %.1f s · outline %.0f%% · %@ · %@", result.waiting, result.meter * 100,
                           terms(result.terms), why))
    }

    // MARK: Helpers

    private func applyThermalState() {
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let rate = running ? ThermalPolicy.analysisRate(thermalState: thermal) : 0
        analyzer.setRate(rate)
        // The frame-by-frame tracker: every frame when cool, fewer when warm.
        tracker.setMaxRate(thermal <= 0 ? 0 : (thermal == 1 ? 30 : 15))
        let hot = !ThermalPolicy.autoAllowed(thermalState: thermal)
        if hot != tooHot { tooHot = hot }
        shotLog.add("Heat level \(thermal): analysis \(Int(rate))/s, tracker \(thermal <= 0 ? "every frame" : (thermal == 1 ? "30/s" : "15/s"))\(hot ? ", hands-free paused (phone is hot)" : "")")
    }

    private func resetDecisions() {
        stabilizer.reset()
        planner.reset()
        decider.reset()
        analyzer.subjectRegion.box = nil
        lastSubjects = []
        shots = []
        previews = [:]
        meter = 0
        hint = nil
        lastShotsKey = ""
        setFingerprint = nil
    }

    private func describe(_ shot: Shot?) -> String {
        guard let shot else { return "none" }
        let what = shot.isScene ? "whole scene" : shot.subjects.map { "\($0.kind)" }.joined(separator: "+")
        guard let f = shot.frame else { return "\(what), whole view" }
        return String(format: "%@, frame %.0f%% of view, quality %.2f%@%@", what, Double(f.width * f.height) * 100, shot.quality,
                      shot.isClean ? "" : ", not clean", shot.tooSmall ? ", beyond the lenses" : "")
    }

    private func terms(_ t: CaptureDecider.Terms) -> String {
        String(format: "score %.2f (phone %.2f, sharp %.2f [%.0f%% of best], still %.2f, framing %.1f, eyes %.1f)",
               t.score, t.phone, t.sharp, t.sharpRatio * 100, t.still, t.framing, t.eyes)
    }

    /// The face that belongs to the shot's person (largest one inside a person box).
    nonisolated static func subjectFace(_ shot: Shot?, faces: [FaceSample]) -> FaceSample? {
        guard let shot, !shot.isScene else { return nil }
        let people = shot.subjects.filter { $0.kind == .person }.map { $0.box.insetBy(dx: -0.03, dy: -0.03) }
        guard !people.isEmpty else { return nil }
        return faces
            .filter { face in people.contains { $0.contains(CGPoint(x: face.box.midX, y: face.box.midY)) } }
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
        var guideLine = "Mode: options (\(shots.count))"
        if let s = session {
            let g = s.gyro.gain
            guideLine = String(format: "Mode: guide #%d · %@ · %@ · zoom %.1f× · cue %@ · tracker %.0f ms · gyro gain %.2f/%.2f",
                               s.number, s.lock.status.rawValue, s.locked ? "LOCKED" : "not locked", s.lastZoom,
                               s.cue?.rawValue ?? "-", s.trackerMs, g.x, g.y)
        }
        debugLines = [
            guideLine,
            "Locked in under 3 s: \(guidesLockedFast) of \(guidesEnded) guides · losses \(totalLosses) · refused \(totalRefused)",
            "Hands-free: \(handsFree ? "on" : "off")\(tooHot ? " (paused: hot)" : "") · photos \(autoCaptures)",
            "Decision: \(r.map { "\($0.decision)" } ?? "-") · outline \(Int((r?.meter ?? 0) * 100))%",
            String(format: "Analysis %.0f ms · %d raw · landscape %.2f", analysisMs,
                   observation.candidates.count, observation.landscapeScore),
            String(format: "Turning %.2f rad/s · brightness %.2f · change %.2f/s · shutter %@", snapshot.rotationRate,
                   observation.brightness, observation.frameChange, level.rawValue),
            lightLine()
        ]
    }
}
