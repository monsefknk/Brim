import Foundation

/// Turns the built-in display's light output into the brightness slider's position. The slider follows
/// how bright a screen looks, not how much light it gives: halfway is a third of the light.
/// The points were read off a MacBook Air (M2); other panels are close enough for a slim bar.
public enum BrightnessCurve {
    private static let points: [(slider: Double, light: Double)] = [
        (0, 0), (0.0625, 0.00476), (0.125, 0.00874), (0.25, 0.0294), (0.375, 0.0990),
        (0.5, 0.3333), (0.625, 0.4283), (0.75, 0.5604), (0.875, 0.7442), (1, 1),
    ]

    /// - Parameters:
    ///   - light: the display's output now.
    ///   - full: its output at full brightness, in the same unit.
    public static func slider(light: Double, full: Double) -> Double? {
        guard full > 0, light >= 0, light.isFinite else { return nil }
        let x = min(1, light / full)
        guard let i = points.firstIndex(where: { $0.light >= x }), i > 0 else { return 0 }
        let a = points[i - 1], b = points[i]
        // Light grows by a factor per step, so in-between values are found on a log scale.
        let t = a.light > 0 ? log(x / a.light) / log(b.light / a.light) : x / b.light
        return a.slider + (b.slider - a.slider) * t
    }
}

/// Decides which brightness changes deserve the bar: someone pressing the keys or dragging the slider,
/// not the ambient light sensor's slow drift, the screen dimming because nobody's there, or a wake-up.
public struct BrightnessWatch: Sendable {
    /// A key press moves the level by a sixteenth, in one jump or as a quick fade.
    public var step = 0.03
    public var window: TimeInterval = 0.5
    /// Once the bar is up it follows smaller changes too, for this long after the last real step.
    public var follow: TimeInterval = 1.6
    public var idleLimit: TimeInterval = 30

    private var recent: [(at: Date, level: Double)] = []
    private var showingUntil = Date.distantPast
    private var quietUntil = Date.distantPast
    private var dimmed = false

    public init() {}

    /// Ignore changes until `date`: the screen is waking, or the charger changed.
    public mutating func quiet(until date: Date) { quietUntil = date }

    /// Feed every reading; returns true when the bar should show it.
    /// - Parameter idle: seconds since the person last touched the keyboard, mouse or trackpad.
    public mutating func feed(_ level: Double, idle: TimeInterval, at now: Date) -> Bool {
        guard let last = recent.last else { recent = [(now, level)]; return false }
        guard abs(level - last.level) > 0.001 else { return false }
        // Compare with where the level was half a second ago, so a fade counts as one step.
        while recent.count > 1, now.timeIntervalSince(recent[1].at) >= window { recent.removeFirst() }
        let change = level - recent[0].level
        recent.append((now, level))

        if now < quietUntil { recent = [(now, level)]; return false }
        if idle > idleLimit {
            if change <= -step { dimmed = true }
            return false
        }
        if dimmed {
            dimmed = false
            if level > last.level {           // someone's back, and the screen brightens again
                quietUntil = now.addingTimeInterval(1.5)
                recent = [(now, level)]
                return false
            }
        }
        if abs(change) >= step { showingUntil = now.addingTimeInterval(follow) }
        return now < showingUntil
    }
}
