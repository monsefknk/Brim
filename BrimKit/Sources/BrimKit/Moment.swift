import Foundation

/// The charger going in or out: what the notch shows, and for how long.
public struct PowerMoment: Equatable, Sendable, Identifiable {
    /// The plug touches the battery (or lets go of it).
    public static let contact: TimeInterval = 0.55

    public let id = UUID()
    public let connected: Bool
    /// Kept up to date while it shows: macOS starts charging, and has an estimate, a moment later.
    public var reading: BatteryReading
    public let startedAt: Date

    public init(connected: Bool, reading: BatteryReading, at now: Date) { self.connected = connected; self.reading = reading; startedAt = now }

    public var endsAt: Date { startedAt.addingTimeInterval(connected ? 4.4 : 3.6) }

    public var title: String {
        if !connected { return "Unplugged" }
        return reading.percent >= 100 ? "Fully Charged" : reading.charging ? "Charging" : "Plugged In"
    }
    public var detail: String {
        if !connected { return reading.pluggedIn ? "On battery" : reading.minutesToEmpty.map { BatteryReading.hm($0) + " left" } ?? "On battery" }
        if reading.percent >= 100 { return "Running on power" }
        if reading.charging { return reading.minutesToFull.flatMap { $0 > 0 ? "Full in " + BatteryReading.hm($0) : nil } ?? "Working out the time" }
        return "Running on power"
    }
}

/// The rest of what can happen: a session ending, the battery, a meeting, a drive, unlocking.
public struct Happening: Equatable, Sendable, Identifiable {
    public enum What: Equatable, Sendable {
        /// `next` is how long the phase after it lasts.
        case timer(finished: FocusTimer.Phase, next: TimeInterval)
        case batteryLow(BatteryReading)
        case batteryFull(BatteryReading)
        case meeting(title: String, start: Date, video: Bool)
        case drive(Drive)
        case unlocked(hour: Int, away: TimeInterval?)
        case airDrop(FileBatch, sent: Bool)
        case download(FileBatch)
    }

    public let id = UUID()
    public let what: What
    /// Set again when it had to wait for its turn.
    public internal(set) var startedAt: Date

    public init(_ what: What, at now: Date) { self.what = what; startedAt = now }

    public var kind: MomentKind {
        switch what {
        case .timer: .timer
        case .batteryLow: .lowBattery
        case .batteryFull: .fullBattery
        case .meeting: .meeting
        case .drive: .drive
        case .unlocked: .unlock
        case .airDrop: .airDrop
        case .download: .download
        }
    }

    public var length: TimeInterval {
        switch what {
        case .timer, .batteryLow: 5.2
        case .batteryFull, .drive, .airDrop, .download: 4.6
        case .meeting: 6
        case .unlocked: 3.4
        }
    }

    /// How long it's worth waiting for the notch to be free, or for someone to come back.
    public var patience: TimeInterval {
        switch what {
        case .timer: 30 * 60
        case .batteryLow, .batteryFull: 10 * 60
        case .meeting: 2 * 60
        case .drive: 15
        case .airDrop, .download: 60
        case .unlocked: 5
        }
    }

    /// For meetings: whole minutes until the start, when it shows.
    public var minutesLeft: Int {
        guard case .meeting(_, let start, _) = what else { return 0 }
        return max(0, Int((start.timeIntervalSince(startedAt) / 60 - 0.05).rounded(.up)))
    }

    public var title: String {
        switch what {
        case .timer(let finished, _): return finished == .focus ? "Focus Done" : "Break Over"
        case .batteryLow: return "Low Battery"
        case .batteryFull(let r): return r.percent >= 100 ? "Fully Charged" : "Charged to \(r.percent)%"
        case .meeting(let title, _, _): return title
        case .drive(let d): return d.name
        case .unlocked(let hour, _):
            if (5..<12).contains(hour) { return "Good Morning" }
            return (12..<18).contains(hour) ? "Good Afternoon" : "Good Evening"
        case .airDrop(let f, _), .download(let f): return f.title
        }
    }

    public var detail: String {
        switch what {
        case .timer(let finished, let next):
            let minutes = Int((next / 60).rounded())
            return finished == .focus ? "Time for a \(minutes) min break" : "Ready for \(minutes) min of focus?"
        case .batteryLow(let r):
            guard let left = r.minutesToEmpty, left > 0 else { return "Plug in soon" }
            return BatteryReading.hm(left) + " left, plug in soon"
        case .batteryFull: return "You can unplug now"
        case .meeting(_, _, let video):
            let when = minutesLeft == 0 ? "Starting now" : "Starts in \(minutesLeft) min"
            return video ? when + " · video call" : when
        case .drive(let d): return d.detail
        case .unlocked(_, let away):
            let minutes = Int((away ?? 0) / 60)
            if minutes < 1 { return "Welcome back" }
            if minutes < 60 { return "Away for \(minutes) min" }
            if minutes < 24 * 60 { return "Away for \(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min") }
            return "Welcome back"
        case .airDrop(let f, let sent): return f.detail(sent ? "Sent with AirDrop" : "Received with AirDrop")
        case .download(let f): return f.detail("Downloaded")
        }
    }
}

/// A disk that was just plugged in.
public struct Drive: Equatable, Sendable {
    public var name: String
    public var isCard: Bool
    /// Bytes. Nil when the disk doesn't say.
    public var total: Int64?, free: Int64?

    public init(name: String, isCard: Bool = false, total: Int64? = nil, free: Int64? = nil) {
        self.name = name; self.isCard = isCard; self.total = total; self.free = free
    }

    /// How full it is, 0…1.
    public var used: Double? {
        guard let total, let free, total > 0 else { return nil }
        return min(1, max(0, 1 - Double(free) / Double(total)))
    }

    public var detail: String {
        guard let total, let free, total > 0 else { return "Connected" }
        return "\(Self.size(free)) free of \(Self.size(total))"
    }

    /// Decimal units, as Finder counts them: "7.5 GB", "512 GB", "2 TB".
    static func size(_ bytes: Int64) -> String {
        var value = Double(max(0, bytes)), unit = 0
        let units = ["bytes", "KB", "MB", "GB", "TB"]
        while value >= 999.5, unit < units.count - 1 { value /= 1000; unit += 1 }
        let tenths = (value * 10).rounded() / 10
        let whole = value >= 10 || tenths == tenths.rounded()
        return (whole ? String(Int(value.rounded())) : String(format: "%.1f", tenths)) + " " + units[unit]
    }

    /// Real disks only. Disk images (every app download is one) and network folders mount all the
    /// time, and hidden system volumes aren't anyone's business.
    public static func isWorthShowing(connection: String?, isInternal: Bool, isNetwork: Bool, isHidden: Bool) -> Bool {
        let c = connection?.lowercased() ?? ""
        if isNetwork || isHidden || c.contains("virtual") || c.contains("disk image") { return false }
        return !isInternal || c.contains("secure digital")      // the built-in card slot counts as internal
    }
}

/// Decides when the battery is news: running low (at 20 and again at 10 percent), and done charging.
public struct BatteryWatch: Sendable {
    public enum Event: Equatable, Sendable { case low, full }
    /// Charging pauses for a moment now and then; it's only done after this long.
    static let settle: TimeInterval = 8

    private var lastMark: Int?
    private var hadCable: Bool?
    private var sawCharging = false
    private var stoppedAt: Date?
    public init() {}

    /// Charging stopped a moment ago: ask again soon.
    public var isWaiting: Bool { stoppedAt != nil }

    /// `cable` is whether a charger is attached, which isn't always what macOS runs on.
    public mutating func update(_ r: BatteryReading, cable: Bool, at now: Date) -> Event? {
        // Just started, or the cable was pulled this moment, which says how much is left by itself.
        let quiet = hadCable != false
        hadCable = cable
        guard cable else {
            sawCharging = false; stoppedAt = nil
            guard let mark = [10, 20].first(where: { r.percent <= $0 }), mark < lastMark ?? 100 else { return nil }
            lastMark = mark
            return quiet ? nil : .low
        }
        lastMark = nil
        if r.charging { sawCharging = true; stoppedAt = nil; return nil }
        guard sawCharging, r.percent >= 75 else { stoppedAt = nil; return nil }
        let since = stoppedAt ?? now
        stoppedAt = since
        guard now.timeIntervalSince(since) >= Self.settle else { return nil }
        sawCharging = false; stoppedAt = nil
        return .full
    }
}

/// Each animation has its own switch in Settings; the raw value is what's saved.
public enum MomentKind: String, CaseIterable, Sendable {
    case headphones, charger, lowBattery, fullBattery, timer, meeting, drive, airDrop, download, unlock

    /// Off until someone switches it on, because macOS then asks to let Brim into Downloads.
    public var needsDownloads: Bool { self == .airDrop || self == .download }
}

/// Something that just happened, shown by dropping the closed notch open for a few seconds.
public enum Moment: Equatable, Sendable, Identifiable {
    case headphones(HeadphoneArrival)
    case power(PowerMoment)
    case happening(Happening)

    public var id: UUID {
        switch self {
        case .headphones(let a): a.id
        case .power(let p): p.id
        case .happening(let h): h.id
        }
    }
    public var startedAt: Date {
        switch self {
        case .headphones(let a): a.startedAt
        case .power(let p): p.startedAt
        case .happening(let h): h.startedAt
        }
    }
    public var endsAt: Date {
        switch self {
        case .headphones(let a): a.endsAt
        case .power(let p): p.endsAt
        case .happening(let h): h.startedAt.addingTimeInterval(h.length)
        }
    }
    public var kind: MomentKind {
        switch self {
        case .headphones: .headphones
        case .power: .charger
        case .happening(let h): h.kind
        }
    }
}

/// One moment at a time. Headphones and the charger answer something a hand just did, so they show
/// at once or not at all; the others wait for their turn, for the notch to close, or for the Mac to
/// be unlocked.
public struct MomentLine: Sendable {
    public private(set) var current: Moment?
    private var waiting: [(happening: Happening, since: Date)] = []
    public init() {}

    /// `blocked`: the notch is open, or the screen is locked. `atOnce` is for the Play buttons.
    public mutating func add(_ m: Moment, at now: Date, blocked: Bool, atOnce: Bool = false) {
        if case .happening(let h) = m, !atOnce {
            // A disk with several partitions is still one disk.
            if h.kind == .drive, current?.kind == .drive { return }
            waiting.removeAll { $0.happening.kind == h.kind }
            waiting.insert((h, now), at: h.kind == .unlock ? 0 : waiting.count)
        } else if !blocked {
            // What it interrupts gets another turn, unless it had been seen anyway.
            if !atOnce, case .happening(let h)? = current, now.timeIntervalSince(h.startedAt) < h.length / 2 { waiting.insert((h, now), at: 0) }
            current = m
        }
        advance(at: now, blocked: blocked)
    }

    /// New details for what's showing.
    public mutating func replace(_ m: Moment) { if current?.id == m.id { current = m } }

    /// It's no longer true: the charger is back in, say.
    public mutating func forget(_ kind: MomentKind) {
        waiting.removeAll { $0.happening.kind == kind }
        if current?.kind == kind { current = nil }
    }

    /// Call when a moment has ended, and when the notch closes or the screen is unlocked.
    public mutating func advance(at now: Date, blocked: Bool) {
        if let c = current, blocked || c.endsAt.timeIntervalSince(now) < 0.05 { current = nil }
        waiting.removeAll { now.timeIntervalSince($0.since) > $0.happening.patience }
        guard !blocked, current == nil, !waiting.isEmpty else { return }
        var next = waiting.removeFirst().happening
        next.startedAt = now
        current = .happening(next)
    }
}
