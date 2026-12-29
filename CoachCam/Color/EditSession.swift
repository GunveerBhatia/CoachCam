import CoreImage
import SwiftUI
import UIKit
import Vision

/// Editing one photo: the looks (best fit first, strength, hold for original) and the Darkroom
/// (local edits shown as scribbles). The original is never changed: saving adds an edited copy.
@MainActor
final class EditSession: ObservableObject {
    @Published private(set) var ready = false
    @Published private(set) var original: UIImage?
    @Published private(set) var shown: UIImage?
    @Published private(set) var looks: [Look] = Look.allCases
    @Published private(set) var thumbs: [Look: UIImage] = [:]
    @Published var look: Look = .clean { didSet { if look != oldValue { render() } } }
    @Published var strength = 0.8 { didSet { if strength != oldValue { render() } } }

    // Darkroom.
    @Published private(set) var plans: [[AreaEdit]] = []
    @Published var planIndex = 0
    @Published private(set) var off: Set<Int> = []
    /// Darkroom edits that will be saved (set when you press Done there).
    @Published private(set) var kept: [AreaEdit] = []

    private let data: Data?
    private var source: CIImage?     // Full size, upright.
    private var preview: CIImage?    // About 1600 px.
    private var grid: ColorGrid?
    private(set) var stats: PhotoStats?
    private var scene: DarkroomScene?
    private var renderToken = 0

    init(data: Data?, fallback: UIImage?) {
        self.data = data
        original = fallback
        shown = fallback
    }

    var aspect: CGFloat {
        guard let p = preview else { return 3.0 / 4.0 }
        return p.extent.width / max(1, p.extent.height)
    }

    /// Loads the photo and judges it (in the background).
    func load() async {
        guard !ready else { return }
        let data = self.data
        let fallback = original?.cgImage
        let started = CACurrentMediaTime()
        let loaded = await Task.detached(priority: .userInitiated) { () -> (CIImage?, CIImage?, ColorGrid?, Found) in
            var src: CIImage?
            if let data { src = PhotoRenderer.image(from: data) }
            if src == nil, let fallback { src = CIImage(cgImage: fallback) }
            guard let src else { return (nil, nil, nil, Found()) }
            let prev = PhotoRenderer.scaled(src, maxSide: 1600)
            guard let cg = PhotoRenderer.cgImage(PhotoRenderer.scaled(src, maxSide: 640)) else { return (src, prev, nil, Found()) }
            let grid = ColorGrid.from(cg)
            return (src, prev, grid, EditSession.findSubject(cg))
        }.value
        source = loaded.0
        preview = loaded.1
        grid = loaded.2
        guard let preview, let grid else {
            Log.warn("Edit: couldn't read the photo")
            return
        }
        let stats = PhotoStats(grid)
        self.stats = stats
        looks = LookRecipe.ranked(for: stats)
        look = looks.first ?? .clean
        let found = loaded.3
        scene = DarkroomPlan.scene(grid, subject: found.subject, faces: found.faces,
                                   personMask: found.person, subjectMask: found.object)
        Log.info(String(format: "Darkroom outlines: person %@ · subject %@", found.person.map { String(format: "%.0f%%", $0.coverage * 100) } ?? "none",
                        found.object.map { String(format: "%.0f%%", $0.coverage * 100) } ?? "none")
                 + ((scene?.personMask ?? scene?.subjectMask) == nil ? " · ovals only" : ""))
        if let cg = PhotoRenderer.cgImage(preview) { original = UIImage(cgImage: cg) }
        ready = true
        render()
        renderThumbs()
        Log.info(String(format: "Edit: ready in %.2f s · looks %@ · light %.2f, skin %.0f%%", CACurrentMediaTime() - started,
                        looks.map(\.rawValue).joined(separator: ", "), stats.meanLuma, stats.skin * 100))
    }

    /// The current look's numbers.
    var params: LookParams {
        guard let stats else { return .identity }
        return LookRecipe.params(look, for: stats).scaled(strength)
    }

    private func render() {
        guard let preview else { return }
        renderToken += 1
        let token = renderToken
        let p = params, edits = activeKept
        Task.detached(priority: .userInitiated) {
            let img = PhotoRenderer.apply(edits, to: PhotoRenderer.apply(p, to: preview))
            let cg = PhotoRenderer.cgImage(img)
            await MainActor.run {
                guard token == self.renderToken, let cg else { return }
                self.shown = UIImage(cgImage: cg)
            }
        }
    }

    private func renderThumbs() {
        guard let preview, let stats else { return }
        let small = PhotoRenderer.scaled(preview, maxSide: 160)
        let looks = self.looks
        Task.detached(priority: .utility) {
            var out: [Look: UIImage] = [:]
            for l in looks {
                let p = LookRecipe.params(l, for: stats).scaled(0.8)
                if let cg = PhotoRenderer.cgImage(PhotoRenderer.apply(p, to: small)) { out[l] = UIImage(cgImage: cg) }
            }
            await MainActor.run { self.thumbs = out }
        }
    }

    // MARK: Darkroom

    var currentPlan: [AreaEdit] { plans.indices.contains(planIndex) ? plans[planIndex] : [] }
    private var activeKept: [AreaEdit] { kept }

    /// Plans a new set of edits (Refresh). Earlier ones stay reachable.
    func newPlan() {
        guard let scene, let grid else { return }
        let plan = DarkroomPlan.plan(scene, variant: plans.count, grid: grid)
        plans.append(plan)
        planIndex = plans.count - 1
        off = []
        Log.info("Darkroom plan \(plans.count): " + plan.map { String(format: "%@ %.2f", $0.label, $0.stops) }.joined(separator: ", "))
    }

    func toggle(_ id: Int) {
        if off.contains(id) { off.remove(id) } else { off.insert(id) }
    }

    /// Pictures for the scribble show: the look only, then each edit added in turn.
    func darkroomSteps() async -> [UIImage] {
        guard let preview else { return [] }
        let p = params, plan = currentPlan.filter { !off.contains($0.id) }
        return await Task.detached(priority: .userInitiated) { () -> [UIImage] in
            let base = PhotoRenderer.apply(p, to: preview)
            var out: [UIImage] = []
            for k in 0...plan.count {
                if let cg = PhotoRenderer.cgImage(PhotoRenderer.apply(Array(plan.prefix(k)), to: base)) {
                    out.append(UIImage(cgImage: cg))
                }
            }
            return out
        }.value
    }

    /// The look with the Darkroom edits that are on.
    func darkroomImage() async -> UIImage? {
        guard let preview else { return nil }
        let p = params, plan = currentPlan.filter { !off.contains($0.id) }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            PhotoRenderer.cgImage(PhotoRenderer.apply(plan, to: PhotoRenderer.apply(p, to: preview))).map { UIImage(cgImage: $0) }
        }.value
    }

    /// Done in the Darkroom: these edits go into the saved copy.
    func keepDarkroom() {
        kept = currentPlan.filter { !off.contains($0.id) }
        render()
    }

    func dropDarkroom() {
        kept = []
        render()
    }

    // MARK: Saving

    /// A full-size edited copy (JPEG, with the original's location and camera details). The
    /// original isn't touched.
    func renderFullSize() async -> Data? {
        guard let source else { return nil }
        let p = params, edits = kept, original = data
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            guard let jpeg = PhotoRenderer.jpeg(PhotoRenderer.apply(edits, to: PhotoRenderer.apply(p, to: source))) else { return nil }
            // Keep location and camera details from the original.
            guard let original else { return jpeg }
            if let withDetails = PhotoMetadata.copying(from: original, into: jpeg) { return withDetails }
            Log.warn("Edit: saved the copy without location and camera details")
            return jpeg
        }.value
    }

    var editDescription: String {
        var parts = [String(format: "%@ %.0f%%", look.rawValue, strength * 100)]
        if !kept.isEmpty { parts.append("Darkroom: " + kept.map(\.label).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Finding the subject

    /// What Vision found in the photo (upright, 0–1, top-left origin).
    struct Found {
        var faces: [CGRect] = []
        var subject: CGRect?
        /// The people's real outline.
        var person: ShapeMask?
        /// The main subject's real outline (people, pets, objects).
        var object: ShapeMask?
    }

    /// Faces, the main subject's box and the real outlines of people and the subject. Each
    /// request may fail on its own (the simulator has no Neural Engine); what's missing stays nil.
    nonisolated static func findSubject(_ image: CGImage) -> Found {
        var found = Found()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        func upright(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }

        let faces = VNDetectFaceRectanglesRequest()
        let attention = VNGenerateAttentionBasedSaliencyImageRequest()
        do {
            try handler.perform([faces, attention])
            found.faces = (faces.results ?? []).map { upright($0.boundingBox) }
            let salient = (attention.results?.first?.salientObjects ?? [])
                .max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
            found.subject = salient.map { upright($0.boundingBox) }
            // A subject covering almost everything isn't a subject.
            if let s = found.subject, s.width * s.height > 0.7 { found.subject = nil }
        } catch {
            Log.warn("Edit: Vision faces/saliency failed: \(error.localizedDescription)")
        }

        let person = VNGeneratePersonSegmentationRequest()
        person.qualityLevel = .balanced
        do {
            try handler.perform([person])
            if let buffer = person.results?.first?.pixelBuffer { found.person = shapeMask(from: buffer) }
        } catch {
            Log.warn("Edit: person outline failed: \(error.localizedDescription)")
        }

        let objects = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([objects])
            if let obs = objects.results?.first, !obs.allInstances.isEmpty {
                let buffer = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
                found.object = shapeMask(from: buffer)
            }
        } catch {
            Log.warn("Edit: subject outline failed: \(error.localizedDescription)")
        }
        return found
    }

    private nonisolated static let maskContext = CIContext(options: [.cacheIntermediates: false])

    /// A Vision mask (any pixel format) as a 48 × 64 coverage grid, upright.
    nonisolated static func shapeMask(from buffer: CVPixelBuffer, width: Int = 48, height: Int = 64) -> ShapeMask? {
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let cg = maskContext.createCGImage(ci, from: ci.extent) else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        // CGContext rows start at the top in memory.
        return ShapeMask(width: width, height: height, values: bytes.map { Float($0) / 255 })
    }
}
