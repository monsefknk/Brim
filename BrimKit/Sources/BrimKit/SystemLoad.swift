import Foundation

/// CPU tick counters, as `host_statistics(HOST_CPU_LOAD_INFO)` reports them (cumulative since boot).
public struct CPUTicks: Equatable, Sendable {
    public var user, system, idle, nice: UInt64
    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) { self.user = user; self.system = system; self.idle = idle; self.nice = nice }

    /// Busy share of the time between two samples, 0…1. Counters are cumulative, so one sample alone
    /// would give the average since boot, not the load right now.
    public static func load(from a: CPUTicks, to b: CPUTicks) -> Double {
        func d(_ x: UInt64, _ y: UInt64) -> Double { y >= x ? Double(y - x) : 0 }   // a wrap or reset counts as no time
        let busy = d(a.user, b.user) + d(a.system, b.system) + d(a.nice, b.nice)
        let total = busy + d(a.idle, b.idle)
        return total > 0 ? busy / total : 0
    }
}

public enum MemoryLoad {
    /// "Memory Used" the way Activity Monitor counts it: app memory (internal minus purgeable pages),
    /// wired and compressed. Cached and free pages don't count, since the system gives them up on demand.
    public static func used(appPages activePages: UInt64, wiredPages: UInt64, compressedPages: UInt64, pageSize: UInt64, physical: UInt64) -> Double {
        guard physical > 0 else { return 0 }
        return min(1, Double((activePages + wiredPages + compressedPages) * pageSize) / Double(physical))
    }
}
