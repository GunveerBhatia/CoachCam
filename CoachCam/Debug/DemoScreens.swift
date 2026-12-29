import SwiftUI
import UIKit

/// Screens for CI screenshots in the Simulator (no camera there). Launched with
/// `-demo shoot|drawer|results|darkroom|library`. Uses a drawn sample photo (no real photos).
enum DemoScreens {
    static var requested: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// A drawn scene: evening sky, a bright window of light top right, a person, darker ground.
    static func samplePhoto() -> UIImage {
        let size = CGSize(width: 1200, height: 1600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            let colors = [UIColor(red: 0.45, green: 0.55, blue: 0.72, alpha: 1).cgColor,
                          UIColor(red: 0.85, green: 0.7, blue: 0.55, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 1000), options: [])
            }
            UIColor(red: 0.99, green: 0.96, blue: 0.88, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 880, y: 120, width: 200, height: 200))
            UIColor(red: 0.22, green: 0.2, blue: 0.17, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 1150, width: 1200, height: 450))
            UIColor(red: 0.2, green: 0.25, blue: 0.42, alpha: 1).setFill()
            c.fill(CGRect(x: 430, y: 760, width: 340, height: 560))
            UIColor(red: 0.62, green: 0.42, blue: 0.30, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 510, y: 560, width: 180, height: 220))
            UIColor(red: 0.1, green: 0.08, blue: 0.07, alpha: 1).setFill()
            c.fillEllipse(in: CGRect(x: 500, y: 530, width: 200, height: 110))
        }
    }

    @MainActor @ViewBuilder
    static func view(_ name: String) -> some View {
        let photo = samplePhoto()
        let data = photo.jpegData(compressionQuality: 0.9)
        switch name {
        case "drawer":
            DemoDrawer()
        case "results":
            ResultsView(data: data, image: photo, store: PhotoStore.live(), status: "Saved to Photos") {}
        case "darkroom":
            DemoDarkroom(data: data, photo: photo)
        case "library":
            DemoLibrary(photo: photo)
        default:
            ShootScreen()
        }
    }
}

private struct DemoDrawer: View {
    @StateObject private var camera = CameraService()
    @State private var find = FindCamera()

    var body: some View {
        Theme.background.ignoresSafeArea()
            .sheet(isPresented: .constant(true)) {
                OptionsDrawer(camera: camera, find: find, openSettings: {})
            }
    }
}

private struct DemoDarkroom: View {
    @StateObject private var session: EditSession

    init(data: Data?, photo: UIImage) {
        _session = StateObject(wrappedValue: EditSession(data: data, fallback: photo))
    }

    var body: some View {
        Group {
            if session.ready {
                DarkroomView(session: session) {}
            } else {
                Theme.background.ignoresSafeArea()
            }
        }
        .task { await session.load() }
    }
}

/// The library with a few sample photos kept in a scratch folder (one Auto set of three).
private struct DemoLibrary: View {
    let photo: UIImage
    @StateObject private var store = PhotoStore(
        directory: FileManager.default.temporaryDirectory.appendingPathComponent("demo-library-\(UUID().uuidString)/Unsaved Photos"),
        library: DemoPhotos())
    @State private var ready = false

    var body: some View {
        Group {
            if ready {
                LibraryView(store: store) {}
            } else {
                Theme.background.ignoresSafeArea()
            }
        }
        .task {
            for i in 0..<5 {
                let tinted = UIGraphicsImageRenderer(size: photo.size).image { _ in
                    photo.draw(at: .zero)
                    UIColor(hue: CGFloat(i) / 5, saturation: 0.5, brightness: 0.9, alpha: 0.18).setFill()
                    UIRectFillUsingBlendMode(CGRect(origin: .zero, size: photo.size), .normal)
                }
                if let data = tinted.jpegData(compressionQuality: 0.85), let kept = await store.keep(data, fileExtension: "jpg") {
                    if i >= 1 && i <= 3 { store.group(kept.id, into: "demo-set") }
                }
            }
            ready = true
        }
    }
}

/// Never saves anywhere (the demo keeps its photos in the app).
private final class DemoPhotos: PhotoLibraryWriting {
    var access: PhotoAccess { .notAsked }
    func requestAccess() async -> PhotoAccess { .notAsked }
    func saveImage(at url: URL) async throws {}
    func saveFramed(original url: URL, framed: Data, frame: CGRect) async throws {}
}
