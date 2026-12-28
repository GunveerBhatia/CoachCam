import CoreGraphics

/// Hands-free: decides, frame by frame, when to take the photo.
///
/// One readiness score per frame:
///   score = (0.35 × phone steady + 0.30 × sharp + 0.35 × subject still) × framing × eyes
/// - phone steady: 1 at ≤0.05 rad/s, 0 at ≥0.25 rad/s (gyro).
/// - sharp: this subject's sharpness ÷ its own best of the last 2 s, measured on a similar-size
///   area (like with like). 0 at 0.4, 1 at 0.8.
/// - subject still: movement in subject heights per second. 1 at ≤0.15, 0 at ≥0.6. Weighted
///   enough that a person walking at a normal pace (≥0.6) never reaches 0.7.
/// - framing: 0.5 when a head is cut by the frame; nothing else is penalised.
/// - eyes: 0.5 while eyes are clearly closed, ignored after 2 s of waiting (slows, never blocks).
///
/// The score fills a meter instead of needing every frame to pass: at ≥0.7 it fills in 0.6 s,
/// between 0.5 and 0.7 it drains slowly (1.2 s), below 0.5 faster (0.6 s). Full = take the photo.
/// Hard stops empty it: the phone moving fast (>0.5 rad/s), heavy blur (sharpness below 0.35
/// of its best on two frames in a row), a face too dark to shoot, and phone movement that
/// would smear during this light's (slow) shutter time.
///
/// Repeats: after a photo, the same scene (centre moved <0.08, size within 20%,
/// fingerprint within 10 bits) may be taken again after 4 s, once more 15 s later, then not
/// until something changes. Any real change re-arms at once (after a 1 s pause).
/// Manual photos count too (`recordCapture`).
///
/// Pure logic, covered by unit tests.
struct CaptureDecider {
    struct Config {
        var phoneGood = 0.05, phoneBad = 0.25, phoneStop = 0.5
        var sharpBad = 0.4, sharpGood = 0.8, sharpStop = 0.35
        var sharpWindow = 2.0
        var sharpAreaTolerance = 0.25
        var stillGood = 0.15, stillBad = 0.6
        var phoneWeight = 0.35, sharpWeight = 0.30, stillWeight = 0.35
        var fireAt = 0.7, keepAbove = 0.5
        var fillTime = 0.6, slowDrainTime = 1.2, fastDrainTime = 0.6
        var headCutFactor = 0.5, eyesClosedFactor = 0.5, ignoreEyesAfter = 2.0
        var pauseAfterCapture = 1.0
        /// Hard stop: phone turning × shutter time above this (radians of smear during the
        /// exposure, ≈ 7 pixels on the main camera) — in low light a slow shutter blurs even
        /// small movements.
        var maxSmear = 0.004
        var sameCenter: CGFloat = 0.08, sameSize: CGFloat = 0.2, sameFingerprint = 10
        /// Waits before repeating an unchanged scene: 1st repeat, 2nd repeat. Then never.
        var repeatWaits = [4.0, 15.0]
    }

    struct Inputs {
        var time: Double
        /// nil = nothing to shoot.
        var shotID: String?
        var subjectID: Int = 0
        var focus: CGRect = .zero
        var speed: Double = 0
        var eyesClosed = false
        var headCut = false
        var rotationRate: Double = 0
        var sharpness: Double = 0
        var fingerprint: UInt64 = 0
        /// Hands-free off, app not active, phone too hot…
        var paused = false
        /// The subject's face is too dark to be worth a photo ("Find more light").
        var faceTooDark = false
        /// The camera's current shutter time (seconds); 0 = unknown.
        var exposureDuration: Double = 0
        /// Face exposure is still adjusting: hold (don't fill, don't empty).
        var exposureSettling = false
    }

    struct Terms: Equatable {
        var phone = 0.0, sharp = 0.0, sharpRatio = 1.0, still = 0.0, framing = 1.0, eyes = 1.0, score = 0.0

        /// The weakest part, in plain words, for the log and the hint.
        var weakest: String {
            if framing < 1 { return "head cut by the frame" }
            if eyes < 1 { return "eyes closed" }
            let parts = [("phone moving", phone), ("not sharp", sharp), ("subject moving", still)]
            return parts.min { $0.1 < $1.1 }!.0
        }
    }

    enum Reason: String, Equatable {
        case paused = "hands-free off"
        case noShot = "no subject"
        case justTook = "just took one"
        case sameScene = "same as last photo"
        case phoneFast = "phone moving fast"
        case tooDark = "face too dark"
        case wouldSmear = "phone moving for this light"
        case settling = "exposure settling"
        case blurry = "blurry"
        case filling = "filling"
    }

    enum Decision: Equatable {
        case capture
        case wait(Reason)
    }

    struct Result: Equatable {
        var decision: Decision
        /// 0–1, shown as the outline filling.
        var meter: Double
        var terms: Terms
        /// How long it's been trying (for the hint). 0 when not trying.
        var waiting: Double
        /// On a capture: 0 = a new scene, 1–2 = a repeat of the same scene.
        var repeatNumber = 0
    }

    private struct LastCapture {
        var time: Double
        var shotID: String?
        var focus: CGRect
        var fingerprint: UInt64
        var repeats: Int
    }

    var config = Config()
    private(set) var meter = 0.0
    private var lastTime: Double?
    private var trySince: Double?
    private var blurFrames = 0
    private var last: LastCapture?
    private var sharpHistory: [(time: Double, value: Double, area: Double, subject: Int)] = []

    init(config: Config = Config()) {
        self.config = config
    }

    mutating func reset() {
        meter = 0
        lastTime = nil
        trySince = nil
        blurFrames = 0
        sharpHistory.removeAll()
    }

    /// Call for every photo taken (hands-free or manual).
    mutating func recordCapture(time: Double, shotID: String?, focus: CGRect, fingerprint: UInt64) {
        let same = shotID != nil && last.map { isSame($0, shotID: shotID, focus: focus, fingerprint: fingerprint) } ?? false
        let repeats = same ? (last?.repeats ?? 0) + 1 : 0
        last = LastCapture(time: time, shotID: shotID, focus: focus, fingerprint: fingerprint, repeats: repeats)
        meter = 0
        trySince = nil
    }

    mutating func evaluate(_ input: Inputs) -> Result {
        let dt = min(max(input.time - (lastTime ?? (input.time - 0.125)), 0), 0.25)
        lastTime = input.time

        guard let shotID = input.shotID else {
            reset(keepingClock: input.time)
            return Result(decision: .wait(.noShot), meter: 0, terms: Terms(), waiting: 0)
        }

        let terms = score(input)
        guard !input.paused else {
            meter = 0
            trySince = nil
            return Result(decision: .wait(.paused), meter: 0, terms: terms, waiting: 0)
        }

        if let last {
            if input.time - last.time < config.pauseAfterCapture {
                meter = 0
                return Result(decision: .wait(.justTook), meter: 0, terms: terms, waiting: 0)
            }
            if isSame(last, shotID: shotID, focus: input.focus, fingerprint: input.fingerprint) {
                let allowed = last.repeats < config.repeatWaits.count
                    && input.time - last.time >= config.repeatWaits[last.repeats]
                if !allowed {
                    meter = 0
                    trySince = nil
                    return Result(decision: .wait(.sameScene), meter: 0, terms: terms, waiting: 0)
                }
            }
        }

        let since = trySince ?? input.time
        trySince = since
        let waiting = input.time - since

        // Hard stops.
        blurFrames = terms.sharpRatio < config.sharpStop ? blurFrames + 1 : 0
        if input.faceTooDark {
            meter = 0
            return Result(decision: .wait(.tooDark), meter: 0, terms: terms, waiting: waiting)
        }
        if input.rotationRate * input.exposureDuration > config.maxSmear {
            meter = 0
            return Result(decision: .wait(.wouldSmear), meter: 0, terms: terms, waiting: waiting)
        }
        if input.rotationRate > config.phoneStop {
            meter = 0
            return Result(decision: .wait(.phoneFast), meter: 0, terms: terms, waiting: waiting)
        }
        if blurFrames >= 2 {
            meter = 0
            return Result(decision: .wait(.blurry), meter: 0, terms: terms, waiting: waiting)
        }
        if input.exposureSettling {
            return Result(decision: .wait(.settling), meter: meter, terms: terms, waiting: waiting)
        }

        var final = terms
        if input.eyesClosed && waiting >= config.ignoreEyesAfter { final.eyes = 1 }
        final.score = (config.phoneWeight * final.phone + config.sharpWeight * final.sharp
                       + config.stillWeight * final.still) * final.framing * final.eyes

        if final.score >= config.fireAt {
            meter += dt / config.fillTime
        } else if final.score >= config.keepAbove {
            meter -= dt / config.slowDrainTime
        } else {
            meter -= dt / config.fastDrainTime
        }
        meter = min(max(meter, 0), 1)

        if meter >= 1 - 1e-9 {
            recordCapture(time: input.time, shotID: shotID, focus: input.focus, fingerprint: input.fingerprint)
            return Result(decision: .capture, meter: 1, terms: final, waiting: waiting, repeatNumber: last?.repeats ?? 0)
        }
        return Result(decision: .wait(.filling), meter: meter, terms: final, waiting: waiting)
    }

    // MARK: Parts

    private mutating func score(_ input: Inputs) -> Terms {
        var t = Terms()
        t.phone = ramp(input.rotationRate, good: config.phoneGood, bad: config.phoneBad)
        t.still = ramp(input.speed, good: config.stillGood, bad: config.stillBad)

        // Sharpness against this subject's own recent best, on a similar-size area.
        let area = Double(input.focus.area)
        sharpHistory.append((input.time, input.sharpness, area, input.subjectID))
        sharpHistory.removeAll { input.time - $0.time > config.sharpWindow }
        let comparable = sharpHistory.filter {
            $0.subject == input.subjectID && (area <= 0 || abs($0.area / area - 1) <= config.sharpAreaTolerance)
        }
        let best = comparable.map(\.value).max() ?? 0
        t.sharpRatio = best > 0 ? input.sharpness / best : 1
        t.sharp = ramp(t.sharpRatio, good: config.sharpGood, bad: config.sharpBad, higherIsBetter: true)

        t.framing = input.headCut ? config.headCutFactor : 1
        t.eyes = input.eyesClosed ? config.eyesClosedFactor : 1
        t.score = (config.phoneWeight * t.phone + config.sharpWeight * t.sharp + config.stillWeight * t.still)
            * t.framing * t.eyes
        return t
    }

    private func isSame(_ last: LastCapture, shotID: String?, focus: CGRect, fingerprint: UInt64) -> Bool {
        // Not keyed on the shot id: a still subject that's briefly lost comes back with a new id,
        // and must still count as the same scene.
        let moved = last.focus.center.distance(to: focus.center)
        let lastArea = max(last.focus.area, 0.0001)
        let sizeChange = abs(focus.area / lastArea - 1)
        return moved < config.sameCenter
            && sizeChange <= config.sameSize
            && ImageMetrics.distance(last.fingerprint, fingerprint) <= config.sameFingerprint
    }

    private mutating func reset(keepingClock time: Double) {
        meter = 0
        trySince = nil
        blurFrames = 0
        lastTime = time
    }

    /// 1 when `value` is at or better than `good`, 0 at or worse than `bad`, linear between.
    private func ramp(_ value: Double, good: Double, bad: Double, higherIsBetter: Bool = false) -> Double {
        let t = higherIsBetter ? (value - bad) / (good - bad) : (bad - value) / (bad - good)
        return min(max(t, 0), 1)
    }
}

extension CaptureDecider.Inputs {
    /// The decider's inputs for a shot (the same wiring the camera uses and the tests replay).
    static func make(shot: Shot?, time: Double, rotationRate: Double, sharpness: Double,
                     fingerprint: UInt64, paused: Bool, faceTooDark: Bool = false,
                     exposureDuration: Double = 0, exposureSettling: Bool = false) -> CaptureDecider.Inputs {
        var input = CaptureDecider.Inputs(time: time, shotID: shot?.id)
        if let shot {
            input.subjectID = shot.main.id
            input.focus = shot.focus
            input.speed = shot.subjects.map(\.speed).max() ?? 0
            input.eyesClosed = shot.subjects.contains { $0.kind == .person && $0.eyesOpen == false }
            // A head touching the top of what gets saved is cut.
            input.headCut = shot.subjects.contains { s in
                s.kind == .person && s.box.minY <= (shot.frame?.minY ?? 0) + 0.005
            }
        }
        input.rotationRate = rotationRate
        input.sharpness = sharpness
        input.fingerprint = fingerprint
        input.paused = paused
        input.faceTooDark = faceTooDark
        input.exposureDuration = exposureDuration
        input.exposureSettling = exposureSettling
        return input
    }
}
