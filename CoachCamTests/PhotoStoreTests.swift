import XCTest
@testable import CoachCam

/// A stand-in for the Photos app.
final class FakePhotoLibrary: PhotoLibraryWriting {
    var access: PhotoAccess
    var answerOnRequest: PhotoAccess = .allowed
    var failSaves = false
    var failFramed = false
    private(set) var savedContents: [Data] = []
    /// Framed items: (original bytes, framed bytes, frame).
    private(set) var framedItems: [(original: Data, framed: Data, frame: CGRect)] = []
    private(set) var requestCount = 0

    init(access: PhotoAccess) { self.access = access }

    func requestAccess() async -> PhotoAccess {
        requestCount += 1
        access = answerOnRequest
        return access
    }

    func saveImage(at url: URL) async throws {
        if failSaves { throw NSError(domain: "FakePhotos", code: 1, userInfo: [NSLocalizedDescriptionKey: "Photos is busy"]) }
        savedContents.append(try Data(contentsOf: url))   // Must still exist while Photos copies it.
    }

    func saveFramed(original url: URL, framed: Data, frame: CGRect) async throws {
        if failSaves || failFramed {
            throw NSError(domain: "FakePhotos", code: 2, userInfo: [NSLocalizedDescriptionKey: "Photos refused the edit"])
        }
        framedItems.append((try Data(contentsOf: url), framed, frame))
    }
}

@MainActor
final class PhotoStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("PhotoStoreTests-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func photoData(_ byte: UInt8 = 7, count: Int = 50_000) -> Data {
        Data(repeating: byte, count: count)
    }

    private func filesOnDisk() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "heic" }
    }

    func testKeepWritesAndConfirmsFileWithoutAnyPermission() async throws {
        let library = FakePhotoLibrary(access: .notAsked)
        let store = PhotoStore(directory: directory, library: library)
        let data = photoData()

        let kept = await store.keep(data, fileExtension: "heic")

        let photo = try XCTUnwrap(kept)
        XCTAssertEqual(try Data(contentsOf: photo.url), data)
        XCTAssertEqual(store.pending, [photo])
        XCTAssertEqual(library.savedContents.count, 0, "Nothing goes to Photos before permission")
        XCTAssertEqual(library.requestCount, 0, "Keeping a photo never asks for permission")
    }

    func testFlushSavesToPhotosThenDeletesAppCopy() async throws {
        let library = FakePhotoLibrary(access: .allowed)
        let store = PhotoStore(directory: directory, library: library)
        let data = photoData()
        await store.keep(data, fileExtension: "heic")

        await store.flush()

        XCTAssertEqual(library.savedContents, [data])
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertTrue(filesOnDisk().isEmpty, "App copy removed only after Photos confirmed")
        XCTAssertNil(store.problem)
    }

    func testPhotosFailureKeepsPhotoAndRetryWorks() async throws {
        let library = FakePhotoLibrary(access: .allowed)
        library.failSaves = true
        let store = PhotoStore(directory: directory, library: library)
        await store.keep(photoData(), fileExtension: "heic")

        await store.flush()

        XCTAssertEqual(store.pending.count, 1)
        XCTAssertEqual(filesOnDisk().count, 1, "Never delete a photo Photos didn't confirm")
        guard case .photosFailed(let waiting, _) = store.problem else { return XCTFail("Expected photosFailed, got \(String(describing: store.problem))") }
        XCTAssertEqual(waiting, 1)

        library.failSaves = false
        await store.flush()

        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertTrue(filesOnDisk().isEmpty)
        XCTAssertNil(store.problem)
    }

    func testDeniedAccessKeepsPhotosAndExplains() async throws {
        let library = FakePhotoLibrary(access: .denied)
        let store = PhotoStore(directory: directory, library: library)
        await store.keep(photoData(1), fileExtension: "heic")
        await store.keep(photoData(2), fileExtension: "heic")

        await store.flush()

        XCTAssertEqual(store.problem, .accessDenied(waiting: 2))
        XCTAssertEqual(filesOnDisk().count, 2)

        // You turn access on in iPhone Settings and come back.
        library.access = .allowed
        await store.flush()
        XCTAssertEqual(library.savedContents.count, 2)
        XCTAssertTrue(filesOnDisk().isEmpty)
        XCTAssertNil(store.problem)
    }

    func testFirstPhotoAsksOnceThenSaves() async throws {
        let library = FakePhotoLibrary(access: .notAsked)
        library.answerOnRequest = .allowed
        let store = PhotoStore(directory: directory, library: library)
        await store.keep(photoData(), fileExtension: "heic")

        await store.askForAccessIfNeeded()
        await store.askForAccessIfNeeded()   // Already answered: no second prompt.

        XCTAssertEqual(library.requestCount, 1)
        XCTAssertEqual(library.savedContents.count, 1)
        XCTAssertTrue(filesOnDisk().isEmpty)
    }

    func testPhotosLeftFromEarlierRunArePickedUp() async throws {
        let first = PhotoStore(directory: directory, library: FakePhotoLibrary(access: .denied))
        await first.keep(photoData(3), fileExtension: "heic")
        await first.keep(photoData(4), fileExtension: "heic")

        // App restarts (e.g. after a crash) with access now allowed.
        let library = FakePhotoLibrary(access: .allowed)
        let second = PhotoStore(directory: directory, library: library)
        XCTAssertEqual(second.pending.count, 2)

        await second.flush()
        XCTAssertEqual(library.savedContents, [photoData(3), photoData(4)], "Saved in the order taken")
        XCTAssertTrue(filesOnDisk().isEmpty)
    }

    // MARK: Framed photos

    private func framedStore(_ library: FakePhotoLibrary, mode: FramedSaveMode = .editWithRevert) -> PhotoStore {
        let store = PhotoStore(directory: directory, library: library,
                               framedDirectory: directory.appendingPathComponent("Framed"))
        store.framedSaveMode = { mode }
        return store
    }

    private let frame = CGRect(x: 0.1, y: 0.1, width: 0.6, height: 0.6)

    func testFramedPhotoIsOneItemWithTheUntouchedOriginal() async throws {
        let library = FakePhotoLibrary(access: .allowed)
        let store = framedStore(library)
        let original = TestImages.quarters()
        let maybeKept = await store.keep(original, fileExtension: "jpg", frame: frame)
        let kept = try XCTUnwrap(maybeKept)

        await store.flush()

        // Until Revert is confirmed on the phone, the full original also stays in the app.
        let safety = try XCTUnwrap(store.keptOriginal(for: kept.id), "full original kept in Klarity")
        XCTAssertEqual(try Data(contentsOf: safety), original)
        XCTAssertEqual(store.keptOriginals.count, 1)
        store.clearKeptOriginals()
        XCTAssertNil(store.keptOriginal(for: kept.id))
        XCTAssertEqual(store.keptOriginals.count, 0)
        XCTAssertEqual(library.framedItems.count, 1)
        XCTAssertEqual(library.savedContents.count, 0, "one item, not two")
        XCTAssertEqual(library.framedItems.first?.original, original, "original recoverable, byte for byte")
        XCTAssertEqual(TestImages.size(library.framedItems.first?.framed ?? Data()), CGSize(width: 360, height: 480))
        XCTAssertTrue(store.pending.isEmpty)
    }

    func testIfPhotosRefusesTheEditTheOriginalIsSavedAndFramedKeptInApp() async throws {
        let library = FakePhotoLibrary(access: .allowed)
        library.failFramed = true
        let store = framedStore(library)
        let original = TestImages.quarters()
        let maybeKept = await store.keep(original, fileExtension: "jpg", frame: frame)
        let kept = try XCTUnwrap(maybeKept)

        await store.flush()

        XCTAssertEqual(library.savedContents, [original], "never lose the original")
        XCTAssertNil(store.keptOriginal(for: kept.id), "no safety copy needed: the full original is in Photos")
        XCTAssertNotNil(store.framedCopy(for: kept.id), "framed version one tap away in Klarity")
        XCTAssertTrue(store.pending.isEmpty)

        let added = await store.saveFramedCopyToPhotos(id: kept.id)
        XCTAssertTrue(added)
        XCTAssertEqual(library.savedContents.count, 2)
        XCTAssertNil(store.framedCopy(for: kept.id))
    }

    func testOriginalPlusAppCopyMode() async throws {
        let library = FakePhotoLibrary(access: .allowed)
        let store = framedStore(library, mode: .originalPlusAppCopy)
        let original = TestImages.quarters()
        let maybeKept = await store.keep(original, fileExtension: "jpg", frame: frame)
        let kept = try XCTUnwrap(maybeKept)
        await store.flush()
        XCTAssertEqual(library.savedContents, [original])
        XCTAssertTrue(library.framedItems.isEmpty)
        XCTAssertNotNil(store.framedCopy(for: kept.id))
    }

    func testNoFrameSavesTheFullPhoto() async throws {
        let library = FakePhotoLibrary(access: .allowed)
        let store = framedStore(library)
        await store.keep(photoData(), fileExtension: "heic")
        await store.flush()
        XCTAssertEqual(library.savedContents, [photoData()])
        XCTAssertTrue(library.framedItems.isEmpty)
    }

    func testFrameSurvivesARestart() async throws {
        let first = framedStore(FakePhotoLibrary(access: .denied))
        await first.keep(TestImages.quarters(), fileExtension: "jpg", frame: frame)
        let library = FakePhotoLibrary(access: .allowed)
        let second = framedStore(library)
        XCTAssertEqual(second.pending.first?.frame?.minX ?? 0, 0.1, accuracy: 1e-9)
        await second.flush()
        XCTAssertEqual(library.framedItems.count, 1)
    }

    func testFileNamesSortInShootingOrderAndAreUnique() {
        let early = PhotoStore.newFileName(fileExtension: "heic", date: Date(timeIntervalSince1970: 1_000_000))
        let late = PhotoStore.newFileName(fileExtension: "heic", date: Date(timeIntervalSince1970: 1_000_000.5))
        XCTAssertLessThan(early, late)
        let same = Date()
        XCTAssertNotEqual(PhotoStore.newFileName(fileExtension: "heic", date: same),
                          PhotoStore.newFileName(fileExtension: "heic", date: same))
    }

    func testWriteVerifiedRoundTrips() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("x.heic")
        try PhotoStore.writeVerified(photoData(), to: url)
        XCTAssertEqual(try Data(contentsOf: url), photoData())
    }
}
