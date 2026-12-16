import Foundation

/// One reading of the internal battery, from IOKit's power-source description.
public struct BatteryReading: Equatable, Sendable {
    public var percent: Int
    public var pluggedIn: Bool
    public var charging: Bool
    /// Minutes, when macOS has an estimate (it reports -1 while it's still working one out).
    public var minutesToEmpty: Int?
    public var minutesToFull: Int?

    public init(percent: Int, pluggedIn: Bool, charging: Bool, minutesToEmpty: Int? = nil, minutesToFull: Int? = nil) {
        self.percent = max(0, min(100, percent)); self.pluggedIn = pluggedIn; self.charging = charging
        self.minutesToEmpty = minutesToEmpty.flatMap { $0 >= 0 ? $0 : nil }
        self.minutesToFull = minutesToFull.flatMap { $0 >= 0 ? $0 : nil }
    }

    /// Builds a reading from the dictionary `IOPSGetPowerSourceDescription` returns.
    public init?(description d: [String: Any]) {
        guard let current = d["Current Capacity"] as? Int, let max = d["Max Capacity"] as? Int, max > 0 else { return nil }
        self.init(percent: Int((Double(current) / Double(max) * 100).rounded()),
                  pluggedIn: (d["Power Source State"] as? String) == "AC Power",
                  charging: d["Is Charging"] as? Bool ?? false,
                  minutesToEmpty: d["Time to Empty"] as? Int, minutesToFull: d["Time to Full Charge"] as? Int)
    }

    public var isLow: Bool { !pluggedIn && percent <= 20 }

    /// An SF Symbol that matches the level, with a bolt while charging.
    public var symbol: String {
        if charging { return "battery.100percent.bolt" }
        if pluggedIn { return "powerplug.fill" }
        switch percent {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    /// "2:15 left", "Full in 0:40", "Charging", "Charged", or "On hold" when the charger is connected
    /// but macOS is holding the level (Optimized Battery Charging or a charge limit). nil while
    /// running on battery without an estimate yet.
    public var detail: String? {
        if charging { return minutesToFull.map { "Full in " + Self.hm($0) } ?? "Charging" }
        if pluggedIn { return percent >= 100 ? "Charged" : "On hold" }
        return minutesToEmpty.map { Self.hm($0) + " left" }
    }

    /// A longer explanation for tooltips and VoiceOver.
    public var explanation: String {
        if charging { return "Charging" + (minutesToFull.map { ", full in " + Self.hm($0) } ?? "") }
        if pluggedIn {
            return percent >= 100 ? "Plugged in and fully charged"
                : "Plugged in. macOS is holding the charge at \(percent)% (Optimized Battery Charging or a charge limit), so it's running on power without charging."
        }
        return "On battery" + (minutesToEmpty.map { ", about " + Self.hm($0) + " left" } ?? "")
    }

    static func hm(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }
}

/// Low-battery warnings at 20%, 10% and 5%, each once per discharge.
public struct BatteryAlerts: Sendable {
    public static let marks = [20, 10, 5]
    private var announced: Set<Int> = []
    public init() {}

    /// The warning to show for this reading, if one is due. Plugging in re-arms them all.
    public mutating func check(_ r: BatteryReading) -> Int? {
        if r.pluggedIn { announced = []; return nil }
        // The lowest mark at or above the level: dropping from 25% straight to 8% warns once, at 10.
        guard let mark = Self.marks.filter({ r.percent <= $0 }).min(), !announced.contains(mark) else { return nil }
        announced.formUnion(Self.marks.filter { $0 >= mark })
        return mark
    }
}
