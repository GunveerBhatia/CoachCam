import Photos
import SwiftUI
import UIKit

/// Loads the library's photos: from the app's own folder while a photo isn't in Photos yet,
/// otherwise from Photos (which needs permission to see photos, asked the first time).
@MainActor
final class LibraryLoader: ObservableObject {
    enum Access { case full, limited, denied, notAsked }
    @Published private(set) var access: Access = .notAsked
    /// Photos items that still exist (checked once per open, in `prune`).
    @Published private(set) var alive: Set<String> = []
    private var thumbs: [String: UIImage] = [:]
    private var assets: [String: PHAsset] = [:]
    private var missing: Set<String> = []
    let store: PhotoStore

    init(store: PhotoStore) {
        self.store = store
        access = Self.access(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    static func access(_ s: PHAuthorizationStatus) -> Access {
        switch s {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    func askIfNeeded() async {
        guard access == .notAsked else { return }
        access = Self.access(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
        Log.info("Library: Photos read access \(access)")
    }

    private func asset(_ e: LibraryIndex.Entry) -> PHAsset? {
        guard access == .full || access == .limited, let id = e.assetID else { return nil }
        if let a = assets[id] { return a }
        if missing.contains(id) { return nil }   // Looked up once already: gone or not shared.
        let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        if let a { assets[id] = a } else { missing.insert(id) }
        return a
    }

    /// Whether a photo can be shown (in the app, or in Photos and readable).
    func available(_ e: LibraryIndex.Entry) -> Bool {
        // `asset` is cached: a photo that got its Photos item after the library opened stays.
        store.fileURL(for: e.id) != nil || e.assetID.map(alive.contains) ?? false || asset(e) != nil
    }

    /// Drops photos that are gone everywhere (deleted in the Photos app).
    func prune() {
        guard access == .full || access == .limited else { return }
        let ids = store.catalog.entries.compactMap(\.assetID)
        guard !ids.isEmpty else { return }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var alive = Set<String>()
        found.enumerateObjects { a, _, _ in
            alive.insert(a.localIdentifier)
            self.assets[a.localIdentifier] = a
        }
        self.alive = alive
        // Not readable with limited access isn't the same as deleted: only prune with full access.
        guard access == .full else { return }
        store.updateLibrary { index in
            index.prune { e in self.store.fileURL(for: e.id) != nil || e.assetID.map(alive.contains) ?? false }
        }
    }

    func thumbnail(_ e: LibraryIndex.Entry, side: CGFloat) async -> UIImage? {
        if let t = thumbs[e.id] { return t }
        let img = await image(e, maxPixel: side)
        thumbs[e.id] = img
        return img
    }

    /// A picture of the photo at about `maxPixel` on its long side.
    func image(_ e: LibraryIndex.Entry, maxPixel: CGFloat) async -> UIImage? {
        if let url = store.fileURL(for: e.id) {
            return await Task.detached(priority: .userInitiated) {
                (try? Data(contentsOf: url)).flatMap { ImageUtil.thumbnail(from: $0, maxPixelSize: Int(maxPixel)) }
            }.value
        }
        guard let a = asset(e) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        return await withCheckedContinuation { cont in
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: maxPixel, height: maxPixel),
                                                  contentMode: .aspectFit, options: options) { img, _ in
                cont.resume(returning: img)
            }
        }
    }

    /// The photo's full file (for editing and sharing).
    func data(_ e: LibraryIndex.Entry) async -> Data? {
        if let url = store.fileURL(for: e.id) { return try? Data(contentsOf: url) }
        guard let a = asset(e) else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.version = .current
        return await withCheckedContinuation { cont in
            PHImageManager.default().requestImageDataAndOrientation(for: a, options: options) { data, _, _, _ in
                cont.resume(returning: data)
            }
        }
    }

    /// Deletes the photo (you confirmed). From Photos, iOS asks once more itself.
    func delete(_ e: LibraryIndex.Entry) async -> Bool {
        if store.fileURL(for: e.id) != nil {
            store.deleteFromApp(e.id)
            return true
        }
        guard let a = asset(e) else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets([a] as NSArray) }
            store.updateLibrary { $0.remove(e.id) }
            alive.remove(a.localIdentifier)
            thumbs[e.id] = nil
            Log.info("Deleted \(e.id) from Photos (you confirmed)")
            return true
        } catch {
            Log.warn("Delete \(e.id) didn't happen: \(error.localizedDescription)")
            return false
        }
    }
}

/// Every photo taken in Klarity: full screen, newest first; swipe left and right, pinch to
/// zoom; a grid shows them all with Auto sets kept together. Edit (looks, Darkroom), share or
/// delete the photo you're looking at.
struct LibraryView: View {
    @ObservedObject var store: PhotoStore
    let close: () -> Void
    @StateObject private var loader: LibraryLoader
    @State private var selection: String?
    @State private var showGrid = false
    @State private var askDelete = false
    @State private var editing: EditTarget?
    @State private var shareImage: UIImage?
    @State private var message: String?
    @State private var zoomed = false
    @State private var pullDown: CGFloat = 0

    struct EditTarget: Identifiable {
        let id: String
        let data: Data
        let image: UIImage?
    }

    init(store: PhotoStore, close: @escaping () -> Void) {
        self.store = store
        self.close = close
        _loader = StateObject(wrappedValue: LibraryLoader(store: store))
    }

    private var entries: [LibraryIndex.Entry] { store.catalog.entries.filter { loader.available($0) } }
    private var current: LibraryIndex.Entry? { entries.first { $0.id == selection } ?? entries.first }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                if entries.isEmpty {
                    empty
                } else if showGrid {
                    grid
                } else {
                    pager
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: pullDown)
            if !showGrid, current != nil { bottomBar }
        }
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .task {
            await loader.askIfNeeded()
            loader.prune()
            if selection == nil { selection = entries.first?.id }
        }
        .onChange(of: selection) { _, _ in Task { await loadShare() } }
        // Swipe down to close, like Photos (not while zoomed in or in the grid).
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { v in
                    guard !zoomed, !showGrid, v.translation.height > abs(v.translation.width) else { return }
                    pullDown = max(0, v.translation.height * 0.6)
                }
                .onEnded { v in
                    if pullDown > 90 || v.predictedEndTranslation.height > 260, !zoomed, !showGrid { close() }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { pullDown = 0 }
                }
        )
        .confirmationDialog("Delete this photo?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await deleteCurrent() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's only in Klarity so far. This can't be undone.")
        }
        .fullScreenCover(item: $editing) { t in
            ResultsView(data: t.data, image: t.image, store: store, status: "Editing this photo") { editing = nil }
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: close) {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close")
            Spacer()
            Text(title)
                .font(.footnote)
                .foregroundStyle(message != nil ? Theme.ink : Theme.dim)
                .lineLimit(1)
            Spacer()
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showGrid.toggle() }
            } label: {
                Image(systemName: showGrid ? "photo" : "square.grid.3x3")
                    .font(.headline)
                    .frame(width: 44, height: 44)
            }
            .disabled(entries.isEmpty)
            .accessibilityLabel(showGrid ? "One photo" : "All photos")
        }
        .padding(.horizontal, 8)
    }

    private var title: String {
        if let message { return message }
        if showGrid { return entries.count == 1 ? "1 photo" : "\(entries.count) photos" }
        guard let c = current, let i = entries.firstIndex(of: c) else { return "" }
        let set = c.group != nil ? " · Auto set" : ""
        return "\(i + 1) of \(entries.count)\(set)"
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle").font(.largeTitle).foregroundStyle(Theme.dim)
            Text("No photos yet").font(.headline)
            Text(loader.access == .denied
                 ? "Photos you take in Klarity show up here. To see the ones already in Photos, allow Klarity to see your photos in Settings."
                 : "Photos you take in Klarity show up here.")
                .font(.footnote)
                .foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if loader.access == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }

    private var pager: some View {
        TabView(selection: $selection) {
            ForEach(entries) { e in
                ZoomablePhoto(entry: e, loader: loader, zoomed: $zoomed)
                    .tag(Optional(e.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .scrollDisabled(zoomed)   // Panning a zoomed photo never flips the page.
    }

    private var grid: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(LibraryIndex(entriesForGrid: entries).sections) { section in
                    if section.isSet {
                        Text("Auto set · \(section.entries.count) photos")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.dim)
                            .padding(.horizontal, 4)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                        ForEach(section.entries) { e in
                            Button {
                                selection = e.id
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showGrid = false }
                            } label: {
                                GridThumb(entry: e, loader: loader)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(e.group != nil ? "Photo from an Auto set" : "Photo")
                        }
                    }
                    .padding(section.isSet ? 4 : 0)
                    .background(section.isSet ? Theme.soft.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(8)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button { Task { await edit() } } label: {
                Label("Edit", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity, minHeight: 48)
            }
            Group {
                if let shareImage {
                    ShareLink(item: Image(uiImage: shareImage), preview: SharePreview("Photo", image: Image(uiImage: shareImage))) {
                        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 48)
                    }
                } else {
                    Button {} label: {
                        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .disabled(true)
                    .opacity(0.35)
                }
            }
            Button(role: .destructive) {
                // Still on its way to Photos, or part of a set being decided: not yet.
                if let c = current, store.heldBack.contains(c.id) || store.isSaving && store.fileURL(for: c.id) != nil {
                    flash("Still saving. Try again in a moment.")
                    return
                }
                // A photo in Photos: iOS asks itself (once is enough). Only in Klarity: we ask.
                if let c = current, store.fileURL(for: c.id) == nil {
                    Task { await deleteCurrent() }
                } else {
                    askDelete = true
                }
            } label: {
                Label("Delete", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 48)
            }
        }
        .font(.footnote.weight(.medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .labelStyle(.titleAndIcon)
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .task { await loadShare() }
    }

    private func loadShare() async {
        shareImage = nil
        guard let c = current else { return }
        let image = await loader.image(c, maxPixel: 2400)
        if current?.id == c.id { shareImage = image }   // Still the photo you're looking at.
    }

    private func edit() async {
        guard let c = current else { return }
        guard let data = await loader.data(c) else {
            flash("Couldn't open this photo")
            return
        }
        editing = EditTarget(id: c.id, data: data, image: await loader.image(c, maxPixel: 2400))
    }

    private func deleteCurrent() async {
        guard let c = current, let i = entries.firstIndex(of: c) else { return }
        // Checked again on confirm: a save may have started while the question was open.
        if store.heldBack.contains(c.id) || store.isSaving && store.fileURL(for: c.id) != nil {
            flash("Still saving. Try again in a moment.")
            return
        }
        let next = entries.indices.contains(i + 1) ? entries[i + 1].id : (i > 0 ? entries[i - 1].id : nil)
        if await loader.delete(c) {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            selection = next
        } else {
            flash("Not deleted")
        }
    }

    private func flash(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if message == text { message = nil } }
    }
}

extension LibraryIndex {
    /// An index of just these entries (for the grid's sections).
    init(entriesForGrid list: [Entry]) {
        self.init()
        for e in list.reversed() { add(e.id, date: e.date, group: e.group) }
    }
}

private struct GridThumb: View {
    let entry: LibraryIndex.Entry
    let loader: LibraryLoader
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.soft
                }
            }
            .clipped()
            .task { image = await loader.thumbnail(entry, side: 300) }
    }
}

/// One photo, full screen: pinch to zoom, drag when zoomed, double-tap to zoom in or out.
private struct ZoomablePhoto: View {
    let entry: LibraryIndex.Entry
    let loader: LibraryLoader
    @Binding var zoomed: Bool
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .offset(offset)
                        .accessibilityLabel("Photo")
                } else {
                    ProgressView().tint(Theme.ink)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { v in scale = min(max(lastScale * v.magnification, 1), 5) }
                    .onEnded { _ in
                        lastScale = scale
                        if scale <= 1.01 {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { reset() }
                        } else {
                            zoomed = true
                            // Pinched out part way: pull the photo back so no edge shows.
                            let mx = (scale - 1) * geo.size.width / 2, my = (scale - 1) * geo.size.height / 2
                            let clamped = CGSize(width: min(max(offset.width, -mx), mx), height: min(max(offset.height, -my), my))
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) { offset = clamped }
                            lastOffset = clamped
                        }
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { v in
                        guard scale > 1.01 else { return }
                        // Never dragged off screen.
                        let mx = (scale - 1) * geo.size.width / 2, my = (scale - 1) * geo.size.height / 2
                        offset = CGSize(width: min(max(lastOffset.width + v.translation.width, -mx), mx),
                                        height: min(max(lastOffset.height + v.translation.height, -my), my))
                    }
                    .onEnded { _ in lastOffset = offset },
                including: scale > 1.01 ? .all : .subviews
            )
            .onTapGesture(count: 2) {
                withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
                    if scale > 1.01 { reset() } else { scale = 2.5; lastScale = 2.5; zoomed = true }
                }
            }
            .task(id: entry.id) {
                image = await loader.image(entry, maxPixel: max(geo.size.width, geo.size.height) * UIScreen.main.scale)
            }
        }
        .accessibilityAction(named: "Zoom in") { scale = 2.5; lastScale = 2.5; zoomed = true }
        .onDisappear { if scale > 1.01 { reset() } }
        .accessibilityAction(named: "Zoom out") { reset() }
    }

    private func reset() {
        scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero; zoomed = false
    }
}
