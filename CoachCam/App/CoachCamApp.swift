import SwiftUI

/// App entry point. Always opens to Shoot.
@main
struct CoachCamApp: App {
    /// Under unit tests the app is only a host: no camera, no cleanup.
    private let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
        Metrics.shared.appDidInit()
        LogStore.installCrashHandler()
        Log.info("App launched — \(AppVersion.full) — \(ProvisioningInfo.summary)")
        if !isRunningTests { Cleanup.runOnce() }
    }

    var body: some Scene {
        WindowGroup {
            if isRunningTests {
                Color.black
            } else if let demo = DemoScreens.requested {
                DemoScreens.view(demo)
                    .tint(Theme.ink)
                    .preferredColorScheme(.dark)
            } else {
                RootView()
                    .preferredColorScheme(.dark)
            }
        }
    }
}
