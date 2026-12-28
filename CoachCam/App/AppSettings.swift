import Foundation

/// Keys for settings stored with `@AppStorage` (UserDefaults).
enum SettingsKey {
    /// "auto" or "guide"; remembered between launches. Default: auto.
    static let shootMode = "shootMode"
    /// Debug screen switch: everything M2 adds (Auto, analysis, frame memory, faster shutter
    /// on motion). Off = behaves like M1.
    static let autoFeaturesEnabled = "autoFeaturesEnabled"
}
