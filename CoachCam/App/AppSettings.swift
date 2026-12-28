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
    /// The short sound when the frame locks (on by default; the silent switch always wins).
    static let lockSound = "lockSound"
    /// How many times the guide has started (the "Follow the line" words show the first 3 times).
    static let guidesStarted = "guidesStarted"
    /// Debug switch: pick › guide › lock (on). Off = previews only, no guiding or zoom.
    static let guideEnabled = "guideEnabled"
}
