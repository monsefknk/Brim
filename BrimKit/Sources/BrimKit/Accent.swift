import Foundation

/// The colour Brim uses for the timer, today's date, buttons and anything switched on: the same as
/// macOS, or one the person picked.
public enum Accent: Equatable, Sendable {
    case system
    case custom(Swatch)

    public struct Preset: Equatable, Sendable, Identifiable {
        public let name: String
        public let swatch: Swatch
        public var id: String { name }
    }

    public static let presets: [Preset] = [
        Preset(name: "Lavender", swatch: Swatch(r: 0xA1, g: 0x96, b: 0xFF)),
        Preset(name: "Blue", swatch: Swatch(r: 0x4D, g: 0xA3, b: 0xFF)),
        Preset(name: "Pink", swatch: Swatch(r: 0xFF, g: 0x7A, b: 0xB6)),
        Preset(name: "Red", swatch: Swatch(r: 0xFF, g: 0x6B, b: 0x61)),
        Preset(name: "Orange", swatch: Swatch(r: 0xFF, g: 0xA6, b: 0x40)),
        Preset(name: "Yellow", swatch: Swatch(r: 0xFF, g: 0xD6, b: 0x4A)),
        Preset(name: "White", swatch: Swatch(r: 0xF2, g: 0xF2, b: 0xF7)),
    ]

    public init(saved: String?) { self = saved.flatMap(Swatch.init(hex:)).map(Accent.custom) ?? .system }
    public var saved: String { if case .custom(let s) = self { s.hex } else { "system" } }

    public var name: String {
        switch self {
        case .system: "Same as macOS"
        case .custom(let s): Self.presets.first { $0.swatch == s }?.name ?? "Custom (\(s.hex))"
        }
    }
}

public extension Swatch {
    /// "#A196FF" or "A196FF".
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return nil }
        self.init(r: UInt8(v >> 16), g: UInt8((v >> 8) & 0xFF), b: UInt8(v & 0xFF))
    }

    /// The same colour, lightened only as far as it takes to be seen on the black notch (a contrast
    /// of 4.5 to 1). A colour that's already bright enough comes back unchanged.
    var visibleOnBlack: Swatch {
        for step in 0...20 {
            let t = Double(step) / 20
            func mix(_ v: UInt8) -> Double { Double(v) / 255 + (1 - Double(v) / 255) * t }
            let s = step == 0 ? self : Swatch(red: mix(r), green: mix(g), blue: mix(b))
            if (s.luminance + 0.05) / 0.05 >= 4.5 { return s }
        }
        return Swatch(r: 255, g: 255, b: 255)
    }
}
