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

    /// After a deliberate close (swipe up, hotkey) the notch stays shut until the pointer leaves,
    /// otherwise it would reopen under the resting cursor straight away.
    public private(set) var suppressed = false

    private var enteredAt: Date?
    private var leftAt: Date?

    public init() {}

    /// Feed a sample; returns true if `isOpen` changed.
    @discardableResult
    public mutating func update(inside: Bool, dragging: Bool = false, at now: Date) -> Bool {
        let before = isOpen
        if dragging && inside { isOpen = true; suppressed = false; enteredAt = now; leftAt = nil; return before != isOpen }
        if suppressed {
            if !inside { suppressed = false; enteredAt = nil }
            return before != isOpen
        }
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

    /// Closes now and stays closed until the pointer leaves the hot zone.
    public mutating func dismiss() { close(); pinned = false; suppressed = true }

    /// Opens now (a swipe down or the hotkey), skipping the hover delay.
    public mutating func force(at now: Date) { isOpen = true; suppressed = false; enteredAt = now; leftAt = nil }
}
