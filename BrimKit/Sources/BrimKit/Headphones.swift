import Foundation

/// What connected, for the right pictures.
public enum HeadphoneKind: Equatable, Sendable {
    case airPods, airPodsOpen, airPodsPro, airPodsMax, beats, headphones, speaker

    /// Two buds and a case, each with a level of its own.
    public var hasBuds: Bool { self == .airPods || self == .airPodsOpen || self == .airPodsPro }

    /// SF Symbols: left, right and case for buds; the thing itself for the rest.
    public func symbol(_ part: HeadphonePart) -> String {
        switch (self, part) {
        case (.airPods, .left): "airpod.left"
        case (.airPods, .right): "airpod.right"
        case (.airPods, _): "airpods.chargingcase.fill"
        case (.airPodsOpen, .left): "airpod.gen3.left"
        case (.airPodsOpen, .right): "airpod.gen3.right"
        case (.airPodsOpen, _): "airpods.gen3.chargingcase.wireless.fill"
        case (.airPodsPro, .left): "airpodpro.left"
        case (.airPodsPro, .right): "airpodpro.right"
        case (.airPodsPro, _): "airpodspro.chargingcase.wireless.fill"
        case (.airPodsMax, _): "airpodsmax"
        case (.beats, _): "beats.headphones"
        case (.headphones, _): "headphones"
        case (.speaker, _): "hifispeaker.fill"
        }
    }

    /// From the name alone, which is all there is at first. People rename their AirPods, so Apple's
    /// product number, when it's known, decides.
    public init(name: String, productID: String? = nil, type: String? = nil) {
        switch productID?.lowercased() {
        case "0x2002", "0x200f": self = .airPods
        case "0x2013", "0x2019", "0x201b": self = .airPodsOpen
        case "0x200e", "0x2014", "0x2024", "0x2027": self = .airPodsPro
        case "0x200a", "0x201f": self = .airPodsMax
        default:
            let n = name.lowercased()
            self = n.contains("airpods max") ? .airPodsMax : n.contains("airpods pro") ? .airPodsPro
                : n.contains("airpods") ? .airPods : n.contains("beats") ? .beats
                : type?.lowercased().contains("speaker") == true ? .speaker : .headphones
        }
    }
}

public enum HeadphonePart: CaseIterable, Sendable { case left, right, `case`, whole }

/// One answer from `system_profiler -json SPBluetoothDataType` about a connected device.
public struct HeadphoneReport: Equatable, Sendable {
    public var kind: HeadphoneKind
    /// 0…1. Empty while the device hasn't said.
    public var levels: [HeadphonePart: Double]

    public init(kind: HeadphoneKind, levels: [HeadphonePart: Double]) { self.kind = kind; self.levels = levels }

    public init?(named name: String, inProfilerJSON data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bt = (root["SPBluetoothDataType"] as? [[String: Any]])?.first else { return nil }
        // Only connected devices: the others list the levels they had last time.
        for entry in bt["device_connected"] as? [[String: Any]] ?? [] {
            for (device, value) in entry where !device.isEmpty && (name.contains(device) || device.contains(name)) {
                guard let info = value as? [String: Any] else { continue }
                func level(_ key: String) -> Double? {
                    (info["device_batteryLevel" + key] as? String).flatMap { Double($0.filter(\.isNumber)) }.map { min(1, $0 / 100) }
                }
                let apple = (info["device_vendorID"] as? String)?.lowercased() == "0x004c"
                kind = HeadphoneKind(name: device, productID: apple ? info["device_productID"] as? String : nil, type: info["device_minorType"] as? String)
                levels = [:]
                if kind.hasBuds {
                    levels[.left] = level("Left") ?? level("Main")
                    levels[.right] = level("Right") ?? level("Main")
                    levels[.case] = level("Case")
                } else {
                    levels[.whole] = level("Main") ?? [level("Left"), level("Right")].compactMap { $0 }.min()
                }
                return
            }
        }
        return nil
    }
}

/// Headphones that just connected: what the notch shows, and for how long.
public struct HeadphoneArrival: Equatable, Sendable, Identifiable {
    public struct Reading: Equatable, Sendable { public var level: Double; public var at: Date }

    /// The buds have landed and the rings may fill.
    public static let landed: TimeInterval = 0.85

    public let id = UUID()
    public var name: String
    public var kind: HeadphoneKind
    public let startedAt: Date
    public private(set) var readings: [HeadphonePart: Reading] = [:]

    public init(name: String, kind: HeadphoneKind, at now: Date) { self.name = name; self.kind = kind; startedAt = now }

    /// Adds what a report says. A level seen before is corrected without filling its ring again.
    public mutating func learn(_ report: HeadphoneReport, at now: Date) {
        kind = report.kind
        for (part, level) in report.levels {
            readings[part] = Reading(level: level, at: readings[part]?.at ?? max(now, startedAt.addingTimeInterval(Self.landed)))
        }
    }

    public var isComplete: Bool { kind.hasBuds ? readings.count >= 3 : !readings.isEmpty }

    /// Three seconds or so to read the levels, and never more than nine in all.
    public var endsAt: Date {
        guard let last = readings.values.map(\.at).max() else { return startedAt.addingTimeInterval(4.5) }
        return min(last.addingTimeInterval(3.4), startedAt.addingTimeInterval(9))
    }
}

/// Decides when a connection is news. Core Audio lists a device, makes it the output and sometimes
/// drops it for a moment when a call starts; that's still one arrival.
public struct ArrivalGate: Sendable {
    private var present: Set<String>
    private var lastSeen: [String: Date] = [:]
    private var lastShown: [String: Date] = [:]
    public init(present: Set<String> = []) { self.present = present }

    /// The devices there are now; returns the one that just came, if any.
    public mutating func update(_ now: Set<String>, at date: Date) -> String? {
        for gone in present.subtracting(now) { lastSeen[gone] = date }
        let new = now.subtracting(present).filter { date.timeIntervalSince(lastSeen[$0] ?? .distantPast) > 5 }
        present = now
        return new.sorted().first { show($0, at: date) }
    }

    /// The device became the sound output: news too, unless it was just shown.
    public mutating func chosen(_ id: String, at date: Date) -> Bool { show(id, at: date) }

    private mutating func show(_ id: String, at date: Date) -> Bool {
        guard date.timeIntervalSince(lastShown[id] ?? .distantPast) > 20 else { return false }
        lastShown[id] = date
        return true
    }
}

/// Movement as a function of time, so any moment can be drawn on its own.
public enum Motion {
    /// 0 before it starts, settling on 1, with some overshoot when `damping` is below 1.
    public static func spring(_ t: Double, response: Double, damping: Double) -> Double {
        guard t > 0 else { return 0 }
        let w = 2 * Double.pi / response, d = min(0.999, damping), wd = w * (1 - d * d).squareRoot()
        return 1 - exp(-d * w * t) * (cos(wd * t) + d * w / wd * sin(wd * t))
    }
    /// 0 to 1 over `length`, starting at `start`.
    public static func ramp(_ t: Double, from start: Double, over length: Double) -> Double { min(1, max(0, (t - start) / length)) }
    /// Fast at first, gentle at the end.
    public static func easeOut(_ x: Double) -> Double { 1 - pow(1 - min(1, max(0, x)), 3) }
}
