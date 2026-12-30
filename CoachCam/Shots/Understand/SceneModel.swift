import Foundation

/// Every model that can read the scene, in one list (Options → "Shot ideas", Compare).
/// Gemini models need the owner's own key and consent; Apple's runs on the phone, offline.
enum SceneModel: String, CaseIterable, Codable, Identifiable, Sendable {
    case flashLite = "gemini-3.5-flash-lite"
    case flash = "gemini-3.8-flash"
    case helium = "gemini-helium"
    case apple = "apple-on-device"

    /// The owner's choice (SPEC v5): Gemini 3.5 Flash-Lite. With no key or no consent the
    /// orchestrator uses Apple's model and says so once.
    static let `default`: SceneModel = .flashLite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flashLite: return "Gemini 3.5 Flash-Lite"
        case .flash: return "Gemini 3.8 Flash"
        case .helium: return "Gemini Helium"
        case .apple: return "Apple (on this phone)"
        }
    }

    /// One line under the title.
    var detail: String {
        switch self {
        case .flashLite: return "Fastest online. Sends one small still to Google."
        case .flash: return "Sharper ideas, a little slower. Sends one small still to Google."
        case .helium: return "Google's newest small model. Sends one small still to Google."
        case .apple: return "Works offline. Nothing leaves the phone."
        }
    }

    var isOnline: Bool { self != .apple }

    /// Gemini `thinkingConfig.thinkingLevel`. 3.8 Flash doesn't accept MINIMAL; LOW is its least.
    var thinkingLevel: String? {
        switch self {
        case .flash: return "LOW"
        case .flashLite, .helium: return "MINIMAL"
        case .apple: return nil
        }
    }
}
