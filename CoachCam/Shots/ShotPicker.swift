import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// What a picker is told: the real view with the frames on offer drawn and numbered on it
/// (`ModelSketch`). The options and scene labels are kept for the log and the answer's
/// bounds only; no frame descriptions in words are ever sent (they came back as labels).
struct PickerFacts {
    var options: [ShotOption]
    var sceneLabels: [String]
    var image: CGImage?
}

/// A picker's answer. It may choose one of the numbered frames (0-based), name it (2–4
/// words) and give one tip (at most 6 words). It never gives coordinates.
struct PickerAnswer: Equatable {
    var choice: Int?
    var label: String?
    var tip: String?
}

/// Swappable: the on-device model today; another model could be compared later behind the
/// same protocol.
protocol ShotPicker: AnyObject {
    var name: String { get }
    var isAvailable: Bool { get }
    /// Whether the last answer really came from looking at the image (for the log).
    var lastUsedImage: Bool { get }
    func answer(_ facts: PickerFacts) async -> PickerAnswer?
}

enum PickerText {
    /// Reads "number | label | tip". Anything that doesn't follow the rules is dropped.
    static func parse(_ text: String, count: Int) -> PickerAnswer? {
        guard let line = text.split(whereSeparator: \.isNewline).map(String.init)
            .first(where: { $0.contains("|") }) else { return nil }
        let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'*."))) }
        guard parts.count >= 2 else { return nil }
        var answer = PickerAnswer()
        let digits = parts[0].filter(\.isNumber)
        if let n = Int(digits), n >= 1, n <= count { answer.choice = n - 1 }
        answer.label = cleanLabel(parts[1])
        if parts.count >= 3 { answer.tip = cleanTip(parts[2]) }
        guard answer.choice != nil || answer.label != nil || answer.tip != nil else { return nil }
        return answer
    }

    /// 2–4 plain words, at most 28 characters, first letter capital.
    static func cleanLabel(_ s: String) -> String? {
        let words = s.split(separator: " ").map(String.init)
        guard (2...4).contains(words.count), s.count <= 28,
              s.allSatisfy({ $0.isLetter || $0 == " " || $0 == "'" || $0 == "-" }) else { return nil }
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// At most 6 words, at most 40 characters, no numbers (no coordinates).
    static func cleanTip(_ s: String) -> String? {
        let words = s.split(separator: " ")
        guard (1...6).contains(words.count), s.count <= 40, !s.contains(where: \.isNumber) else { return nil }
        let t = s.prefix(1).uppercased() + s.dropFirst()
        return t
    }
}

/// No model: chooses nothing, names nothing. Everything still works without labels.
final class RuleShotPicker: ShotPicker {
    let name = "rules"
    var isAvailable: Bool { true }
    var lastUsedImage: Bool { false }
    func answer(_ facts: PickerFacts) async -> PickerAnswer? { nil }
}

/// Apple's on-device language model (Apple Intelligence), when this iPhone has it turned on.
/// It looks at the real view with the candidate frames drawn and numbered on it (where this
/// iOS lets the model take images) with no frame descriptions in words (it copied them), and
/// answers "number | label | tip". Without image input (or if the image is refused) it isn't
/// asked at all: the rules decide (logged). It never places a frame.
final class OnDeviceShotPicker: ShotPicker {
    let name = "on-device model"
    private(set) var lastUsedImage = false

    var isAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Why it isn't available (for the log).
    var availabilityNote: String {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available: return "available" + (OnDeviceImagePrompt.supported ? ", takes images" : ", words only on this iOS")
        case .unavailable(let reason): return "unavailable (\(reason))"
        @unknown default: return "unknown"
        }
        #else
        return "not in this iOS"
        #endif
    }

    static let instructions = """
        You help someone take a photo with their phone. You see the camera view with candidate \
        photo frames drawn as yellow boxes, each with a number. Choose the frame a person would \
        want to post: the whole subject with nothing cut off by accident, the surroundings that \
        explain it (where it sits, what it touches, where the light comes from), good light and \
        shadow, lines and balance. A frame filled by one object with no context is worse. \
        Reply with exactly one line: number | label | tip. \
        number: the best frame's number. label: 2 to 4 plain words naming what is really in that \
        frame. tip: at most 6 words telling the photographer one thing to do. No numbers in the tip. \
        Never give positions or coordinates.
        """

    /// What goes with the picture: no frame descriptions, no scene labels, only how many boxes.
    static func imageQuestion(count: Int) -> String {
        "The picture shows \(count) numbered yellow boxes, numbers 1 to \(count). "
            + "Which one would you post? Reply on one line: number | label | tip"
    }

    func answer(_ facts: PickerFacts) async -> PickerAnswer? {
        lastUsedImage = false
        #if canImport(FoundationModels)
        guard isAvailable, !facts.options.isEmpty else { return nil }
        // The picture only: the model copied frame descriptions in words ("an object, in the
        // middle") into its labels (owner, v5), so there is no words-only question any more.
        if let image = facts.image, OnDeviceImagePrompt.supported {
            let question = Self.imageQuestion(count: facts.options.count)
            do {
                if let text = try await OnDeviceImagePrompt.respond(instructions: Self.instructions, text: question, image: image) {
                    lastUsedImage = true
                    return PickerText.parse(text, count: facts.options.count)
                }
            } catch {
                Log.warn("On-device picker didn't take the image (\(error.localizedDescription)); rules decide")
                return nil
            }
        }
        let why = facts.image == nil ? "no picture" : (OnDeviceImagePrompt.supported ? "no answer" : "no image input on this iOS")
        Log.info("[UNDERSTAND] on-device picker not asked (\(why)); rules decide")
        return nil
        #else
        return nil
        #endif
    }
}
