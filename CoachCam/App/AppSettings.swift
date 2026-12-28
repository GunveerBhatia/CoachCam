import Foundation

/// Keys for settings stored with `@AppStorage` (UserDefaults).
enum SettingsKey {
    /// Debug screen switch: the Release 1 smart camera (analysis, shots, frame, hands-free,
    /// faster shutter on motion). Off = the plain camera: no analysis, full photos only.
    static let smartCameraEnabled = "smartCameraEnabled"
    /// Hands-free (shoots by itself). Off for a new user; remembered.
    static let handsFree = "handsFree"
    /// Debug switch: framed photos go to Photos as one item with Revert to the original (on),
    /// or as the full original with the framed copy kept in Klarity (off).
    static let framedWithRevert = "framedWithRevert"
}
