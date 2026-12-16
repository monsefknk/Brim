import Foundation

/// A calendar event, reduced to what the notch needs.
public struct AgendaEvent: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var joinURL: URL?
    public var colorHex: String?

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, joinURL: URL? = nil, colorHex: String? = nil) {
        self.id = id; self.title = title; self.start = start; self.end = end; self.isAllDay = isAllDay; self.joinURL = joinURL; self.colorHex = colorHex
    }
}

public enum Agenda {
    /// What's on now and what's next, skipping all-day events and things that have ended.
    public static func upcoming(_ events: [AgendaEvent], at now: Date, limit: Int = 3) -> [AgendaEvent] {
        Array(events.filter { !$0.isAllDay && $0.end > now }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }.prefix(limit))
    }

    /// Reminder marks, in minutes before the start.
    public static let marks = [10, 5, 1, 0]

    /// The reminder mark that's due for an event, if any, that hasn't been announced yet.
    /// A mark is due from its minute until the next mark, so a Mac waking from sleep at T-3
    /// still gets the 5-minute reminder rather than nothing.
    public static func dueMark(for e: AgendaEvent, at now: Date, announced: Set<Int>) -> Int? {
        let minutes = e.start.timeIntervalSince(now) / 60
        guard minutes > -1, minutes <= Double(marks[0]) else { return nil }
        guard let mark = marks.filter({ Double($0) >= minutes }).min(),
              !announced.contains(mark),
              !announced.contains(where: { $0 < mark }) else { return nil }
        return mark
    }

    /// "in 4 min", "now", "ends in 20 min", "at 14:30".
    public static func relative(_ e: AgendaEvent, at now: Date, calendar: Calendar = .current) -> String {
        if e.start <= now { return "ends in \(max(1, Int((e.end.timeIntervalSince(now) / 60).rounded(.up)))) min" }
        let minutes = Int((e.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 1 { return "now" }
        if minutes < 60 { return "in \(minutes) min" }
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(e.start, inSameDayAs: now) ? "HH:mm" : "EEE HH:mm"
        return "at " + f.string(from: e.start)
    }
}

/// Finds a video-call link in an event's URL, location or notes.
public enum MeetingLink {
    private static let patterns = [
        #"https://[\w.-]*zoom\.us/(j|my|w)/[^\s<>"]+"#,
        #"https://meet\.google\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}[^\s<>"]*"#,
        #"https://teams\.microsoft\.com/l/meetup-join/[^\s<>"]+"#,
        #"https://teams\.live\.com/meet/[^\s<>"]+"#,
        #"https://[\w.-]*webex\.com/[^\s<>"]+"#,
        #"https://facetime\.apple\.com/join[^\s<>"]+"#,
    ]

    public static func find(in texts: String?...) -> URL? {
        for text in texts.compactMap({ $0 }) {
            for p in patterns {
                if let r = text.range(of: p, options: [.regularExpression, .caseInsensitive]) {
                    var s = String(text[r])
                    while let last = s.last, ".,;)>]".contains(last) { s.removeLast() }
                    if let url = URL(string: s) { return url }
                }
            }
        }
        return nil
    }
}
