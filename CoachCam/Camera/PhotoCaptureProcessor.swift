import AVFoundation
import QuartzCore

/// Handles AVFoundation's callbacks for a single photo and times each step.
/// AVFoundation holds this delegate only weakly, so CameraService keeps it alive
/// until the capture finishes.
final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate {
    private var timing: ShotTiming
    private let hostTime: (CMTime) -> CFTimeInterval?
    private let willCapture: () -> Void
    private let didCapture: () -> Void
    private let completion: (Result<(Data, ShotTiming), Error>) -> Void
    private var photoData: Data?
    private var captureError: Error?

    init(timing: ShotTiming,
         hostTime: @escaping (CMTime) -> CFTimeInterval?,
         willCapture: @escaping () -> Void,
         didCapture: @escaping () -> Void = {},
         completion: @escaping (Result<(Data, ShotTiming), Error>) -> Void) {
        self.timing = timing
        self.hostTime = hostTime
        self.willCapture = willCapture
        self.didCapture = didCapture
        self.completion = completion
    }

    /// The shutter fires now.
    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        timing.shutterFired = CACurrentMediaTime()
        willCapture()
    }

    /// The exposure is done: the phone can move now (processing and saving come after).
    func photoOutput(_ output: AVCapturePhotoOutput, didCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        didCapture()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        timing.photoReady = CACurrentMediaTime()
        // When the picture was really taken. With zero shutter lag this can be at or even
        // slightly before your tap.
        timing.frameTime = hostTime(photo.timestamp)
        if let error {
            captureError = error
            return
        }
        photoData = photo.fileDataRepresentation()
        if photoData == nil { captureError = CaptureError.noData }
    }

    /// Called last, whether or not it worked.
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let data = photoData {
            completion(.success((data, timing)))
        } else {
            completion(.failure(error ?? captureError ?? CaptureError.noData))
        }
    }

    enum CaptureError: LocalizedError {
        case noData
        var errorDescription: String? { "The camera returned no image data." }
    }
}
