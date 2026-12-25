/// Photos and web pages hand over a file's contents instead of the file, so Brim keeps a copy in a
/// folder of its own, one folder per drop. This says which of them can go. It only ever names
/// folders directly inside `root`, never anything of the user's.
public enum OwnCopies {
    /// The drop folder a file on the Shelf lives in, if it's one of Brim's copies.
    public static func folder(of path: String, root: String) -> String? {
        let base = root.hasSuffix("/") ? root : root + "/"
        guard base.count > 2, path.hasPrefix(base) else { return nil }
        let parts = path.dropFirst(base.count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let folder = parts.first, !folder.isEmpty, !folder.hasPrefix("."), !parts[1].isEmpty, parts[1] != ".." else { return nil }
        return base + folder
    }

    /// Drop folders that held something before and hold nothing now.
    public static func unneeded(before: [String], after: [String], root: String) -> Set<String> {
        let kept = Set(after.compactMap { folder(of: $0, root: root) })
        return Set(before.compactMap { folder(of: $0, root: root) }).subtracting(kept)
    }
}
