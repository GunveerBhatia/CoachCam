import SwiftUI

/// The app's top level. Always opens to Shoot.
/// The Color (M5) and Layout (M6) areas are added here as they're built.
struct RootView: View {
    var body: some View {
        ShootScreen()
            .tint(Theme.ink)   // No system blue anywhere.
    }
}
