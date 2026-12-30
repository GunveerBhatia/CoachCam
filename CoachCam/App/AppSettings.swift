import Foundation

/// Keys for settings stored with `@AppStorage` (UserDefaults).
enum SettingsKey {
    /// Debug screen switch: Find the shot (analysis, frames, guide). Off = the plain camera:
    /// no analysis, full photos only.
    static let smartCameraEnabled = "smartCameraEnabled"
    /// Debug switch: framed photos go to Photos as one item with Revert to the original (on),
    /// or as the full original with the framed copy kept in Klarity (off).
    static let framedWithRevert = "framedWithRevert"
    /// Options drawer: tips from the coach (on by default).
    static let coaching = "coaching"
    /// Options drawer: watch each edit happen (Darkroom).
    static let showEdit = "showEdit"
    /// Options drawer: thirds grid over the camera.
    static let grid = "grid"
    /// Options drawer: the short sounds (the silent switch always wins).
    static let sounds = "sounds"
    /// Options drawer: in Auto, save only the best of the set.
    static let saveBestOnly = "saveBestOnly"
    /// Auto (true) or Manual (false).
    static let autoMode = "autoMode"
    /// Debug switch: Scene reading (Gemini/Apple) on (default). Off = build 63: the old picker
    /// with the picture, no SceneUnderstanding call at all.
    static let sceneReading = "sceneReadingEnabled"
}
