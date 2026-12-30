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
        guard !isFull, let path = Self.app(path), !paths.contains(path) else { return false }
        paths.append(path)
        return true
    }

    /// Puts another app in one's place. If that one is in the row already, the two trade places.
    @discardableResult
    public mutating func replace(_ old: String, with new: String) -> Bool {
        guard let i = paths.firstIndex(of: old), let new = Self.app(new), new != old else { return false }
        if let j = paths.firstIndex(of: new) { paths.swapAt(i, j) } else { paths[i] = new }
        return true
    }

    /// One place to the left (-1) or right (1).
    public mutating func move(_ path: String, by step: Int) {
        guard canMove(path, by: step), let i = paths.firstIndex(of: path) else { return }
        paths.swapAt(i, i + step)
    }

    public func canMove(_ path: String, by step: Int) -> Bool {
        paths.firstIndex(of: path).map { paths.indices.contains($0 + step) } ?? false
    }

    private static func app(_ path: String) -> String? {
        var path = path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return path.hasPrefix("/") && path.hasSuffix(".app") ? path : nil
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
