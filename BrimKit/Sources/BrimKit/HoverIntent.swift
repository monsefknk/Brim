import Foundation

/// Decides when the notch opens and closes from a stream of "is the pointer in the hot zone" samples.
/// Opening waits a moment, so sweeping the cursor across the menu bar doesn't flash it open; closing
/// waits a little longer, so slipping off the edge doesn't snap it shut. A file drag opens at once.
public struct HoverIntent: Sendable {
    public var openDelay: TimeInterval = 0.18
    public var closeDelay: TimeInterval = 0.45
    public private(set) var isOpen = false
    /// Set while the open state is pinned (e.g. a drag is in flight, or a menu is showing).
    public var pinned = false

    private var enteredAt: Date?
    private var leftAt: Date?

    public init() {}

    /// Feed a sample; returns true if `isOpen` changed.
    @discardableResult
    public mutating func update(inside: Bool, dragging: Bool = false, at now: Date) -> Bool {
        let before = isOpen
        if dragging && inside { isOpen = true; enteredAt = now; leftAt = nil; return before != isOpen }
        if inside {
            leftAt = nil
            if enteredAt == nil { enteredAt = now }
            if !isOpen, now.timeIntervalSince(enteredAt!) >= openDelay { isOpen = true }
        } else {
            enteredAt = nil
            if isOpen, !pinned {
                if leftAt == nil { leftAt = now }
                if now.timeIntervalSince(leftAt!) >= closeDelay { isOpen = false; leftAt = nil }
            }
        }
        return before != isOpen
    }

    /// When the next sample could change the state (so a timer can be scheduled), if anything is pending.
    public func nextDeadline() -> Date? {
        if !isOpen, let e = enteredAt { return e.addingTimeInterval(openDelay) }
        if isOpen, let l = leftAt { return l.addingTimeInterval(closeDelay) }
        return nil
    }

    public mutating func close() { isOpen = false; enteredAt = nil; leftAt = nil }
}
