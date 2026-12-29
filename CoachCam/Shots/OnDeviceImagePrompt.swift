import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Sends one picture plus text to Apple's on-device model, where this iOS supports images.
/// PLACEHOLDER until the iOS 27 SDK's API is confirmed on CI: says unsupported.
enum OnDeviceImagePrompt {
    static var supported: Bool { false }

    static func respond(instructions: String, text: String, image: CGImage) async throws -> String? {
        nil
    }
}
