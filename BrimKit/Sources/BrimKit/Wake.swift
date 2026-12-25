import Foundation

/// When the closed notch next has something to do. Nothing on it moves, so Brim sleeps until then
/// instead of looking at the clock every few seconds.
public enum Wake {
    /// Even with nothing planned it looks up once in a while, in case the clock or a calendar was changed.
    public static let atMost: TimeInterval = 60

    /// - Parameters:
    ///   - deadlines: the timer's end, the end of Keep Awake, the next calendar reading…; nil ones are skipped.
    ///   - soon: something is being waited for that macOS doesn't announce.
    public static func next(after now: Date, deadlines: [Date?], events: [AgendaEvent] = [], soon: Bool = false) -> Date {
        var next = now.addingTimeInterval(soon ? 5 : atMost)
        for case let d? in deadlines where d < next { next = d }
        for e in Agenda.upcoming(events, at: now) {
            for mark in Agenda.marks {
                let due = e.start.addingTimeInterval(-Double(mark) * 60)
                if due > now, due < next { next = due }
            }
        }
        // Something already late is handled at once, but never in a tight loop.
        return max(next, now.addingTimeInterval(0.05))
    }
}
