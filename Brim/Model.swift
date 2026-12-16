import AppKit
import BrimKit
import EventKit
import IOKit.ps
import Observation
import ServiceManagement

@MainActor @Observable
final class BrimModel {
    enum Tab: String, CaseIterable { case focus = "Focus", shelf = "Shelf", next = "Next up", notes = "Notes" }
    enum CalendarAccess { case off, granted, denied }

    var isOpen = false
    var tab: Tab = .focus
    var timer = FocusTimer() { didSet { save() } }
    var shelf = Shelf() { didSet { save() } }
    var notes = "" { didSet { defaults.set(notes, forKey: "notes") } }
    var peek: Peek?
    var now = Date.now
    var dropTargeted = false

    // Settings
    var haptics = true { didSet { defaults.set(haptics, forKey: "haptics") } }
    var focusMinutes = 25 {
        didSet {
            defaults.set(focusMinutes, forKey: "focusMinutes")
            timer.focusLength = TimeInterval(focusMinutes * 60)
            if timer.phase == .focus && !timer.isRunning { timer.reset() }
        }
    }
    var calendarAccess = CalendarAccess.off
    var events: [AgendaEvent] = []

    private var queue = PeekQueue()
    private var clock: Timer?
    private var lastPower: (charging: Bool, percent: Int)?
    private var announced: [String: Set<Int>] = [:]
    private var lastEventLoad = Date.distantPast
    @ObservationIgnored private let store = EKEventStore()
    private let defaults = UserDefaults.standard

    init(restore: Bool = true) {
        guard restore else { return }
        if let d = defaults.data(forKey: "timer"), let t = try? JSONDecoder().decode(FocusTimer.self, from: d) { timer = t }
        if let d = defaults.data(forKey: "shelf"), let s = try? JSONDecoder().decode(Shelf.self, from: d) { shelf = s }
        notes = defaults.string(forKey: "notes") ?? ""
        if defaults.object(forKey: "haptics") != nil { haptics = defaults.bool(forKey: "haptics") }
        let minutes = defaults.integer(forKey: "focusMinutes")
        if minutes > 0 { focusMinutes = minutes }
        shelf.prune()
        if defaults.bool(forKey: "calendar"), EKEventStore.authorizationStatus(for: .event) == .fullAccess { calendarAccess = .granted }
    }

    func startClock() {
        clock = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { self.loadEvents() }
        }
        loadEvents()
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
        let halfSeconds = Int(now.timeIntervalSinceReferenceDate * 2)
        if halfSeconds % 10 == 0 { checkPower() }
        if now.timeIntervalSince(lastEventLoad) > 60 { loadEvents() }
        remindMeetings()
        peek = queue.current(at: now)
    }

    func post(_ p: Peek) { queue.post(p); peek = queue.current(at: now) }

    func toggleTimer() { timer.toggle(at: .now); tick() }
    func skip() { timer.skip(at: .now); tick() }
    func reset() { timer.reset(); tick() }

    func addToShelf(_ urls: [URL]) {
        let new = shelf.add(urls)
        tab = .shelf
        Haptics.tap(self, .generic)
        post(Peek(key: "shelf", symbol: "tray.and.arrow.down.fill", text: new == 0 ? "Already here" : "+\(new) · \(shelf.items.count) on shelf", duration: 2.5))
    }

    // MARK: Calendar

    func setCalendar(_ on: Bool) {
        defaults.set(on, forKey: "calendar")
        guard on else { calendarAccess = .off; events = []; return }
        Task {
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            calendarAccess = granted ? .granted : .denied
            loadEvents()
        }
    }

    func loadEvents() {
        lastEventLoad = .now
        guard calendarAccess == .granted else { return }
        let start = Date.now.addingTimeInterval(-6 * 3600)
        let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: .now)) ?? .now
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        events = found.map { e in
            AgendaEvent(id: (e.eventIdentifier ?? UUID().uuidString) + "\(e.startDate.timeIntervalSince1970)",
                        title: e.title ?? "Untitled", start: e.startDate, end: e.endDate, isAllDay: e.isAllDay,
                        joinURL: MeetingLink.find(in: e.url?.absoluteString, e.location, e.notes),
                        colorHex: e.calendar.map { Self.hex($0.color) })
        }
    }

    private func remindMeetings() {
        for e in Agenda.upcoming(events, at: now, limit: 3) {
            guard let mark = Agenda.dueMark(for: e, at: now, announced: announced[e.id] ?? []) else { continue }
            announced[e.id, default: []].insert(mark)
            let text = mark == 0 ? "\(e.title) now" : "\(e.title) · \(mark) min"
            post(Peek(key: "meeting", symbol: e.joinURL != nil ? "video.fill" : "calendar", text: text,
                      priority: mark <= 1 ? .alert : .info, duration: mark <= 1 ? 12 : 6))
        }
    }

    var upcoming: [AgendaEvent] { Agenda.upcoming(events, at: now) }

    // MARK: Login item

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { post(Peek(key: "login", symbol: "exclamationmark.triangle", text: "Move Brim to Applications first", priority: .alert, duration: 4)) }
        }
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

    static func hex(_ c: NSColor) -> String {
        guard let s = c.usingColorSpace(.sRGB) else { return "8E8E93" }
        return String(format: "%02X%02X%02X", Int(s.redComponent * 255), Int(s.greenComponent * 255), Int(s.blueComponent * 255))
    }
}

/// Force Touch trackpad feedback. It's only felt while a finger is on the trackpad, which is exactly
/// when the pointer is being moved onto the notch.
@MainActor
enum Haptics {
    static func tap(_ model: BrimModel, _ pattern: NSHapticFeedbackManager.FeedbackPattern = .levelChange) {
        guard model.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
