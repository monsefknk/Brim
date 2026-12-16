import Foundation

/// Turns scroll events into "the fingers swiped up" / "swiped down", once per gesture.
///
/// Trackpads report phases (began → changed → ended, then momentum), so a swipe is one gesture.
/// Mouse wheels report no phase, so clicks within a short gap count as one gesture.
/// Directions are in finger terms: `fingerDY` > 0 means the fingers moved up, whatever the
/// "natural scrolling" setting is (the caller flips it using `isDirectionInvertedFromDevice`).
public struct SwipeDetector: Sendable {
    public enum Direction: Equatable, Sendable { case up, down }
    public enum Phase: Sendable { case began, changed, ended, momentum, none }

    public var threshold: Double = 28
    public var wheelGap: TimeInterval = 0.35

    private var dx = 0.0, dy = 0.0
    private var fired = false
    private var lastWheel: Date?

    public init() {}

    public mutating func feed(fingerDX: Double, fingerDY: Double, phase: Phase, at now: Date) -> Direction? {
        switch phase {
        case .momentum:
            return nil                                    // inertia isn't the user's intent
        case .began:
            reset()
        case .ended:
            defer { reset() }
            return accumulate(fingerDX, fingerDY)
        case .none:
            if let last = lastWheel, now.timeIntervalSince(last) > wheelGap { reset() }
            lastWheel = now
        case .changed:
            break
        }
        return accumulate(fingerDX, fingerDY)
    }

    private mutating func accumulate(_ x: Double, _ y: Double) -> Direction? {
        dx += x; dy += y
        guard !fired, abs(dy) >= threshold, abs(dy) > 1.5 * abs(dx) else { return nil }
        fired = true
        return dy > 0 ? .up : .down
    }

    private mutating func reset() { dx = 0; dy = 0; fired = false }
}
