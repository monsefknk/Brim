import Foundation

/// One thing in the Downloads folder, as it was found.
public struct FolderEntry: Equatable, Sendable {
    /// The file's number on the disk: it stays the same when the file is renamed.
    public var id: UInt64
    public var name: String
    public var size: Int64
    public var isFolder: Bool
    /// The mark macOS puts on files from elsewhere: "0083;65a1b2c3;Safari;" and an identifier.
    public var mark: String?

    public init(id: UInt64, name: String, size: Int64, isFolder: Bool = false, mark: String? = nil) {
        self.id = id; self.name = name; self.size = size; self.isFolder = isFolder; self.mark = mark
    }

    /// Still being written, or none of our business.
    var isUnfinished: Bool {
        let n = name.lowercased()
        return n.hasPrefix(".") || [".crdownload", ".download", ".part", ".partial", ".opdownload", ".tmp", ".aria2"].contains { n.hasSuffix($0) }
    }
}

/// Files that just arrived together, or were sent.
public struct FileBatch: Equatable, Sendable {
    public var name: String
    public var count: Int
    public var bytes: Int64
    public init(name: String, count: Int = 1, bytes: Int64 = 0) { self.name = name; self.count = count; self.bytes = bytes }

    public var title: String { count == 1 ? name : "\(count) files" }
    /// "AirDrop · 2.4 MB", or just the first part for folders and unknown sizes.
    func detail(_ how: String) -> String { bytes > 0 ? how + " · " + Drive.size(bytes) : how }

    /// An SF Symbol for the kind of file.
    public var symbol: String {
        let kind = name.contains(".") ? name.split(separator: ".").last.map { $0.lowercased() } ?? "" : "folder"
        switch kind {
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "raw", "dng", "svg": return "photo.fill"
        case "mov", "mp4", "m4v", "mkv", "avi", "webm": return "film.fill"
        case "mp3", "m4a", "wav", "aac", "flac", "aiff": return "music.note"
        case "zip", "rar", "7z", "gz", "tar", "xz", "tgz": return "zipper.page"
        case "dmg", "pkg", "app", "iso": return "shippingbox.fill"
        case "numbers", "xlsx", "xls", "csv": return "tablecells.fill"
        case "folder": return "folder.fill"
        default: return "doc.text.fill"
        }
    }
}

/// Finds what just arrived in the Downloads folder, by comparing it with how it looked before.
public struct DownloadsWatch: Sendable {
    public enum Origin: Equatable, Sendable { case airDrop, browser }
    public struct Arrival: Equatable, Sendable {
        public var origin: Origin
        public var files: FileBatch
        public init(origin: Origin, files: FileBatch) { self.origin = origin; self.files = files }
    }

    /// Older marks belong to files that were moved here, not sent or downloaded just now.
    static let fresh: TimeInterval = 10 * 60
    /// How long a new file may stay empty or without a mark before it counts as something else.
    static let patience: TimeInterval = 6

    private var known: Set<UInt64>
    private var marks: Set<String>
    private var undecided: [UInt64: Date] = [:]

    public init(present: [FolderEntry]) {
        let finished = present.filter { !$0.isUnfinished }
        known = Set(finished.map(\.id))
        marks = Set(finished.compactMap { Self.read($0.mark)?.id })
    }

    /// Some files aren't ready yet: look again in a moment, even if the folder doesn't change.
    public var isWaiting: Bool { !undecided.isEmpty }

    public mutating func update(_ now: [FolderEntry], at date: Date) -> [Arrival] {
        var airDropped: [FolderEntry] = [], downloaded: [FolderEntry] = [], newMarks: Set<String> = []
        for e in now where !known.contains(e.id) && !e.isUnfinished {
            guard let mark = Self.read(e.mark), e.isFolder || e.size > 0 else {
                let since = undecided[e.id] ?? date
                if date.timeIntervalSince(since) < Self.patience { undecided[e.id] = since } else { known.insert(e.id); undecided[e.id] = nil }
                continue
            }
            known.insert(e.id)
            undecided[e.id] = nil
            // What comes out of a zip carries the zip's own mark, and isn't a second arrival.
            if !mark.id.isEmpty {
                if marks.contains(mark.id) { continue }
                newMarks.insert(mark.id)
            }
            guard abs(date.timeIntervalSince(mark.date)) < Self.fresh else { continue }
            if mark.agent == "sharingd" { airDropped.append(e) } else if Self.isBrowser(mark.agent) { downloaded.append(e) }
        }
        marks.formUnion(newMarks)
        // Gone again: its number can be given to another file.
        let here = Set(now.map(\.id))
        known.formIntersection(here)
        undecided = undecided.filter { here.contains($0.key) }
        return [(Origin.airDrop, airDropped), (.browser, downloaded)].compactMap { origin, files in
            guard let first = files.min(by: { $0.name < $1.name }) else { return nil }
            return Arrival(origin: origin, files: FileBatch(name: first.name, count: files.count, bytes: files.reduce(0) { $0 + ($1.isFolder ? 0 : $1.size) }))
        }
    }

    static func read(_ mark: String?) -> (date: Date, agent: String, id: String)? {
        guard let f = mark?.split(separator: ";", omittingEmptySubsequences: false), f.count >= 3, let seconds = UInt64(f[1], radix: 16) else { return nil }
        return (Date(timeIntervalSince1970: TimeInterval(seconds)), String(f[2]), f.count > 3 ? f[3].trimmingCharacters(in: .whitespacesAndNewlines) : "")
    }

    static func isBrowser(_ agent: String) -> Bool {
        let a = agent.lowercased()
        return ["safari", "chrome", "chromium", "brave", "firefox", "edge", "opera", "vivaldi", "orion", "duckduckgo", "zen"].contains { a.contains($0) }
            || a == "arc" || a == "dia"
    }
}
