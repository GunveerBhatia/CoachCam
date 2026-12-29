import CoreGraphics
import Foundation
import QuartzCore

/// Whether the app may add photos to your library.
enum PhotoAccess: Equatable {
    case allowed      // "Add Photos Only" or full/limited access
    case notAsked     // iOS hasn't shown the prompt yet
    case denied       // denied or restricted
}

/// The part of the Photos app the store needs. A protocol so tests can use a fake.
protocol PhotoLibraryWriting: AnyObject {
    var access: PhotoAccess { get }
    func requestAccess() async -> PhotoAccess
    /// Copies the file into Photos. Must not move or delete the file.
    func saveImage(at url: URL) async throws
    /// Adds ONE item to Photos that shows the framed version, with the original file kept as
    /// its original (Photos' Revert brings it back). Must not move or delete the file.
    func saveFramed(original url: URL, framed: Data, frame: CGRect) async throws
    /// The same, returning the new Photos item's identifier (for the in-app library).
    func saveImageReturningID(at url: URL) async throws -> String?
    func saveFramedReturningID(original url: URL, framed: Data, frame: CGRect) async throws -> String?
}

extension PhotoLibraryWriting {
    func saveImageReturningID(at url: URL) async throws -> String? {
        try await saveImage(at: url)
        return nil
    }

    func saveFramedReturningID(original url: URL, framed: Data, frame: CGRect) async throws -> String? {
        try await saveFramed(original: url, framed: framed, frame: frame)
        return nil
    }
}

/// How a framed photo goes to Photos.
enum FramedSaveMode: String {
    /// One item showing the framed photo; Revert in Photos gives the full original.
    case editWithRevert
    /// The full original goes to Photos; the framed version stays in Klarity (Framed folder).
    case originalPlusAppCopy
}

/// A photo that is safe in the app's storage but not yet confirmed in Photos.
struct PendingPhoto: Identifiable, Equatable {
    let url: URL
    /// The frame you chose (upright 0–1). nil = the full photo.
    var frame: CGRect?
    var id: String { url.lastPathComponent }
    /// The small file next to the photo that remembers its frame.
    var frameURL: URL { url.appendingPathExtension("frame") }
}

/// Keeps every photo safe until Photos has it.
///
/// 1. `keep(_:)` writes the photo into the app's own folder ("Unsaved Photos", visible in
///    the Files app) and reads it back to confirm it was written. This needs no permission,
///    so the shutter works before you've answered the Photos prompt, or if you said no.
/// 2. `flush()` copies each waiting photo into Photos. The app's copy is deleted only after
///    Photos confirms the save. If Photos fails, the file stays and you can retry.
/// 3. Files left over from a crash or a denied permission are picked up again on launch.
@MainActor
final class PhotoStore: ObservableObject {
    enum Problem: Equatable {
        /// Photos access is off; this many photos are waiting in the app.
        case accessDenied(waiting: Int)
        /// Photos refused the save; this many are waiting. You can retry.
        case photosFailed(waiting: Int, message: String)
        /// The app couldn't write the photo to its own storage (usually storage full).
        case storageFailed(message: String)
    }

    @Published private(set) var pending: [PendingPhoto] = []
    @Published private(set) var access: PhotoAccess
    @Published private(set) var problem: Problem?
    @Published private(set) var isSaving = false
    /// Full originals kept in the app as a safety copy (see `originalsDirectory`).
    @Published private(set) var keptOriginals = (count: 0, bytes: Int64(0))
    /// Every photo taken in Klarity, newest first (the in-app library).
    @Published private(set) var catalog = LibraryIndex()
    private let libraryURL: URL

    let directory: URL
    /// Framed versions kept in the app (only in `.originalPlusAppCopy` mode, or after Photos
    /// refused the framed item).
    let framedDirectory: URL
    /// TEMPORARY safety net until the owner confirms Edit → Revert works on the phone: after a
    /// framed photo is saved, the full original is also kept here. Settings shows the space
    /// used and can clear it. Remove this once Revert is confirmed.
    let originalsDirectory: URL
    /// Read at every save, so the debug switch applies right away.
    var framedSaveMode: () -> FramedSaveMode = { .editWithRevert }
    private let library: PhotoLibraryWriting
    private var flushAgain = false
    private var askingForAccess = false
    /// Timings of photos still on their way to Photos, by file name.
    private var timings: [String: ShotTiming] = [:]
    /// Last resort when the app's storage can't be written: photos kept in memory only.
    private var unwritten: [(data: Data, fileExtension: String, frame: CGRect?)] = []

    init(directory: URL, library: PhotoLibraryWriting, framedDirectory: URL? = nil) {
        self.directory = directory
        self.library = library
        self.access = library.access
        let framed = framedDirectory
            ?? directory.deletingLastPathComponent().appendingPathComponent("Framed", isDirectory: true)
        self.framedDirectory = framed
        self.originalsDirectory = framed.deletingLastPathComponent().appendingPathComponent("Originals", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: self.framedDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: originalsDirectory, withIntermediateDirectories: true)
        libraryURL = directory.deletingLastPathComponent().appendingPathComponent("Klarity Library.json")
        catalog = LibraryIndex.load(from: libraryURL)
        reload()
        refreshKeptOriginals()
    }

    /// The real store: Documents/Unsaved Photos and the Photos app.
    static func live() -> PhotoStore {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let store = PhotoStore(directory: docs.appendingPathComponent("Unsaved Photos", isDirectory: true),
                               library: SystemPhotoLibrary())
        store.framedSaveMode = {
            UserDefaults.standard.object(forKey: SettingsKey.framedWithRevert) as? Bool == false
                ? .originalPlusAppCopy : .editWithRevert
        }
        return store
    }

    /// Recounts the safety copies of originals.
    func refreshKeptOriginals() {
        let files = (try? FileManager.default.contentsOfDirectory(at: originalsDirectory,
                                                                  includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let bytes = files.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        keptOriginals = (files.count, bytes)
    }

    /// Deletes the safety copies of originals (the photos themselves are in Photos).
    func clearKeptOriginals() {
        let files = (try? FileManager.default.contentsOfDirectory(at: originalsDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
        Log.info("Cleared \(files.count) kept originals")
        refreshKeptOriginals()
    }

    /// The safety copy of this photo's original, if kept.
    func keptOriginal(for id: String) -> URL? {
        let url = originalsDirectory.appendingPathComponent(id)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The framed copy kept in the app for this photo, if there is one.
    func framedCopy(for id: String) -> URL? {
        let url = framedDirectory.appendingPathComponent(Self.framedName(for: id))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    nonisolated static func framedName(for id: String) -> String {
        (id as NSString).deletingPathExtension + "_framed.jpg"
    }

    /// Adds a kept framed copy to Photos as its own item; the app copy is removed after.
    func saveFramedCopyToPhotos(id: String) async -> Bool {
        guard let url = framedCopy(for: id) else { return false }
        do {
            try await library.saveImage(at: url)
            try? FileManager.default.removeItem(at: url)
            Log.info("Framed copy of \(id) added to Photos")
            return true
        } catch {
            Log.error("Couldn't add the framed copy of \(id) to Photos: \(error.localizedDescription)")
            return false
        }
    }

    var waitingCount: Int { pending.count + unwritten.count }

    /// Photos of an Auto set held back from Photos until the set ends (Save only the best).
    /// Never persisted: after a restart every kept photo goes to Photos (never lose a photo).
    private(set) var heldBack: Set<String> = []

    func holdBack(_ id: String) { heldBack.insert(id) }

    /// The set ended: `discard` are removed from the app (they never reached Photos), the rest
    /// go to Photos.
    func finishSet(discard: [String]) async {
        for id in discard {
            guard let photo = pending.first(where: { $0.id == id }) else { continue }
            try? FileManager.default.removeItem(at: photo.url)
            try? FileManager.default.removeItem(at: photo.frameURL)
            pending.removeAll { $0.id == id }
            timings.removeValue(forKey: id)
            updateLibrary { $0.remove(id) }
            Log.info("Auto set: not saving \(id) (Save only the best)")
        }
        heldBack.removeAll()
        await flush()
    }

    func isPending(id: String) -> Bool { pending.contains { $0.id == id } }

    /// Re-reads the folder (picks up photos left from an earlier run).
    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        pending = files
            .filter { ["heic", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { PendingPhoto(url: $0, frame: Self.readFrame(at: $0.appendingPathExtension("frame"))) }
    }

    nonisolated static func readFrame(at url: URL) -> CGRect? {
        guard let data = try? Data(contentsOf: url),
              let values = try? JSONDecoder().decode([Double].self, from: data), values.count == 4 else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }

    nonisolated static func frameData(_ frame: CGRect) -> Data {
        (try? JSONEncoder().encode([Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)])) ?? Data()
    }

    // MARK: Step 1 — keep

    /// Writes the photo to the app's storage and confirms it. Returns the kept photo, or nil
    /// if it couldn't be written (then it's held in memory and `problem` explains).
    @discardableResult
    func keep(_ data: Data, fileExtension: String, timing: ShotTiming? = nil, frame: CGRect? = nil) async -> PendingPhoto? {
        let url = directory.appendingPathComponent(Self.newFileName(fileExtension: fileExtension))
        let frameURL = url.appendingPathExtension("frame")
        do {
            try await Task.detached(priority: .userInitiated) {
                // The frame first: a photo file without its frame would save as the full photo.
                if let frame { try Self.writeVerified(Self.frameData(frame), to: frameURL) }
                try Self.writeVerified(data, to: url)
            }.value
        } catch {
            Log.error("Couldn't write photo to app storage: \(error.localizedDescription)")
            try? FileManager.default.removeItem(at: frameURL)
            unwritten.append((data, fileExtension, frame))
            problem = .storageFailed(message: "Your iPhone may be out of storage. Free up space, then tap Retry.")
            return nil
        }
        let photo = PendingPhoto(url: url, frame: frame)
        pending.append(photo)
        updateLibrary { $0.add(photo.id) }
        if var timing {
            timing.fileWritten = CACurrentMediaTime()
            timings[photo.id] = timing
            Metrics.shared.record(timing, final: true)
        }
        Log.info("Photo kept in app: \(photo.id) (\(data.count / 1024) KB, confirmed\(frame == nil ? ", full photo" : ", framed"))")
        return photo
    }

    /// Writes atomically, then reads the file back and compares every byte.
    nonisolated static func writeVerified(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        let readBack = try Data(contentsOf: url)
        guard readBack == data else {
            try? FileManager.default.removeItem(at: url)
            throw StoreError.verifyFailed
        }
    }

    enum StoreError: LocalizedError {
        case verifyFailed
        var errorDescription: String? { "The saved file didn't match the photo." }
    }

    /// Names sort in the order photos were taken, even two in the same millisecond.
    private nonisolated static let nameLock = NSLock()
    private nonisolated(unsafe) static var lastNameMillis: Int64 = 0

    nonisolated static func newFileName(fileExtension: String, date requested: Date = Date()) -> String {
        nameLock.lock()
        let millis = max(Int64((requested.timeIntervalSince1970 * 1000).rounded(.down)), lastNameMillis + 1)
        lastNameMillis = millis
        nameLock.unlock()
        let date = Date(timeIntervalSince1970: Double(millis) / 1000 + 0.0001)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss_SSS"
        let suffix = UUID().uuidString.prefix(4)
        return "IMG_\(formatter.string(from: date))_\(suffix).\(fileExtension)"
    }

    // MARK: Step 2 — copy to Photos

    /// Shows the Photos prompt if it hasn't been answered, then saves what's waiting.
    func askForAccessIfNeeded() async {
        access = library.access
        guard access == .notAsked, !askingForAccess else { return }
        askingForAccess = true
        Log.info("Asking for Photos permission")
        access = await library.requestAccess()
        askingForAccess = false
        Log.info("Photos permission: \(access)")
        await flush()
    }

    /// Copies every waiting photo into Photos, deleting each app copy only after Photos
    /// confirms it. Safe to call any time; overlapping calls are merged.
    func flush() async {
        access = library.access
        if isSaving {
            flushAgain = true
            return
        }
        retryUnwritten()
        guard waitingCount > 0 else {
            if case .storageFailed = problem {} else { problem = nil }
            return
        }
        switch access {
        case .notAsked:
            problem = nil    // The prompt comes up after the shot.
            return
        case .denied:
            problem = .accessDenied(waiting: waitingCount)
            return
        case .allowed:
            break
        }

        isSaving = true
        var lastError: String?
        for photo in pending where !heldBack.contains(photo.id) {
            // Deleted in the library while this loop ran: nothing to save.
            guard pending.contains(where: { $0.id == photo.id }) else { continue }
            do {
                try await save(photo)
            } catch {
                lastError = error.localizedDescription
                Log.error("Photos save failed for \(photo.id): \(error.localizedDescription) — kept in app")
                continue
            }
            // Photos confirmed: only now remove the app's copy.
            do {
                try FileManager.default.removeItem(at: photo.url)
            } catch {
                Log.warn("Saved \(photo.id) to Photos but couldn't delete the app copy: \(error.localizedDescription)")
            }
            try? FileManager.default.removeItem(at: photo.frameURL)
            pending.removeAll { $0.id == photo.id }
            if var timing = timings.removeValue(forKey: photo.id) {
                timing.savedToPhotos = CACurrentMediaTime()
                Metrics.shared.record(timing, final: false)
                Log.info("Saved to Photos: shot \(timing.number), \(timing.ms(timing.savedToPhotos) ?? 0) ms after the tap")
            } else {
                Log.info("Saved to Photos: \(photo.id)")
            }
        }
        isSaving = false

        if let lastError, !pending.isEmpty {
            problem = .photosFailed(waiting: waitingCount, message: lastError)
        } else if case .storageFailed = problem, !unwritten.isEmpty {
            // Keep showing the storage problem.
        } else {
            problem = nil
        }

        if flushAgain {
            flushAgain = false
            await flush()
        }
    }

    /// One photo to Photos. A framed photo becomes one item showing the frame, with the
    /// original kept for Revert. If Photos refuses that (or the switch says so), the full
    /// original goes to Photos and the framed version stays in the app, one tap away.
    private func save(_ photo: PendingPhoto) async throws {
        guard let frame = photo.frame else {
            noteAsset(try await library.saveImageReturningID(at: photo.url), for: photo.id)
            return
        }
        let url = photo.url
        let rendered = await Task.detached(priority: .userInitiated) { () -> FrameRenderer.Rendered? in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return FrameRenderer.render(data, frame: frame)
        }.value
        guard let rendered else {
            Log.error("Couldn't make the framed version of \(photo.id); saving the full photo")
            noteAsset(try await library.saveImageReturningID(at: url), for: photo.id)
            return
        }
        // Safety copy of the full original first (until Revert is confirmed on the phone). If it
        // can't be made, don't rely on Revert: the full original goes to Photos instead.
        var safetyCopyMade = false
        if framedSaveMode() == .editWithRevert {
            let safety = originalsDirectory.appendingPathComponent(photo.id)
            do {
                try? FileManager.default.removeItem(at: safety)
                try FileManager.default.copyItem(at: url, to: safety)
                safetyCopyMade = true
            } catch {
                Log.warn("Couldn't keep a safety copy of the original \(photo.id) (\(error.localizedDescription)); saving the full original to Photos")
            }
        }
        if framedSaveMode() == .editWithRevert && safetyCopyMade {
            do {
                noteAsset(try await library.saveFramedReturningID(original: url, framed: rendered.data, frame: frame), for: photo.id)
                Log.info("Saved framed \(photo.id) (\(rendered.width)×\(rendered.height)) with the original for Revert; safety copy kept in Klarity")
                refreshKeptOriginals()
                return
            } catch {
                try? FileManager.default.removeItem(at: originalsDirectory.appendingPathComponent(photo.id))
                Log.warn("Photos refused the framed item for \(photo.id) (\(error.localizedDescription)); saving the original and keeping the framed version in Klarity")
            }
        }
        // Original to Photos; framed copy kept in the app.
        let copy = framedDirectory.appendingPathComponent(Self.framedName(for: photo.id))
        do {
            try Self.writeVerified(rendered.data, to: copy)
        } catch {
            Log.warn("Couldn't keep the framed copy of \(photo.id): \(error.localizedDescription)")
        }
        noteAsset(try await library.saveImageReturningID(at: url), for: photo.id)
        Log.info("Saved original \(photo.id) to Photos; framed copy kept in Klarity")
    }

    // MARK: The in-app library

    private func noteAsset(_ assetID: String?, for id: String) {
        guard let assetID else { return }
        updateLibrary { $0.setAsset(assetID, for: id) }
    }

    /// Puts a photo into an Auto set (they stay together in the grid).
    func group(_ id: String, into group: String) { updateLibrary { $0.group(id, into: group) } }

    func updateLibrary(_ change: (inout LibraryIndex) -> Void) {
        var copy = catalog
        change(&copy)
        guard copy != catalog else { return }
        catalog = copy
        do { try copy.save(to: libraryURL) } catch { Log.warn("Couldn't save the library list: \(error.localizedDescription)") }
    }

    /// The photo's file while it's still in the app (not in Photos yet).
    func fileURL(for id: String) -> URL? { pending.first { $0.id == id }?.url }

    /// Deletes a photo that's still only in the app (you confirmed).
    func deleteFromApp(_ id: String) {
        if let photo = pending.first(where: { $0.id == id }) {
            try? FileManager.default.removeItem(at: photo.url)
            try? FileManager.default.removeItem(at: photo.frameURL)
            pending.removeAll { $0.id == id }
            timings.removeValue(forKey: id)
            Log.info("Deleted \(id) from the app (you confirmed)")
        }
        updateLibrary { $0.remove(id) }
    }

    /// Tries again to write photos that only exist in memory.
    private func retryUnwritten() {
        guard !unwritten.isEmpty else { return }
        var stillUnwritten: [(data: Data, fileExtension: String, frame: CGRect?)] = []
        for item in unwritten {
            let url = directory.appendingPathComponent(Self.newFileName(fileExtension: item.fileExtension))
            do {
                if let frame = item.frame { try Self.writeVerified(Self.frameData(frame), to: url.appendingPathExtension("frame")) }
                try Self.writeVerified(item.data, to: url)
                pending.append(PendingPhoto(url: url, frame: item.frame))
                updateLibrary { $0.add(url.lastPathComponent) }
                Log.info("Wrote a photo that was held in memory: \(url.lastPathComponent)")
            } catch {
                stillUnwritten.append(item)
            }
        }
        unwritten = stillUnwritten
        if unwritten.isEmpty, case .storageFailed = problem { problem = nil }
    }
}
