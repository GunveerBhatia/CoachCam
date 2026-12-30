import CoreGraphics

/// Same fields as CameraService's FrameInfo (that file needs UIKit, so the Mac tool can't use it).
struct FrameInfo {
    var rotationAngle: CGFloat
    var isFrontCamera: Bool
    var time: Double
    var zoom: CGFloat = 1
    var fovX: Double = 0
    var fovY: Double = 0
}
