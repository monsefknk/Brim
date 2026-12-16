import Foundation

/// A colour picked from the screen, stored as 8-bit sRGB.
public struct Swatch: Codable, Equatable, Hashable, Sendable {
    public var r, g, b: UInt8
    public init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }

    /// From 0…1 components, rounded the way design tools do.
    public init(red: Double, green: Double, blue: Double) {
        func c(_ v: Double) -> UInt8 { UInt8((max(0, min(1, v)) * 255).rounded()) }
        self.init(r: c(red), g: c(green), b: c(blue))
    }

    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
    public var rgb: String { "rgb(\(r), \(g), \(b))" }

    /// WCAG relative luminance, used to pick readable text on top of the swatch.
    public var luminance: Double {
        func lin(_ v: UInt8) -> Double { let s = Double(v) / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// Black or white, whichever has more contrast on this colour.
    public var prefersDarkText: Bool { (luminance + 0.05) / 0.05 > 1.05 / (luminance + 0.05) }
}

/// The last few picked colours, newest first, without repeats.
public struct SwatchHistory: Codable, Equatable, Sendable {
    public private(set) var swatches: [Swatch] = []
    public var capacity = 6
    public init() {}
    public mutating func add(_ s: Swatch) {
        swatches.removeAll { $0 == s }
        swatches.insert(s, at: 0)
        if swatches.count > capacity { swatches.removeLast(swatches.count - capacity) }
    }
    public mutating func clear() { swatches = [] }
}

/// Keep-awake for a set time (or indefinitely).
public struct AwakeSession: Equatable, Sendable {
    public var until: Date?          // nil = until turned off
    public init(until: Date?) { self.until = until }

    public func isActive(at now: Date) -> Bool { until.map { now < $0 } ?? true }

    /// "Awake · 42 min", "Awake · 1:05", "Awake".
    public func label(at now: Date) -> String {
        guard let end = until else { return "Awake" }
        let minutes = Int((end.timeIntervalSince(now) / 60).rounded(.up))
        return minutes >= 60 ? String(format: "Awake · %d:%02d", minutes / 60, minutes % 60) : "Awake · \(max(1, minutes)) min"
    }
}
