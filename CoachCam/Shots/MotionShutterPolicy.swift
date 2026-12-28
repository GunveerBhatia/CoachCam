import Foundation

/// When things move, ask the camera for faster shutter speeds (less blur, a bit more noise).
/// Uses hysteresis so it doesn't flip back and forth, and never in dim light, where a
/// faster shutter would only make the photo dark and noisy.
/// Pure logic, covered by unit tests.
struct MotionShutterPolicy {
    enum Level: String, Equatable {
        case normal, fast, faster

        /// Longest exposure allowed, in seconds (nil = camera decides).
        var maxExposure: Double? {
            switch self {
            case .normal: return nil
            case .fast: return 1.0 / 125
            case .faster: return 1.0 / 250
            }
        }
    }

    struct Config {
        var fastOn = 0.25, fastOff = 0.15
        var fasterOn = 0.6, fasterOff = 0.4
        var minBrightness = 0.18
    }

    var config = Config()
    private(set) var level: Level = .normal

    init(config: Config = Config()) {
        self.config = config
    }

    /// `motion`: combined phone + subject motion (roughly 0 = still, 1 = fast).
    mutating func update(motion: Double, brightness: Double) -> Level {
        guard brightness >= config.minBrightness else {
            level = .normal
            return level
        }
        switch level {
        case .normal:
            if motion >= config.fasterOn { level = .faster } else if motion >= config.fastOn { level = .fast }
        case .fast:
            if motion >= config.fasterOn { level = .faster } else if motion < config.fastOff { level = .normal }
        case .faster:
            if motion < config.fastOff { level = .normal } else if motion < config.fasterOff { level = .fast }
        }
        return level
    }
}

/// How hard analysis may work at each heat level.
enum ThermalPolicy {
    /// `state`: ProcessInfo.ThermalState raw value (0 nominal … 3 critical).
    static func analysisRate(thermalState state: Int) -> Double {
        switch state {
        case 0: return 8
        case 1: return 5
        case 2: return 2
        default: return 0
        }
    }

    /// The 1-second frame memory is switched off when the phone is hot.
    static func frameMemoryAllowed(thermalState state: Int) -> Bool { state <= 1 }

    /// Auto capture pauses when the phone is critically hot.
    static func autoAllowed(thermalState state: Int) -> Bool { state <= 2 }
}
