import AppKit
import BrimKit
import IOKit.ps
import Observation

@MainActor @Observable
final class BrimModel {
    enum Tab: String, CaseIterable { case focus = "Focus", shelf = "Shelf" }

    var isOpen = false
    var tab: Tab = .focus
    var timer = FocusTimer() { didSet { save() } }
    var shelf = Shelf() { didSet { save() } }
    var peek: Peek?
    var now = Date.now
    var dropTargeted = false

    private var queue = PeekQueue()
    private var clock: Timer?
    private var lastPower: (charging: Bool, percent: Int)?
    private let defaults = UserDefaults.standard

    init(restore: Bool = true) {
        guard restore else { return }
        if let d = defaults.data(forKey: "timer"), let t = try? JSONDecoder().decode(FocusTimer.self, from: d) { timer = t }
        if let d = defaults.data(forKey: "shelf"), let s = try? JSONDecoder().decode(Shelf.self, from: d) { shelf = s }
        shelf.prune()
    }

    func startClock() {
        clock = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        tick()
    }

    func tick() {
        now = .now
        if let finished = timer.tick(at: now) {
            NSSound(named: "Glass")?.play()
            post(Peek(key: "done", symbol: finished == .focus ? "checkmark.circle.fill" : "cup.and.saucer.fill",
                      text: finished == .focus ? "Focus done" : "Break over", priority: .alert, duration: 6))
        }
        if timer.isRunning {
            queue.post(Peek(key: "timer", symbol: timer.phase == .focus ? "timer" : "cup.and.saucer", text: FocusTimer.clock(timer.remaining(at: now)), priority: .ambient, duration: nil))
        } else {
            queue.remove(key: "timer")
        }
        if Int(now.timeIntervalSinceReferenceDate * 2) % 10 == 0 { checkPower() }
        peek = queue.current(at: now)
    }

    func post(_ p: Peek) { queue.post(p); peek = queue.current(at: now) }

    func toggleTimer() { timer.toggle(at: .now); tick() }
    func skip() { timer.skip(at: .now); tick() }
    func reset() { timer.reset(); tick() }

    func addToShelf(_ urls: [URL]) {
        let new = shelf.add(urls)
        tab = .shelf
        post(Peek(key: "shelf", symbol: "tray.and.arrow.down.fill", text: new == 0 ? "Already here" : "+\(new) · \(shelf.items.count) on shelf", duration: 2.5))
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(timer), forKey: "timer")
        defaults.set(try? JSONEncoder().encode(shelf), forKey: "shelf")
    }

    /// Battery peeks from IOKit's public power-source API: shown when the charger is connected or removed.
    private func checkPower() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any],
              let current = desc[kIOPSCurrentCapacityKey] as? Int, let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { return }
        let charging = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let percent = current * 100 / max
        defer { lastPower = (charging, percent) }
        guard let last = lastPower, last.charging != charging else { return }
        post(Peek(key: "power", symbol: charging ? "bolt.fill" : "battery.75percent", text: charging ? "Charging \(percent)%" : "On battery \(percent)%", priority: .info, duration: 3))
    }
}
