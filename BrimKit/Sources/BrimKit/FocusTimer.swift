import Foundation

/// A focus/break timer that's pure state: give it "now" and it tells you where you are.
/// Every fourth break is a long one.
public struct FocusTimer: Equatable, Codable, Sendable {
    public enum Phase: String, Codable, Sendable { case focus, shortBreak, longBreak
        public var title: String { switch self { case .focus: "Focus" case .shortBreak: "Break" case .longBreak: "Long break" } }
    }

    public var focusLength: TimeInterval = 25 * 60
    public var shortBreak: TimeInterval = 5 * 60
    public var longBreak: TimeInterval = 15 * 60

    public private(set) var phase: Phase = .focus
    public private(set) var completedFocus = 0
    /// When the running phase ends; nil while paused or idle.
    public private(set) var endsAt: Date?
    /// Time left when paused (or the full length when idle).
    public private(set) var remainingWhenPaused: TimeInterval

    public init(focus: TimeInterval = 25 * 60, shortBreak: TimeInterval = 5 * 60, longBreak: TimeInterval = 15 * 60) {
        focusLength = focus; self.shortBreak = shortBreak; self.longBreak = longBreak
        remainingWhenPaused = focus
    }

    public var length: TimeInterval { switch phase { case .focus: focusLength case .shortBreak: shortBreak case .longBreak: longBreak } }
    public var isRunning: Bool { endsAt != nil }
    public var isIdle: Bool { endsAt == nil && remainingWhenPaused == length }

    public func remaining(at now: Date) -> TimeInterval {
        if let end = endsAt { return max(0, end.timeIntervalSince(now)) }
        return remainingWhenPaused
    }

    /// 0 at the start of the phase, 1 at the end.
    public func progress(at now: Date) -> Double { length > 0 ? 1 - remaining(at: now) / length : 1 }

    public mutating func start(at now: Date) { guard endsAt == nil else { return }; endsAt = now.addingTimeInterval(remainingWhenPaused) }
    public mutating func pause(at now: Date) { guard let _ = endsAt else { return }; remainingWhenPaused = remaining(at: now); endsAt = nil }
    public mutating func toggle(at now: Date) { isRunning ? pause(at: now) : start(at: now) }
    public mutating func reset() { endsAt = nil; remainingWhenPaused = length }

    /// Moves to the next phase immediately (and keeps running if it was running).
    public mutating func skip(at now: Date) {
        let wasRunning = isRunning
        advancePhase()
        endsAt = wasRunning ? now.addingTimeInterval(length) : nil
    }

    /// Call regularly. If the phase has ended, moves to the next one (paused, so the user chooses
    /// when to start it) and returns the phase that just finished. With `startsBreaks`, a break
    /// starts by itself; the session after it never does, as nobody may be back yet.
    public mutating func tick(at now: Date, startsBreaks: Bool = false) -> Phase? {
        guard let end = endsAt, now >= end else { return nil }
        let finished = phase
        advancePhase()
        endsAt = startsBreaks && finished == .focus ? now.addingTimeInterval(length) : nil
        return finished
    }

    private mutating func advancePhase() {
        switch phase {
        case .focus:
            completedFocus += 1
            phase = completedFocus % 4 == 0 ? .longBreak : .shortBreak
        case .shortBreak, .longBreak:
            phase = .focus
        }
        remainingWhenPaused = length
    }

    public static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
