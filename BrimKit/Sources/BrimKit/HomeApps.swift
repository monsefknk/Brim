import Foundation

/// The apps on the notch's home screen, by path. They start as the first ones in the Dock.
public struct HomeApps: Equatable, Sendable {
    public static let capacity = 10
    public private(set) var paths: [String]

    public init(_ paths: [String] = []) {
        self.paths = []
        paths.forEach { add($0) }
    }

    public var isFull: Bool { paths.count >= Self.capacity }

    @discardableResult
    public mutating func add(_ path: String) -> Bool {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        guard !isFull, path.hasPrefix("/"), path.hasSuffix(".app"), !paths.contains(path) else { return false }
        paths.append(path)
        return true
    }

    public mutating func remove(_ path: String) { paths.removeAll { $0 == path } }

    /// Reads the `persistent-apps` list from the Dock's settings.
    public static func inDock(_ list: [Any]) -> [String] {
        list.compactMap { item in
            let tile = (item as? [String: Any])?["tile-data"] as? [String: Any]
            let file = tile?["file-data"] as? [String: Any]
            guard let text = file?["_CFURLString"] as? String, let url = URL(string: text), url.isFileURL else { return nil }
            return url.path
        }
    }
}
