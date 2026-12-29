import Foundation

/// Every photo taken (or edited) in Klarity, newest first, so you can swipe through them all,
/// see them in a grid with Auto sets kept together, and find each one again after the app
/// restarts. Each entry is a photo kept by `PhotoStore` (its file name), plus its Photos item
/// once Photos has it. Pure (no Photos or UIKit); saved as JSON. Tested.
struct LibraryIndex: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        /// The file name `PhotoStore` gave it (also its name in "Unsaved Photos" until Photos has it).
        var id: String
        var date: Date
        /// Its Photos item, once saved there.
        var assetID: String?
        /// The Auto set it belongs to.
        var group: String?
    }

    /// Newest first.
    private(set) var entries: [Entry] = []

    mutating func add(_ id: String, date: Date = Date(), group: String? = nil) {
        guard !entries.contains(where: { $0.id == id }) else { return }
        entries.insert(Entry(id: id, date: date, group: group), at: 0)
        entries.sort { $0.date > $1.date }
    }

    mutating func setAsset(_ assetID: String, for id: String) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].assetID = assetID
    }

    mutating func group(_ id: String, into group: String) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].group = group
    }

    mutating func remove(_ id: String) { entries.removeAll { $0.id == id } }

    /// Removes entries whose Photos item is gone (deleted in the Photos app) and that aren't
    /// waiting in the app either.
    mutating func prune(keeping exists: (Entry) -> Bool) { entries.removeAll { !exists($0) } }

    /// For the grid: runs of the same Auto set become one section; photos in between share a
    /// section. In order, newest first.
    struct Section: Equatable, Identifiable {
        var id: String
        var isSet: Bool
        var entries: [Entry]
    }

    var sections: [Section] {
        var out: [Section] = []
        for e in entries {
            if let g = e.group, let last = out.last, last.isSet, last.id == g {
                out[out.count - 1].entries.append(e)
            } else if let g = e.group {
                out.append(Section(id: g, isSet: true, entries: [e]))
            } else if let last = out.last, !last.isSet {
                out[out.count - 1].entries.append(e)
            } else {
                out.append(Section(id: "photos-\(e.id)", isSet: false, entries: [e]))
            }
        }
        return out
    }

    // MARK: Saving

    static func load(from url: URL) -> LibraryIndex {
        guard let data = try? Data(contentsOf: url) else { return LibraryIndex() }   // First run.
        do {
            return try JSONDecoder().decode(LibraryIndex.self, from: data)
        } catch {
            // Keep the unreadable list (never silently thrown away); start a new one.
            let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            Log.warn("Library list unreadable (\(error.localizedDescription)); kept as \(aside.lastPathComponent), starting fresh")
            return LibraryIndex()
        }
    }

    func save(to url: URL) throws {
        let data = try JSONEncoder().encode(self)
        try data.write(to: url, options: .atomic)
    }
}
