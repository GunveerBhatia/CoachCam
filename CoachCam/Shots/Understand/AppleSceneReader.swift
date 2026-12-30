import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Reads the scene on the phone. Swappable so tests can stand in for Apple's model.
protocol SceneReader: Sendable {
    var isAvailable: Bool { get }
    /// A validated reading, or nil (no model, no image input on this iOS, refused, or the
    /// answer broke the rules). Then the rules carry on alone.
    func read(still: CGImage) async -> SceneReading?
}

/// Apple's on-device model (Apple Intelligence) with guided generation. It gets the picture
/// only: no frame descriptions, no scene labels (it copies words it's given). On an iOS whose
/// model can't take images it returns nil instead of guessing from words.
struct AppleSceneReader: SceneReader {
    var isAvailable: Bool {
        #if canImport(FoundationModels)
        guard OnDeviceImagePrompt.supported else { return false }
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    static let instructions = """
        You are a photographer next to the user. You see their camera view. Say what is HAPPENING \
        in plain exact words. Never use vague words: object, thing, item, detail, person, people, \
        scene, image, photo, picture, stuff. Never guess names or brands.
        """

    static let prompt = """
        caption: 2 to 5 exact words naming who or what and the action, like "Woman reading menu" or \
        "Papaya on a plate". mustKeep: things that must stay in frame for the photo to make sense. \
        ideas: 3 or 4 clearly different shots using close, medium and wide. Each name is 2 or 3 words. \
        Each tip is one short step the person can do now with a phone (step left, crouch, wait for \
        them to look up); no gear, no editing.
        """

    func read(still: CGImage) async -> SceneReading? {
        #if canImport(FoundationModels)
        guard #available(iOS 27.0, *), isAvailable else { return nil }
        let start = Date()
        do {
            let session = LanguageModelSession(instructions: Self.instructions)
            let response = try await session.respond(generating: AppleSceneAnswer.self) {
                Self.prompt
                Attachment(still, orientation: .up)
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let reading = SceneValidator.validate(response.content.raw, source: .apple, ms: ms)
            if reading == nil { Log.info("[UNDERSTAND] apple answer broke the rules (\(ms) ms); rules only") }
            return reading
        } catch {
            Log.warn("[UNDERSTAND] apple reader failed: \(error.localizedDescription)")
            return nil
        }
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
@Generable
struct AppleSceneAnswer {
    @Guide(description: "2 to 5 exact words naming who or what and the action")
    var caption: String
    @Guide(description: "Who or what the photo is about, in a few words")
    var subject: String
    @Guide(description: "What they are doing, in a few words")
    var action: String
    @Guide(description: "Where it is, in a few words")
    var setting: String
    @Guide(description: "Up to 4 things that must stay in frame, each 1 to 3 words", .maximumCount(4))
    var mustKeep: [String]
    @Guide(description: "3 or 4 clearly different shots", .count(3...4))
    var ideas: [AppleSceneIdea]
}

extension AppleSceneAnswer {
    var raw: RawSceneReading {
        RawSceneReading(caption: caption, subject: subject, action: action, setting: setting, mustKeep: mustKeep,
                        ideas: ideas.map { RawSceneReading.RawIdea(name: $0.name, distance: $0.distance, height: $0.height, tip: $0.tip) })
    }
}

@Generable
struct AppleSceneIdea {
    @Guide(description: "2 or 3 words")
    var name: String
    @Guide(description: "How far the shot is", .anyOf(["close", "medium", "wide"]))
    var distance: String
    @Guide(description: "Camera height", .anyOf(["low", "chest", "eye", "high"]))
    var height: String
    @Guide(description: "One short step to do now with a phone")
    var tip: String
}
#endif
