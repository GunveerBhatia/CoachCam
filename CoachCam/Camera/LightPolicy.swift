import CoreGraphics
import Foundation

/// What the camera's auto-exposure is doing right now (read from the device).
struct ExposureReading: Equatable {
    var iso: Double
    /// Shutter time in seconds.
    var duration: Double
    var maxISO: Double
    /// How far the current exposure is from what auto-exposure wants, in EV (negative =
    /// darker than wanted, e.g. because the shutter is capped and ISO is at its limit).
    var targetOffset: Double = 0
    /// The exposure bias in EV (ours from face metering, or 0).
    var bias: Double = 0

    /// ISO × shutter time: how much light the camera needs to gather. Higher = darker scene.
    /// Unlike picture brightness this doesn't change when auto-exposure brightens the picture,
    /// and it stays the same when the shutter is capped (auto-exposure trades shutter time for
    /// ISO), so turning the cap on or off can't move it and make the cap flicker.
    var lightNeed: Double { iso * duration }
}

/// Decides from the camera's REAL ISO and shutter time (not picture brightness):
/// - `dim`: low light. Photos use `.quality` processing and fast capture is off (a slightly
///   slower shot that gathers more light and keeps detail). Good light keeps the fast path.
/// - `capAllowed`: whether the motion shutter cap may be used at all. Only in good light;
///   never in low light, and dropped at once if the picture can't reach its exposure.
///
/// Both use hysteresis plus a minimum hold time, so they can't flip back and forth.
/// Reference points for `lightNeed` (ISO × seconds): sunny outdoors ≈ 0.03, bright office
/// ≈ 3 (ISO 200, 1/60 s), dim living room ≈ 25 (ISO 800, 1/30 s), very dark ≈ 130.
///
/// Pure logic, covered by unit tests.
struct LightPolicy {
    struct Config {
        var dimOn = 10.0, dimOff = 6.0
        var capOn = 2.0, capOff = 4.0
        /// The cap is dropped at once if ISO reaches this share of the maximum, or the
        /// picture is this many EV darker than auto-exposure wants.
        var capPanicISOShare = 0.6, capPanicOffset = -0.7
        /// Seconds a state must hold before it may change again.
        var minHold = 1.5
    }

    struct State: Equatable {
        var dim = false
        var capAllowed = false
    }

    var config = Config()
    private(set) var state = State()
    private var dimChanged = -Double.infinity
    private var capChanged = -Double.infinity

    init(config: Config = Config()) {
        self.config = config
    }

    mutating func reset() {
        state = State()
        dimChanged = -.infinity
        capChanged = -.infinity
    }

    mutating func update(_ r: ExposureReading, time: Double) -> State {
        let need = r.lightNeed

        // Low light.
        if time - dimChanged >= config.minHold {
            if !state.dim && need >= config.dimOn { state.dim = true; dimChanged = time }
            else if state.dim && need <= config.dimOff { state.dim = false; dimChanged = time }
        }

        // Motion cap: never in low light; off at once if the picture can't be exposed.
        let panic = r.iso >= config.capPanicISOShare * r.maxISO || r.targetOffset <= config.capPanicOffset
        if state.capAllowed {
            if state.dim || panic || need >= config.capOff {
                state.capAllowed = false
                capChanged = time
            }
        } else if time - capChanged >= config.minHold, !state.dim, !panic, need <= config.capOn {
            state.capAllowed = true
            capChanged = time
        }
        return state
    }
}

/// Meters for the face when a person is the subject: raises the exposure (bias, in EV) until
/// the face is bright enough, within safe limits, even if a lamp behind them clips. Returns to
/// normal when the face has been gone for a moment. An exposure you set by tapping wins.
///
/// Works as a slow feedback loop on the preview: the face brightness it measures already
/// includes the bias, so it steps toward the target and stops inside a dead band (no hunting).
///
/// Pure logic, covered by unit tests.
struct FaceExposurePolicy {
    struct Config {
        /// Face brightness (0–1, preview luma) to aim for, and the band where nothing changes.
        var target = 0.42
        var deadBandEV = 0.3
        /// Most the bias may rise (EV). Less in low light, where it only adds noise.
        var maxBias = 2.0, maxBiasDim = 1.0
        /// Largest step per update (EV); updates come about 8 times a second.
        var maxStep = 0.25
        /// Preview luma is gamma-encoded: about 2.2 EV per doubling of luma.
        var gamma = 2.2
        var lostAfter = 1.0
        /// Hands-free: a face darker than this for `tooDarkAfter` seconds is too dark to shoot.
        var tooDarkLuma = 0.18, tooDarkAfter = 1.0
        /// Seconds after the last bias change before the exposure counts as settled.
        var settleTime = 0.4
    }

    struct Output: Equatable {
        /// Exposure bias to apply (EV, ≥ 0).
        var bias: Double
        /// Meter at the face (upright 0–1), or nil = the camera's normal metering.
        var meterPoint: CGPoint?
        var faceTooDark: Bool
        /// The bias moved in the last moment: the exposure is still settling (hands-free waits
        /// so it doesn't shoot a face that's still dark).
        var settling = false
    }

    var config = Config()
    private(set) var bias = 0.0
    /// You tapped to set exposure: face metering stays off until `release()`.
    private(set) var userOwnsExposure = false
    private var lastFaceTime = -Double.infinity
    private var lastFacePoint: CGPoint?
    private var darkSince: Double?
    private var lastBiasChange = -Double.infinity

    init(config: Config = Config()) {
        self.config = config
    }

    /// You tapped to focus/expose: your exposure wins.
    mutating func userTapped() {
        userOwnsExposure = true
        bias = 0
        darkSince = nil
    }

    /// Camera flipped, app left, or the scene changed: back to automatic.
    mutating func release() {
        userOwnsExposure = false
        bias = 0
        lastBiasChange = -.infinity
        lastFacePoint = nil
        lastFaceTime = -.infinity
        darkSince = nil
    }

    /// `faceLuma`/`faceCenter`: the subject's face this frame (nil = no face of a person subject).
    mutating func update(faceLuma: Double?, faceCenter: CGPoint?, time: Double, dim: Bool) -> Output {
        let limit = dim ? config.maxBiasDim : config.maxBias
        guard !userOwnsExposure else {
            return Output(bias: 0, meterPoint: nil, faceTooDark: tooDark(faceLuma, time: time))
        }
        if let luma = faceLuma, let center = faceCenter {
            lastFaceTime = time
            lastFacePoint = center
            let errorEV = config.gamma * log2(config.target / max(luma, 0.01))
            let before = bias
            if abs(errorEV) > config.deadBandEV {
                // Brighter only for a dark face; bring the bias back down if it overshoots.
                let step = min(max(errorEV * 0.5, -config.maxStep), config.maxStep)
                bias = min(max(bias + step, 0), limit)
            }
            bias = min(bias, limit)
            if abs(bias - before) > 0.001 { lastBiasChange = time }
            return Output(bias: bias, meterPoint: center, faceTooDark: tooDark(luma, time: time),
                          settling: time - lastBiasChange < config.settleTime)
        }
        darkSince = nil
        if time - lastFaceTime >= config.lostAfter {
            bias = 0
            lastFacePoint = nil
            return Output(bias: 0, meterPoint: nil, faceTooDark: false)
        }
        return Output(bias: min(bias, limit), meterPoint: lastFacePoint, faceTooDark: false)
    }

    private mutating func tooDark(_ luma: Double?, time: Double) -> Bool {
        guard let luma, luma < config.tooDarkLuma else {
            darkSince = nil
            return false
        }
        let since = darkSince ?? time
        darkSince = since
        return time - since >= config.tooDarkAfter
    }
}
