import SwiftUI

/// Near-black, warm white, no accent colour.
enum Theme {
    /// The background (near-black).
    static let background = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255)
    /// Text and marks (warm white).
    static let ink = Color(red: 0xF6 / 255, green: 0xF3 / 255, blue: 0xEE / 255)
    /// Secondary text.
    static let dim = Color(red: 0xA5 / 255, green: 0xA1 / 255, blue: 0x9B / 255)
    /// Empty wells (no photo yet).
    static let soft = Color(red: 0x1D / 255, green: 0x1D / 255, blue: 0x1F / 255)
    /// The options drawer.
    static let sheet = Color(red: 0x19 / 255, green: 0x19 / 255, blue: 0x1B / 255)
    static let chipBackground = Color.black.opacity(0.45)
}
