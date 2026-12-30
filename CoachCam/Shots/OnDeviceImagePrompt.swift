import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Sends one picture plus text to Apple's on-device model. Images go in as an `Attachment`
/// (FoundationModels, iOS 27 SDK; confirmed in Xcode 27.1–27.3 on CI). Older iOS: words only.
enum OnDeviceImagePrompt {
    static var supported: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    /// The model's reply, or nil on an iOS without image input. Throws if the model refuses
    /// or fails (the caller then leaves it to the rules).
    static func respond(instructions: String, text: String, image: CGImage) async throws -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 27.0, *) else { return nil }
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond {
            text
            Attachment(image, orientation: .up)
        }
        return response.content
        #else
        return nil
        #endif
    }
}
