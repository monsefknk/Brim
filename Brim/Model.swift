import AppKit
import AVFoundation
import BrimKit
import EventKit
import IOKit.ps
import IOKit.pwr_mgt
import Observation
import ServiceManagement
import SwiftUI

@MainActor @Observable
final class BrimModel {
    enum Tab: String, CaseIterable {
        case home = "Home", player = "Music", focus = "Focus", shelf = "Shelf", next = "Next up", notes = "Notes", clipboard = "Clipboard", mirror = "Mirror", tools = "Tools"
        /// What's saved, whatever the tab is called on screen.
        var key: String { String(describing: self) }
        var purpose: String {
            switch self {
            case .home: "Music, your day, volume and your apps"
            case .clipboard: "What you copied lately"
            case .player: "What's playing, with its cover and lyrics"
            case .focus: "The timer for sessions and breaks"
            case .shelf: "Files you drop on the notch"
            case .next: "Your next meetings"
            case .notes: "A small notepad"
            case .mirror: "A quick look at yourself"
            case .tools: "Colour picker and other small helpers"
            }
        }
        var symbol: String {
            switch self {
            case .home: "house"
            case .clipboard: "clipboard"
            case .player: "music.note"
            case .focus: "timer"
            case .shelf: "tray"
            case .next: "calendar"
            case .notes: "note.text"
            case .mirror: "person.crop.square"
            case .tools: "wrench.and.screwdriver"
            }
        }
    }
    enum CameraAccess { case unknown, granted, denied, missing }
    enum CalendarAccess { case off, granted, denied }

    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            updateCamera()
            if isOpen {
                if openToHome, tabs.shows(.home) { tab = .home }
                volume = LevelWatcher.shared?.level ?? volume
                shelf.prune()
                advanceMoments()
                refreshTrack()
                if tab == .tools { sampleLoad() }
            } else {
                // Whatever waited for the notch to close, once it has.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in MainActor.assumeIsolated { self?.advanceMoments() } }
            }
            scheduleClock()
            tick()
        }
    }
    var tab: Tab = .player {
        didSet {
            guard tab != oldValue else { return }
            turnsForward = (Tab.allCases.firstIndex(of: tab) ?? 0) > (Tab.allCases.firstIndex(of: oldValue) ?? 0)
            updateCamera()
            if isOpen, tab == .tools { sampleLoad() }
        }
    }
    /// Which way the last change of tabs went, so the new one comes in from that side.
    @ObservationIgnored private(set) var turnsForward = true
    /// The tabs chosen in Settings.
    private(set) var tabs = TabChoice(all: Tab.allCases)

    func setTab(_ t: Tab, shown: Bool) {
        tabs.set(t, shown: shown)
        defaults?.set(tabs.hidden.map(\.key).sorted(), forKey: "hiddenTabs")
        tab = tabs.nearest(to: tab)
        watchClipboard()
    }

    /// Goes to a tab, unless it's hidden.
    func go(to t: Tab) { if tabs.shows(t) { tab = t } }
    // Saved only when they actually change: tick() runs the timer's mutating check often.
    var timer = FocusTimer() { didSet { if timer != oldValue { save(); scheduleClock() } } }
    var shelf = Shelf() {
        didSet {
            guard shelf != oldValue else { return }
            save()
            discardCopies(before: oldValue.items.map(\.path), after: shelf.items.map(\.path))
        }
    }
    var notes = "" { didSet { defaults?.set(notes, forKey: "notes") } }
    var peek: Peek?
    var now = Date.now
    /// Files are being dragged over the notch, and over which of its two spots.
    var dropTargeted = false
    var dropSpot = DropSpot.shelf
    /// A line about the last drop, shown on the Shelf for a while.
    private(set) var shelfNote: String?
    @ObservationIgnored private var shelfNoteEnd: DispatchWorkItem?

    // Settings
    var haptics = true { didSet { defaults?.set(haptics, forKey: "haptics") } }
    var focusMinutes = 25 {
        didSet {
            defaults?.set(focusMinutes, forKey: "focusMinutes")
            timer.focusLength = TimeInterval(focusMinutes * 60)
            if timer.phase == .focus && !timer.isRunning { timer.reset() }
        }
    }
    /// A break begins as soon as a session is over.
    var startsBreaks = false { didSet { defaults?.set(startsBreaks, forKey: "startsBreaks") } }
    var playerSource = PlayerSource.automatic {
        didSet { defaults?.set(playerSource.rawValue, forKey: "playerSource"); track = nil; playerHint = nil; refreshTrack() }
    }
    var artworkStyle = ArtworkStyle.vinyl { didSet { defaults?.set(artworkStyle.rawValue, forKey: "artworkStyle") } }
    var openToHome = true { didSet { defaults?.set(openToHome, forKey: "openToHome") } }
    var homeApps = HomeApps() { didSet { defaults?.set(homeApps.paths, forKey: "homeApps") } }
    /// The sound output's volume, where it has one that can be set.
    var volume: Double?
    /// Off until switched on: a history of the clipboard is a lot to keep without asking.
    var keepsClipboard = false {
        didSet {
            guard keepsClipboard != oldValue else { return }
            defaults?.set(keepsClipboard, forKey: "keepsClipboard")
            watchClipboard()
        }
    }
    /// Only while it's switched on and its tab is in the notch.
    func watchClipboard() {
        let wanted = keepsClipboard && tabs.shows(.clipboard)
        if !wanted {
            clipClock?.invalidate()
            clipClock = nil
            clips.clear()
        }
        guard wanted, clipClock == nil, defaults != nil else { return }
        // From now on: what was copied before isn't taken. macOS has no notification for this, only a number to look at.
        clipCount = NSPasteboard.general.changeCount
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.readClipboard(.general) } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        clipClock = t
    }
    var clips = ClipHistory()
    var clipboardBlocked = false
    @ObservationIgnored var clipCount = 0
    @ObservationIgnored private var clipClock: Timer?
    /// A tiny cover and level meter beside the closed notch while music plays.
    var musicInNotch = true { didSet { defaults?.set(musicInNotch, forKey: "musicInNotch"); if musicInNotch { refreshTrack() }; tick() } }
    /// Off: nothing shows on screen until the pointer reaches the notch. On: what's playing, the
    /// timer, levels, reminders and short messages rest beside it.
    var showsWhileClosed = false { didSet { defaults?.set(showsWhileClosed, forKey: "showsWhileClosed"); tick() } }
    var accent = Accent.system { didSet { defaults?.set(accent.saved, forKey: "accent"); Theme.shared.use(accent) } }
    var battery: BatteryReading?
    var cameraAccess = CameraAccess.unknown
    @ObservationIgnored let camera = Camera()
    var swatches = SwatchHistory() { didSet { defaults?.set(try? JSONEncoder().encode(swatches), forKey: "swatches") } }
    var awake: AwakeSession?
    private var awakeAssertion: IOPMAssertionID = 0
    var track: Track?
    var lyrics: Lyrics?
    @ObservationIgnored var lyricsGate = FetchGate()
    var showLyrics = true { didSet { defaults?.set(showLyrics, forKey: "showLyrics"); if showLyrics { lyricsGate.reset(); loadLyrics(for: track) } else { lyrics = nil } } }
    /// Asks Apple's catalogue for a cover when the player has none.
    var coverLookup = true { didSet { defaults?.set(coverLookup, forKey: "coverLookup"); artworkGate.reset() } }
    var checksForUpdates = true { didSet { defaults?.set(checksForUpdates, forKey: "checksForUpdates") } }
    var levelBars = true { didSet { defaults?.set(levelBars, forKey: "levelBars") } }
    /// The animations switched off in Settings, and those that are off until switched on.
    private var animationsOff: Set<MomentKind> = [] { didSet { defaults?.set(animationsOff.map(\.rawValue).sorted(), forKey: "animationsOff") } }
    private var animationsOn: Set<MomentKind> = [] { didSet { defaults?.set(animationsOn.map(\.rawValue).sorted(), forKey: "animationsOn") } }
    /// macOS said no to the Downloads folder.
    var downloadsBlocked = false
    /// Set by `EventWatcher`: starts or stops looking at Downloads.
    @ObservationIgnored var downloadsSwitched: () -> Void = {}
    @ObservationIgnored var airDropSender: AirDropSender?
    /// Something that just happened (headphones, the charger): the notch drops open a little to show it.
    private(set) var moment: Moment?
    @ObservationIgnored private var line = MomentLine()
    @ObservationIgnored private var momentEnd: DispatchWorkItem?
    @ObservationIgnored private var batteryWatch = BatteryWatch()
    /// Set by `EventWatcher`: nobody is looking, so moments wait.
    @ObservationIgnored var isLocked = false { didSet { if isLocked != oldValue { advanceMoments() } } }
    @ObservationIgnored private var cableIn: Bool?
    var update: Release?
    var updateStatus: String?
    var trackFetchedAt = Date.now
    /// The cover of the current song, and a colour taken from it for the player's glow.
    var artwork: NSImage?
    var coverTint: Color?
    var artworkTint: Color { coverTint ?? Palette.accent }
    @ObservationIgnored private var artworkGate = FetchGate()
    /// Brightness changes are ignored until then: plugging in or out can change it by itself.
    @ObservationIgnored var quietLevelsUntil = Date.distantPast
    /// Shown in the player when the chosen source can't be read, with what to do about it.
    var playerHint: String?
    var cpu = 0.0
    var memory = 0.0
    private var lastTicks: CPUTicks?
    var calendarAccess = CalendarAccess.off
    var events: [AgendaEvent] = []

    private var queue = PeekQueue()
    @ObservationIgnored private var clock: Timer?
    private var announced: [String: Set<Int>] = [:]
    private var lastEventLoad = Date.distantPast
    @ObservationIgnored private let store = EKEventStore()
    /// Where everything is saved. Nil for demo models (README pictures, the stress run): they must
    /// never write over someone's real notes and shelf.
    @ObservationIgnored let defaults: UserDefaults?

    init(restore: Bool = true) {
        defaults = restore ? .standard : nil
        guard let defaults else { return }
        if let d = defaults.data(forKey: "timer"), let t = try? JSONDecoder().decode(FocusTimer.self, from: d) { timer = t }
        if let d = defaults.data(forKey: "shelf"), let s = try? JSONDecoder().decode(Shelf.self, from: d) { shelf = s }
        notes = defaults.string(forKey: "notes") ?? ""
        if defaults.object(forKey: "haptics") != nil { haptics = defaults.bool(forKey: "haptics") }
        let minutes = defaults.integer(forKey: "focusMinutes")
        if minutes > 0 { focusMinutes = minutes }
        if let d = defaults.data(forKey: "swatches"), let h = try? JSONDecoder().decode(SwatchHistory.self, from: d) { swatches = h }
        if let s = defaults.string(forKey: "playerSource").flatMap(PlayerSource.init) { playerSource = s }
        if let a = defaults.string(forKey: "artworkStyle").flatMap(ArtworkStyle.init) { artworkStyle = a }
        if defaults.object(forKey: "musicInNotch") != nil { musicInNotch = defaults.bool(forKey: "musicInNotch") }
        if let old = defaults.object(forKey: "openToHome") ?? defaults.object(forKey: "openToPlayer") { openToHome = old as? Bool ?? true }
        homeApps = defaults.stringArray(forKey: "homeApps").map { HomeApps($0) } ?? Self.dockApps()
        keepsClipboard = defaults.bool(forKey: "keepsClipboard")
        showsWhileClosed = defaults.bool(forKey: "showsWhileClosed")
        accent = Accent(saved: defaults.string(forKey: "accent"))
        Theme.shared.use(accent)
        // Both send song titles to someone else, so a new user switches them on. Whoever had them keeps them.
        let isNew = !defaults.bool(forKey: "welcomed")
        showLyrics = defaults.object(forKey: "showLyrics") == nil ? !isNew : defaults.bool(forKey: "showLyrics")
        coverLookup = defaults.object(forKey: "coverLookup") == nil ? !isNew : defaults.bool(forKey: "coverLookup")
        if defaults.object(forKey: "checksForUpdates") != nil { checksForUpdates = defaults.bool(forKey: "checksForUpdates") }
        if defaults.object(forKey: "levelBars") != nil { levelBars = defaults.bool(forKey: "levelBars") }
        if let off = defaults.stringArray(forKey: "animationsOff") {
            animationsOff = Set(off.compactMap(MomentKind.init))
        } else if defaults.object(forKey: "headphonePopups") != nil, !defaults.bool(forKey: "headphonePopups") {
            animationsOff = [.headphones]           // chosen in 1.3
        }
        animationsOn = Set((defaults.stringArray(forKey: "animationsOn") ?? []).compactMap(MomentKind.init))
        startsBreaks = defaults.bool(forKey: "startsBreaks")
        let hidden = defaults.stringArray(forKey: "hiddenTabs") ?? []
        tabs = TabChoice(all: Tab.allCases, hidden: Set(Tab.allCases.filter { hidden.contains($0.key) }))
        tab = tabs.nearest(to: .home)
        shelf.prune()
        if defaults.bool(forKey: "calendar"), EKEventStore.authorizationStatus(for: .event) == .fullAccess { calendarAccess = .granted }
    }

    @ObservationIgnored private var clockInterval: TimeInterval = 0
    private var powerSource: CFRunLoopSource?

    func startClock() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { self.loadEvents() }
        }
        // Event-driven instead of polling: macOS tells us when power or the playing track changes.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let model = Unmanaged<BrimModel>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { model.checkPower() }
        }, context)?.takeRetainedValue() {
            powerSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { _ in
                // Cheap and event-driven, so it runs while closed too when music shows beside the notch.
                MainActor.assumeIsolated { if self.isOpen || self.musicInNotch { self.refreshTrack() } }
            }
        }
        // The clock below stands still while the Mac sleeps, and jumps when the time is set.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.tick() }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.tick() }
        }
        // macOS remembers where the app was when it was added to the login items. Said again from
        // Applications, it can't point at a copy that has gone since.
        if defaults != nil, opensAtLogin, Bundle.main.bundlePath.hasPrefix("/Applications/") { try? SMAppService.mainApp.register() }
        watchClipboard()
        discardOldCopies()
        checkPower()
        loadEvents()
        if musicInNotch { refreshTrack() }
        scheduleClock()
        tick()
    }

    /// Ticks only as often as what's on screen needs: twice a second while the notch is open or a
    /// message is about to expire, once a second for a timer beside the notch. With nothing on
    /// screen it sleeps until something is due. The tolerance lets macOS coalesce the wake-ups.
    func scheduleClock() {
        let interval: TimeInterval = isOpen || peek?.duration != nil ? 0.5 : showsWhileClosed && timer.isRunning ? 1 : 0
        if interval == 0 {
            let next = Wake.next(after: .now, deadlines: [timer.endsAt, awake?.until, lastEventLoad.addingTimeInterval(300)],
                                 events: events, soon: batteryWatch.isWaiting)
            if let clock, clockInterval == 0, clock.isValid, abs(clock.fireDate.timeIntervalSince(next)) < 0.5 { return }
            clockInterval = 0
            clock?.invalidate()
            let t = Timer(fire: next, interval: 0, repeats: false) { _ in MainActor.assumeIsolated { self.tick() } }
            t.tolerance = min(1, max(0, next.timeIntervalSinceNow) * 0.1)
            RunLoop.main.add(t, forMode: .common)
            clock = t
            return
        }
        guard interval != clockInterval else { return }
        clockInterval = interval
        clock?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }

    /// How often the clock has gone, for `Bench`.
    @ObservationIgnored private(set) var ticks = 0

    func tick() {
        ticks += 1
        let at = Date.now
        // `now` drives redraws; publish it only when something on screen depends on the time.
        if isOpen || (timer.isRunning && showsWhileClosed) { now = at }
        if let finished = timer.tick(at: at, startsBreaks: startsBreaks) {
            // The open Focus tab shows it already.
            if animates(.timer), !(isOpen && tab == .focus) {
                show(.happening(Happening(.timer(finished: finished, next: timer.length), at: at)))
            } else {
                post(Peek(key: "done", symbol: finished == .focus ? "checkmark.circle.fill" : "cup.and.saucer.fill",
                          text: finished == .focus ? "Focus done" : "Break over", priority: .alert, duration: 6))
            }
            // With the bell, when that's on screen.
            DispatchQueue.main.asyncAfter(deadline: .now() + (moment?.kind == .timer ? TimerDoneView.impact : 0)) { NSSound(named: "Glass")?.play() }
        }
        if timer.isRunning {
            queue.post(Peek(key: "timer", symbol: timer.phase == .focus ? "timer" : "cup.and.saucer", text: FocusTimer.clock(timer.remaining(at: at)), priority: .ambient, duration: nil))
        } else {
            queue.remove(key: "timer")
        }
        if isOpen {
            let whole = Int(at.timeIntervalSinceReferenceDate)
            if whole % 2 == 0, tab == .tools { sampleLoad() }
            // Music and Spotify announce changes, so this is a safety net; a browser tab says nothing,
            // so YouTube Music is read every 2 s while the notch is open.
            if whole % (playerSource == .youtubeMusic ? 2 : 15) == 0 { refreshTrack() }
        }
        // Music playing rests beside the notch.
        let musicShows = musicInNotch && !timer.isRunning && track?.isPlaying == true
        if musicShows {
            queue.post(Peek(key: "music", symbol: "music.note", text: "", priority: .ambient, duration: nil))
        } else {
            queue.remove(key: "music")
        }
        if at.timeIntervalSince(lastEventLoad) > 300 { loadEvents() }   // the store also notifies on changes
        remindMeetings(at: at)
        if batteryWatch.isWaiting { checkPower(again: true) }
        if let a = awake, !a.isActive(at: at) {
            stopAwake()
            post(Peek(key: "awake", symbol: "moon.zzz.fill", text: "Sleep allowed", duration: 3))
        }
        publishPeek(at: at)
    }

    private func publishPeek(at date: Date) {
        if !showsWhileClosed { queue = PeekQueue() }     // dropped, not saved up for later
        let p = queue.current(at: date)
        if p != peek {
            if p?.key != peek?.key { NotchController.log("brim: beside the notch: \(p?.key ?? "nothing")") }
            peek = p
        }
        scheduleClock()
    }

    func post(_ p: Peek) { queue.post(p); publishPeek(at: .now) }

    // MARK: Moments

    func animates(_ kind: MomentKind) -> Bool { kind.needsDownloads ? animationsOn.contains(kind) : !animationsOff.contains(kind) }

    func setAnimates(_ kind: MomentKind, _ on: Bool) {
        guard kind.needsDownloads else {
            if on { animationsOff.remove(kind) } else { animationsOff.insert(kind) }
            return
        }
        if on { animationsOn.insert(kind) } else { animationsOn.remove(kind) }
        downloadsSwitched()
    }

    /// The open notch isn't interrupted: `MomentLine` decides what waits and what's dropped.
    func show(_ m: Moment, atOnce: Bool = false) {
        line.add(m, at: .now, blocked: isOpen || isLocked, atOnce: atOnce)
        showCurrentMoment()
    }

    func advanceMoments() {
        line.advance(at: .now, blocked: isOpen || isLocked)
        showCurrentMoment()
    }

    private func showCurrentMoment() {
        if moment != line.current {
            if moment?.id != line.current?.id { NotchController.log("brim: moment: \(line.current?.kind.rawValue ?? "none")") }
            moment = line.current
        }
        momentEnd?.cancel()
        guard let m = moment else { return }
        let end = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.advanceMoments() } }
        momentEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, m.endsAt.timeIntervalSinceNow), execute: end)
    }

    /// For pictures, which have no clock running.
    func setMoment(_ m: Moment?) { moment = m }

    @discardableResult
    func showArrival(name: String, kind: HeadphoneKind, atOnce: Bool = false) -> UUID {
        let a = HeadphoneArrival(name: name, kind: kind, at: .now)
        show(.headphones(a), atOnce: atOnce)
        return a.id
    }

    /// Adds battery levels to the arrival on screen; nil once it's gone or another took its place.
    func learn(_ report: HeadphoneReport?, for id: UUID) -> HeadphoneArrival? {
        guard case .headphones(var a) = moment, a.id == id else { return nil }
        if let report {
            a.learn(report, at: .now)
            if .headphones(a) != moment {
                NotchController.log("brim: headphone levels: \(a.readings.count) after \(String(format: "%.1f", Date.now.timeIntervalSince(a.startedAt))) s")
                line.replace(.headphones(a))
                showCurrentMoment()
            }
        }
        return a
    }

    /// The Play buttons in Settings: each animation with made-up content.
    func preview(_ kind: MomentKind) {
        func play(_ w: Happening.What) { show(.happening(Happening(w, at: .now)), atOnce: true) }
        switch kind {
        case .headphones: previewArrival()
        case .charger: previewPower()
        case .lowBattery: play(.batteryLow(BatteryReading(percent: 20, pluggedIn: false, charging: false, minutesToEmpty: 65)))
        case .fullBattery: play(.batteryFull(BatteryReading(percent: 100, pluggedIn: true, charging: false)))
        case .timer: play(.timer(finished: .focus, next: timer.shortBreak))
        case .meeting: play(.meeting(title: "Team Standup", start: .now.addingTimeInterval(5 * 60), video: true))
        case .drive: play(.drive(Drive(name: "My Drive", total: 512_000_000_000, free: 186_000_000_000)))
        case .airDrop:
            play(.airDrop(FileBatch(name: "Beach.heic", bytes: 2_400_000), sent: false))
            guard let first = moment?.id else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) {
                MainActor.assumeIsolated {
                    guard self.moment?.id == first else { return }
                    self.show(.happening(Happening(.airDrop(FileBatch(name: "Notes.pdf", bytes: 380_000), sent: true), at: .now)), atOnce: true)
                }
            }
        case .download: play(.download(FileBatch(name: "Holiday Video.mp4", bytes: 84_000_000)))
        case .unlock: play(.unlocked(hour: Calendar.current.component(.hour, from: .now), away: 12 * 60))
        }
    }

    /// The levels arrive a moment later, as real ones do.
    private func previewArrival() {
        let id = showArrival(name: "AirPods Pro", kind: .airPodsPro, atOnce: true)
        let sample = HeadphoneReport(kind: .airPodsPro, levels: [.left: 0.92, .right: 0.88, .case: 0.64])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { MainActor.assumeIsolated { _ = self.learn(sample, for: id) } }
    }

    /// The charger going in, and out again.
    private func previewPower() {
        var now = battery ?? BatteryReading(percent: 80, pluggedIn: true, charging: true)
        now.pluggedIn = true
        show(.power(PowerMoment(connected: true, reading: now, at: .now)), atOnce: true)
        guard let first = moment?.id else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            MainActor.assumeIsolated {
                guard self.moment?.id == first else { return }
                now.pluggedIn = false; now.charging = false
                self.show(.power(PowerMoment(connected: false, reading: now, at: .now)), atOnce: true)
            }
        }
    }

    func toggleTimer() { timer.toggle(at: .now); tick() }
    func skip() { timer.skip(at: .now); tick() }
    func reset() { timer.reset(); tick() }

    func addToShelf(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let new = shelf.add(urls)
        go(to: .shelf)
        Haptics.tap(self, .generic)
        if new == 0 { note(urls.count == 1 ? "That file is already here" : "Those files are already here") }
        post(Peek(key: "shelf", symbol: "tray.and.arrow.down.fill", text: new == 0 ? "Already here" : "+\(new) · \(shelf.items.count) on shelf", duration: 2.5))
    }

    /// Files let go over the open notch.
    func drop(_ urls: [URL], on spot: DropSpot) {
        guard !urls.isEmpty else { return }
        switch spot {
        case .shelf: addToShelf(urls)
        case .airDrop:
            NotchController.log("brim: dropped on AirDrop, files: \(urls.count)")
            if !airDrop(urls.map(\.path)) {
                addToShelf(urls)
                note("AirDrop isn't available, so it's on the Shelf")
            }
        }
    }

    func note(_ text: String?) {
        shelfNote = text
        shelfNoteEnd?.cancel()
        guard text != nil else { return }
        let end = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.shelfNote = nil } }
        shelfNoteEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: end)
    }

    // MARK: Calendar

    func setCalendar(_ on: Bool) {
        defaults?.set(on, forKey: "calendar")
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
        scheduleClock()         // the next reminder may be sooner now
    }

    private func remindMeetings(at date: Date) {
        for e in Agenda.upcoming(events, at: date, limit: 3) {
            guard let mark = Agenda.dueMark(for: e, at: date, announced: announced[e.id] ?? []) else { continue }
            announced[e.id, default: []].insert(mark)
            // Dropping open four times for one meeting would be too much: at five minutes, and at the start.
            if animates(.meeting), mark == 5 || mark == 0 {
                show(.happening(Happening(.meeting(title: e.title, start: e.start, video: e.joinURL != nil), at: date)))
                continue
            }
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
        defaults?.set(try? JSONEncoder().encode(timer), forKey: "timer")
        defaults?.set(try? JSONEncoder().encode(shelf), forKey: "shelf")
    }

    /// Reads the internal battery through IOKit's public power-source API, for the open notch.
    func checkPower(again: Bool = false) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let source = list.first(where: {
                  (IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any])?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
              }),
              let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              let reading = BatteryReading(description: desc) else { return }
        defer {
            if battery != reading { battery = reading }
            scheduleClock()         // a charge that just stopped is looked at again soon
        }
        if let last = battery, last.pluggedIn != reading.pluggedIn {
            quietLevelsUntil = .now.addingTimeInterval(2)
        }
        let cable = Self.cableConnected() ?? reading.pluggedIn
        if let before = cableIn, before != cable {
            NotchController.log("brim: charger \(cable ? "in" : "out") at \(reading.percent)%")
            line.forget(cable ? .lowBattery : .fullBattery)
            showCurrentMoment()
            if animates(.charger) { show(.power(PowerMoment(connected: cable, reading: reading, at: .now))) }
        } else if case .power(var p) = moment, p.connected == cable, p.reading != reading {
            p.reading = reading
            line.replace(.power(p))
            showCurrentMoment()
        }
        cableIn = cable
        switch batteryWatch.update(reading, cable: cable, at: .now) {
        case .low: if animates(.lowBattery) { show(.happening(Happening(.batteryLow(reading), at: .now))) }
        case .full: if animates(.fullBattery) { show(.happening(Happening(.batteryFull(reading), at: .now))) }
        case nil: break
        }
        // The two sources can be a moment apart; without this the cable would be noticed a minute late.
        if cable != reading.pluggedIn, !again {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in MainActor.assumeIsolated { self?.checkPower(again: true) } }
        }
    }

    /// Whether a charger is really attached. Apps that hold the charge can switch the adapter off,
    /// and then macOS says "on battery" with the cable still in.
    private static func cableConnected() -> Bool? {
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard battery != 0 else { return nil }
        defer { IOObjectRelease(battery) }
        return IORegistryEntryCreateCFProperty(battery, "AppleRawExternalConnected" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
    }

    // MARK: Now playing (AppleScript, only to players that are already running)

    /// Where the track is now, moving between the 2-second refreshes while it plays.
    func trackPosition(at now: Date) -> Double {
        guard let t = track else { return 0 }
        let p = t.isPlaying ? t.position + now.timeIntervalSince(trackFetchedAt) : t.position
        return max(0, t.duration > 0 ? min(t.duration, p) : p)
    }

    /// AppleScript waits for the player to answer, sometimes for a long while; that waiting happens here,
    /// one script at a time, never on the main thread that draws the notch.
    nonisolated static let scripts = DispatchQueue(label: "brim.scripts", qos: .userInitiated)
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false

    /// Runs a script and returns its answer, or nil and whether it failed. Call on `scripts` only.
    nonisolated static func run(_ source: String) -> (text: String?, data: Data?, failed: Bool) {
        var error: NSDictionary?
        let out = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return (out?.stringValue, out?.data, error != nil)
    }

    func refreshTrack() {
        if refreshing { refreshAgain = true; return }     // one at a time; a request meanwhile runs once after
        refreshing = true
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let players = playerSource.players
        Self.scripts.async {
            let (found, hint) = Self.readPlayers(players, running: running)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.refreshing = false
                    self.applyTracks(found, hint: hint, running: running)
                    if self.refreshAgain { self.refreshAgain = false; self.refreshTrack() }
                }
            }
        }
    }

    nonisolated private static func readPlayers(_ players: [Track.Player], running: Set<String>) -> ([Track], String?) {
        var found: [Track] = []
        var hint: String?
        for player in players {
            if let id = player.bundleID {
                guard running.contains(id) else { continue }
                if let out = run(NowPlayingParser.script(for: player)).text,
                   let t = NowPlayingParser.parse(out, player: player) { found.append(t) }
            } else {
                for browser in Browser.all where running.contains(browser.bundleID) {
                    let script = NowPlayingParser.browserScript(browser, javaScript: NowPlayingParser.youtubeMusicJS)
                    let answer = run(script)
                    if let out = answer.text, let t = NowPlayingParser.parse(out, player: .youtubeMusic, browser: browser) { found.append(t); break }
                    if answer.failed {
                        hint = browser.dialect == .safari
                            ? "In Safari, turn on Develop › Allow JavaScript from Apple Events."
                            : "In \(browser.name), turn on View › Developer › Allow JavaScript from Apple Events."
                    }
                }
                if found.isEmpty, hint == nil {
                    hint = Browser.all.contains(where: { running.contains($0.bundleID) })
                        ? "Open music.youtube.com and play something."
                        : "Open music.youtube.com in Chrome, Safari, Arc, Brave or Edge."
                }
            }
        }
        return (found, hint)
    }

    private func applyTracks(_ found: [Track], hint: String?, running: Set<String>) {
        // Keep a paused song on screen while its player is still open, even if it reports nothing.
        let stillOpen: Bool = {
            guard let last = track, playerSource.players.contains(last.player) else { return false }
            if let id = last.player.bundleID { return running.contains(id) }
            return last.browser.map { running.contains($0.bundleID) } ?? false
        }()
        let newTrack = TrackContinuity.resolve(found: found.first(where: \.isPlaying) ?? found.first,
                                               previous: track, playerStillOpen: stillOpen,
                                               positionNow: trackPosition(at: .now))
        let startedOrStopped = newTrack?.isPlaying != track?.isPlaying
        if newTrack != track { track = newTrack }
        if (newTrack == nil ? hint : nil) != playerHint { playerHint = newTrack == nil ? hint : nil }
        trackFetchedAt = .now
        loadArtwork(for: newTrack)
        loadLyrics(for: newTrack)
        if startedOrStopped && !isOpen { tick() }    // show or hide the music beside the notch now
    }

    func control(_ command: PlayerCommand) {
        guard let t = track else { return }
        let script = t.player == .youtubeMusic
            ? t.browser.map { NowPlayingParser.browserScript($0, javaScript: NowPlayingParser.youtubeMusicJS(command: command)) }
            : NowPlayingParser.appleScript(command, player: t.player)
        guard let script else { return }
        showCommand(command)
        Haptics.tap(self, .generic)
        Self.scripts.async {
            _ = Self.run(script)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { MainActor.assumeIsolated { self.refreshTrack() } }
        }
    }

    /// Shows a command's effect at once; the player's own answer follows a moment later.
    /// Works out the new value first and writes it once: reading `track` inside a write to it crashed.
    func showCommand(_ command: PlayerCommand) {
        guard let t = track else { return }
        let now = trackPosition(at: .now)
        var shown = t
        switch command {
        case .playPause: shown.isPlaying.toggle(); shown.position = now
        case .seek(let s): shown.position = s
        case .next, .previous: break
        }
        if shown != t { track = shown; trackFetchedAt = .now }
    }

    /// Opens the app (or tab) that's playing.
    func showPlayer() {
        guard let t = track else { return }
        if let id = t.player.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        } else if let url = URL(string: "https://music.youtube.com") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Fetches the cover once per song: Music hands over the image, the others an address.
    private func loadArtwork(for track: Track?) {
        guard let track else { return }       // keep the last cover while nothing is reported
        let key = track.songKey
        guard artworkGate.shouldFetch(key, at: .now) else { return }
        Task {
            if track.player == .music {
                let data = await withCheckedContinuation { done in
                    Self.scripts.async { done.resume(returning: Self.run(NowPlayingParser.musicArtworkScript).data) }
                }
                if let image = data.flatMap(NSImage.init(data:)) { self.setArtwork(image, key: key); return }
            }
            // The player's own cover address, or else Apple's catalogue (Music streams have no cover over AppleScript).
            var image: NSImage?
            do {
                if let address = track.artworkURL, let url = URL(string: address), url.scheme == "https" {
                    image = NSImage(data: try await URLSession.shared.data(from: url).0)
                }
                if image == nil, coverLookup, let search = CatalogArtwork.searchURL(for: track) {
                    let data = try await URLSession.shared.data(from: search).0
                    if let art = CatalogArtwork.artworkURL(fromSearchResponse: data, for: track) {
                        image = NSImage(data: try await URLSession.shared.data(from: art).0)
                    }
                }
            } catch {
                self.artworkGate.failed(key, at: .now)      // offline: try again in a while
            }
            self.setArtwork(image, key: key)
        }
    }

    private func setArtwork(_ image: NSImage?, key: String) {
        guard key == artworkGate.key else { return }    // a newer song arrived meanwhile
        NotchController.log("brim: cover for \(key): \(image.map { "\(Int($0.size.width))×\(Int($0.size.height))" } ?? "none")")
        artwork = image
        coverTint = image.flatMap(Self.tint(of:))
    }

    /// The cover's average colour, made bright enough to glow on black.
    static func tint(of image: NSImage) -> Color? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: min(1, sat * 1.3 + 0.1), brightness: max(0.75, b))
    }

    // MARK: System load (Mach host statistics, public and permission-free)

    private func sampleLoad() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        if ok == KERN_SUCCESS {
            let t = info.cpu_ticks
            let ticks = CPUTicks(user: UInt64(t.0), system: UInt64(t.1), idle: UInt64(t.2), nice: UInt64(t.3))
            if let last = lastTicks {
                let load = CPUTicks.load(from: last, to: ticks)
                if abs(load - cpu) >= 0.005 { cpu = load }
            }
            lastTicks = ticks
        }
        var vm = vm_statistics64()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let vmOK = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vmCount) }
        }
        if vmOK == KERN_SUCCESS {
            let app = UInt64(vm.internal_page_count) - min(UInt64(vm.internal_page_count), UInt64(vm.purgeable_count))
            let used = MemoryLoad.used(appPages: app, wiredPages: UInt64(vm.wire_count), compressedPages: UInt64(vm.compressor_page_count),
                                     pageSize: UInt64(sysconf(Int32(_SC_PAGESIZE))), physical: ProcessInfo.processInfo.physicalMemory)
            if abs(used - memory) >= 0.005 { memory = used }
        }
    }

    // MARK: Tools

    /// Keeps the display (and so the Mac) awake with a public power-management assertion.
    func startAwake(minutes: Int?) {
        stopAwake()
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Brim: Keep Awake" as CFString, &id)
        guard result == kIOReturnSuccess else { return }
        awakeAssertion = id
        let session = AwakeSession(until: minutes.map { Date.now.addingTimeInterval(TimeInterval($0 * 60)) })
        awake = session
        post(Peek(key: "awake", symbol: "cup.and.saucer.fill", text: session.label(at: .now), duration: 3))
    }

    func stopAwake() {
        if awakeAssertion != 0 { IOPMAssertionRelease(awakeAssertion); awakeAssertion = 0 }
        awake = nil
    }

    /// The system colour sampler (magnifier loupe); the hex code goes straight to the clipboard.
    func pickColor() {
        NSColorSampler().show { [weak self] color in
            guard let self, let c = color?.usingColorSpace(.sRGB) else { return }
            MainActor.assumeIsolated {
                let swatch = Swatch(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
                self.swatches.add(swatch)
                self.copy(swatch.hex)
                self.go(to: .tools)
                self.post(Peek(key: "color", symbol: "eyedropper.full", text: "\(swatch.hex) copied", duration: 3))
            }
        }
    }

    /// An area screenshot straight to the clipboard, using the system's own screencapture tool.
    func screenshot() {
        let before = NSPasteboard.general.changeCount
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-c"]
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, NSPasteboard.general.changeCount != before else { return }
                    self.post(Peek(key: "shot", symbol: "camera.viewfinder", text: "Screenshot copied", duration: 3))
                }
            }
        }
        try? p.run()
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Camera

    /// The camera runs only while the Mirror tab is visible in the open notch.
    private func updateCamera() {
        guard isOpen, tab == .mirror else { camera.stop(); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAccess = camera.hasDevice ? .granted : .missing
            camera.start()
        case .notDetermined:
            Task {
                let ok = await AVCaptureDevice.requestAccess(for: .video)
                cameraAccess = ok ? .granted : .denied
                updateCamera()
            }
        default:
            cameraAccess = .denied
        }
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

/// A capture session for the mirror, configured and run on its own queue (startRunning blocks).
final class Camera: @unchecked Sendable {
    let session = AVCaptureSession()
    /// One preview layer for the app's life, joined to the session before it ever runs. Views only host
    /// it; making a layer per view changed the session's connections on the main thread while
    /// `startRunning` read them on the camera queue, which crashed.
    let previewLayer: AVCaptureVideoPreviewLayer

    init() {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    }
    private let queue = DispatchQueue(label: "brim.camera")
    private var configured = false
    var hasDevice: Bool { AVCaptureDevice.default(for: .video) != nil }

    func start() {
        queue.async { [self] in
            if !configured {
                session.beginConfiguration()
                session.sessionPreset = .high
                if let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                    session.addInput(input)
                }
                session.commitConfiguration()
                configured = true
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }
}
