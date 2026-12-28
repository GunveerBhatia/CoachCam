import Foundation

/// Decides, frame by frame, whether Auto should take a photo now.
///
/// Captures only when all of these hold for `holdTime` seconds:
/// one clear subject · phone steady · subject not moving fast · sharp (close to the sharpest
/// recent moment) · well composed · eyes open (people) · at least `cooldown` seconds since the
/// last photo · not a near-duplicate of the last photo.
///
/// Manual shots count too (`recordCapture`), so Auto won't fire right after you did.
/// Pure logic, covered by unit tests.
struct AutoCaptureDecider {
    struct Config {
        var cooldown = 3.0
        var holdTime = 0.35
        var maxRotationRate = 0.12        // rad/s (gyro)
        var maxSubjectSpeed = 0.12        // frame widths per second
        var sharpRatio = 0.75             // of the sharpest moment in the last `sharpWindow` s
        var sharpWindow = 2.0
        var minSharpness = 5.0
        var minComposition = 0.6
        var duplicateDistance = 10        // fingerprint bits
    }

    enum Reason: String, Equatable {
        case paused = "paused"
        case noClearSubject = "no clear subject"
        case cooldown = "waiting between photos"
        case notSteady = "phone moving"
        case subjectMoving = "subject moving"
        case notSharp = "not sharp"
        case composition = "composition"
        case eyesClosed = "eyes closed"
        case duplicate = "same as last photo"
        case holding = "holding"
    }

    enum Decision: Equatable {
        case capture
        case wait(Reason)
    }

    struct Inputs {
        var time: Double
        var state: AutoSubjectState
        var rotationRate: Double
        var sharpness: Double
        var composition: Double
        var fingerprint: UInt64
        var paused = false
    }

    var config = Config()
    private(set) var lastCaptureTime: Double?
    private(set) var lastFingerprint: UInt64?
    private var readySince: Double?
    private var sharpHistory: [(time: Double, value: Double)] = []

    init(config: Config = Config()) {
        self.config = config
    }

    /// Call for every photo taken (auto or manual).
    mutating func recordCapture(time: Double, fingerprint: UInt64) {
        lastCaptureTime = time
        lastFingerprint = fingerprint
        readySince = nil
    }

    mutating func evaluate(_ input: Inputs) -> Decision {
        sharpHistory.append((input.time, input.sharpness))
        sharpHistory.removeAll { input.time - $0.time > config.sharpWindow }

        let decision = check(input)
        if decision == .wait(.holding) || decision == .capture {
            // All conditions met: wait out the hold time first.
            let since = readySince ?? input.time
            readySince = since
            if input.time - since >= config.holdTime {
                recordCapture(time: input.time, fingerprint: input.fingerprint)
                return .capture
            }
            return .wait(.holding)
        }
        readySince = nil
        return decision
    }

    private func check(_ input: Inputs) -> Decision {
        if input.paused { return .wait(.paused) }
        guard let subject = input.state.clearSubject else { return .wait(.noClearSubject) }
        if let last = lastCaptureTime, input.time - last < config.cooldown { return .wait(.cooldown) }
        if input.rotationRate > config.maxRotationRate { return .wait(.notSteady) }
        if subject.speed > config.maxSubjectSpeed { return .wait(.subjectMoving) }
        let best = sharpHistory.map(\.value).max() ?? 0
        if input.sharpness < config.minSharpness || input.sharpness < best * config.sharpRatio { return .wait(.notSharp) }
        if input.composition < config.minComposition { return .wait(.composition) }
        if subject.kind == .person && subject.eyesOpen == false { return .wait(.eyesClosed) }
        if let last = lastFingerprint, ImageMetrics.distance(last, input.fingerprint) <= config.duplicateDistance {
            return .wait(.duplicate)
        }
        return .wait(.holding)
    }
}
