import Foundation

/// Files parked on the notch. Stores paths (and, in the app, security bookmarks) and keeps the
/// newest first, without duplicates.
public struct Shelf: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public var path: String
        public var added: Date
        public var id: String { path }
        public var name: String { (path as NSString).lastPathComponent }
        public var ext: String { (path as NSString).pathExtension.lowercased() }
        public init(path: String, added: Date) { self.path = path; self.added = added }
    }

    public private(set) var items: [Item] = []
    public var capacity = 12

    public init(capacity: Int = 12) { self.capacity = capacity }

    /// Adds files; a file already on the shelf moves to the front. Returns how many were new.
    @discardableResult
    public mutating func add(_ urls: [URL], at now: Date = .now) -> Int {
        var new = 0
        for url in urls.reversed() {
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            if let i = items.firstIndex(where: { $0.path == path }) { items.remove(at: i) } else { new += 1 }
            items.insert(Item(path: path, added: now), at: 0)
        }
        if items.count > capacity { items.removeLast(items.count - capacity) }
        return new
    }

    public mutating func remove(_ path: String) { items.removeAll { $0.path == path } }
    public mutating func removeAll() { items = [] }

    /// Drops items whose file no longer exists. A file on a disk that isn't connected right now stays:
    /// it's away, not gone.
    public mutating func prune(exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        items.removeAll { item in
            if exists(item.path) { return false }
            let parts = item.path.split(separator: "/")
            let away = parts.count > 2 && parts[0] == "Volumes" && !exists("/Volumes/\(parts[1])")
            return !away
        }
    }

    /// "3 files · 2 images" style summary for the peek.
    public var summary: String {
        guard !items.isEmpty else { return "Shelf empty" }
        let images = items.filter { ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff"].contains($0.ext) }.count
        let files = items.count == 1 ? "1 file" : "\(items.count) files"
        return images > 0 && images < items.count ? "\(files) · \(images) image\(images == 1 ? "" : "s")" : files
    }
}
