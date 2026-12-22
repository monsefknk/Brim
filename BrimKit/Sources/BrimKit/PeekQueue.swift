import Foundation

/// A short message shown beside the closed notch: "Charging 82%", "Focus done", "Shelf: 3 files".
public struct Peek: Equatable, Sendable {
    public enum Priority: Int, Comparable, Sendable {
        case ambient = 0, info = 1, alert = 2
        public static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
    }
    /// Peeks with the same key replace each other (a new battery level replaces the old one).
    public var key: String
    public var symbol: String
    public var text: String
    public var priority: Priority
    /// How long it shows once it's on screen; nil = until removed (e.g. a running timer).
    public var duration: TimeInterval?
    /// 0…1 for a slim level bar (volume, brightness) instead of text on the right.
    public var level: Double?

    public init(key: String, symbol: String, text: String, priority: Priority = .info, duration: TimeInterval? = 3, level: Double? = nil) {
        self.key = key; self.symbol = symbol; self.text = text; self.priority = priority; self.duration = duration; self.level = level
    }
}

/// Decides which peek the notch shows. Higher priority wins; among equals, the newest. Timed peeks
/// only start their clock when they're actually shown, so a waiting peek isn't lost behind another.
public struct PeekQueue: Sendable {
    private struct Entry: Sendable { var peek: Peek; var added: Int; var shownSince: Date? }
    private var entries: [Entry] = []
    private var counter = 0

    public init() {}

    public mutating func post(_ peek: Peek) {
        counter += 1
        if let i = entries.firstIndex(where: { $0.peek.key == peek.key }) {
            entries[i].peek = peek; entries[i].added = counter
            // News, so it gets its full time again: holding a volume key keeps the bar up, without a blink.
            entries[i].shownSince = nil
        } else {
            entries.append(Entry(peek: peek, added: counter, shownSince: nil))
        }
    }

    public mutating func remove(key: String) { entries.removeAll { $0.peek.key == key } }

    /// The peek to show now. Expires timed peeks that have had their turn.
    public mutating func current(at now: Date) -> Peek? {
        while true {
            guard let i = winnerIndex() else { return nil }
            if entries[i].shownSince == nil { entries[i].shownSince = now }
            if let d = entries[i].peek.duration, now.timeIntervalSince(entries[i].shownSince!) >= d {
                entries.remove(at: i); continue
            }
            // Anything that was showing but lost the spot gets a fresh turn later.
            for j in entries.indices where j != i { entries[j].shownSince = nil }
            return entries[i].peek
        }
    }

    public var count: Int { entries.count }

    private func winnerIndex() -> Int? {
        entries.indices.max { a, b in
            (entries[a].peek.priority, entries[a].added) < (entries[b].peek.priority, entries[b].added)
        }
    }
}
