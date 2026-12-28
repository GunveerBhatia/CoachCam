import AVFoundation
import UIKit

/// The one moment of feedback when the frame locks: a soft haptic and a short, quiet,
/// original two-note sound (made here in code, no audio files). The sound follows the silent
/// switch and mixes with your music (`.ambient` + `.mixWithOthers`), and can be turned off in
/// Settings.
@MainActor
final class LockFeedback {
    static let shared = LockFeedback()

    private let haptic = UIImpactFeedbackGenerator(style: .soft)
    private var player: AVAudioPlayer?
    private var sessionReady = false

    private init() {}

    /// Call when a guide starts, so the first lock responds instantly.
    func prepare() {
        haptic.prepare()
        if player == nil { player = try? AVAudioPlayer(data: Self.lockSoundData()) }
        player?.prepareToPlay()
    }

    func locked(sound: Bool) {
        haptic.impactOccurred(intensity: 0.9)
        guard sound else { return }
        if !sessionReady {
            do {
                try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                try AVAudioSession.sharedInstance().setActive(true)
                sessionReady = true
            } catch {
                Log.warn("Lock sound: audio session failed: \(error.localizedDescription)")
            }
        }
        if player == nil { player = try? AVAudioPlayer(data: Self.lockSoundData()) }
        player?.volume = 0.35
        player?.currentTime = 0
        player?.play()
    }

    /// Two soft sine notes a fifth apart (about 0.15 s), 16-bit mono WAV.
    static func lockSoundData() -> Data {
        let rate = 44_100
        let notes: [(frequency: Double, start: Double, length: Double)] = [(988, 0, 0.07), (1480, 0.055, 0.1)]
        let total = Int(Double(rate) * 0.17)
        var samples = [Double](repeating: 0, count: total)
        for note in notes {
            let start = Int(note.start * Double(rate)), count = Int(note.length * Double(rate))
            for i in 0..<count where start + i < total {
                let t = Double(i) / Double(rate)
                let attack = min(1, t / 0.004)
                let decay = exp(-t / (note.length * 0.35))
                samples[start + i] += sin(2 * .pi * note.frequency * t) * attack * decay * 0.5
            }
        }
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = total * 2
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVE".utf8)); data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(rate)); append(UInt32(rate * 2))
        append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(bytes))
        for s in samples { append(Int16(max(-1, min(1, s)) * 32_000)) }
        return data
    }
}
