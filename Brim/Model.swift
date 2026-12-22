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
        case player = "Music", focus = "Focus", shelf = "Shelf", next = "Next up", notes = "Notes", mirror = "Mirror", tools = "Tools"
        var symbol: String {
            switch self {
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
                if openToPlayer { tab = .player }
                shelf.prune()
                refreshTrack(); sampleLoad()
            }
            scheduleClock()
            tick()
        }
    }
    var tab: Tab = .player { didSet { updateCamera() } }
    // Saved only when they actually change: tick() runs the timer's mutating check often.
    var timer = FocusTimer() { didSet { if timer != oldValue { save(); scheduleClock() } } }
    var shelf = Shelf() { didSet { if shelf != oldValue { save() } } }
    var notes = "" { didSet { defaults?.set(notes, forKey: "notes") } }
    var peek: Peek?
    var now = Date.now
    var dropTargeted = false

    // Settings
    var haptics = true { didSet { defaults?.set(haptics, forKey: "haptics") } }
    var focusMinutes = 25 {
        didSet {
            defaults?.set(focusMinutes, forKey: "focusMinutes")
            timer.focusLength = TimeInterval(focusMinutes * 60)
            if timer.phase == .focus && !timer.isRunning { timer.reset() }
        }
    }
    var playerSource = PlayerSource.automatic {
        didSet { defaults?.set(playerSource.rawValue, forKey: "playerSource"); track = nil; playerHint = nil; refreshTrack() }
    }
    var artworkStyle = ArtworkStyle.vinyl { didSet { defaults?.set(artworkStyle.rawValue, forKey: "artworkStyle") } }
    var openToPlayer = true { didSet { defaults?.set(openToPlayer, forKey: "openToPlayer") } }
    /// A tiny cover and level meter beside the closed notch while music plays.
    var musicInNotch = true { didSet { defaults?.set(musicInNotch, forKey: "musicInNotch"); if musicInNotch { refreshTrack() }; tick() } }
    var batteryInNotch = true { didSet { defaults?.set(batteryInNotch, forKey: "batteryInNotch"); tick() } }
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
    var levelBars = true { didSet { defaults?.set(levelBars, forKey: "levelBars") } }
    var headphonePopups = true { didSet { defaults?.set(headphonePopups, forKey: "headphonePopups") } }
    var update: Release?
    var updateStatus: String?
    var trackFetchedAt = Date.now
    /// The cover of the current song, and a colour taken from it for the player's glow.
    var artwork: NSImage?
    var artworkTint: Color = Palette.lavender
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
    private var clock: Timer?
    private var batteryAlerts = BatteryAlerts()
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
        if defaults.object(forKey: "openToPlayer") != nil { openToPlayer = defaults.bool(forKey: "openToPlayer") }
        if defaults.object(forKey: "batteryInNotch") != nil { batteryInNotch = defaults.bool(forKey: "batteryInNotch") }
        if defaults.object(forKey: "showLyrics") != nil { showLyrics = defaults.bool(forKey: "showLyrics") }
        if defaults.object(forKey: "levelBars") != nil { levelBars = defaults.bool(forKey: "levelBars") }
        if defaults.object(forKey: "headphonePopups") != nil { headphonePopups = defaults.bool(forKey: "headphonePopups") }
        shelf.prune()
        if defaults.bool(forKey: "calendar"), EKEventStore.authorizationStatus(for: .event) == .fullAccess { calendarAccess = .granted }
    }

    private var clockInterval: TimeInterval = 0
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
        checkPower()
        loadEvents()
        if musicInNotch { refreshTrack() }
        scheduleClock()
        tick()
    }

    /// Ticks only as often as what's on screen needs: twice a second while the notch is open or a
    /// message is about to expire, once a second for a running timer, every 5 s otherwise. The
    /// tolerance lets macOS coalesce the wake-ups with other work.
    func scheduleClock() {
        let interval: TimeInterval = isOpen || peek?.duration != nil ? 0.5 : timer.isRunning ? 1 : 5
        guard interval != clockInterval else { return }
        clockInterval = interval
        clock?.invalidate()
        let t = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { self.tick() } }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }

    func tick() {
        let at = Date.now
        // `now` drives redraws; publish it only when something on screen depends on the time.
        if isOpen || timer.isRunning { now = at }
        if let finished = timer.tick(at: at) {
            NSSound(named: "Glass")?.play()
            post(Peek(key: "done", symbol: finished == .focus ? "checkmark.circle.fill" : "cup.and.saucer.fill",
                      text: finished == .focus ? "Focus done" : "Break over", priority: .alert, duration: 6))
        }
        if timer.isRunning {
            queue.post(Peek(key: "timer", symbol: timer.phase == .focus ? "timer" : "cup.and.saucer", text: FocusTimer.clock(timer.remaining(at: at)), priority: .ambient, duration: nil))
        } else {
            queue.remove(key: "timer")
        }
        if isOpen {
            let whole = Int(at.timeIntervalSinceReferenceDate)
            if whole % 2 == 0 { sampleLoad() }
            // Music and Spotify announce changes, so this is a safety net; a browser tab says nothing,
            // so YouTube Music is read every 2 s while the notch is open.
            if whole % (playerSource == .youtubeMusic ? 2 : 15) == 0 { refreshTrack() }
        }
        // Music playing rests beside the notch; otherwise the battery level, when nothing else is there.
        let musicShows = musicInNotch && !timer.isRunning && track?.isPlaying == true
        if musicShows {
            queue.post(Peek(key: "music", symbol: "music.note", text: "", priority: .ambient, duration: nil))
        } else {
            queue.remove(key: "music")
        }
        if batteryInNotch, !timer.isRunning, !musicShows, let b = battery {
            queue.post(Peek(key: "battery", symbol: b.symbol, text: "\(b.percent)%", priority: .ambient, duration: nil))
        } else {
            queue.remove(key: "battery")
        }
        if at.timeIntervalSince(lastEventLoad) > 300 { loadEvents() }   // the store also notifies on changes
        remindMeetings(at: at)
        if let a = awake, !a.isActive(at: at) {
            stopAwake()
            post(Peek(key: "awake", symbol: "moon.zzz.fill", text: "Sleep allowed", duration: 3))
        }
        publishPeek(at: at)
    }

    private func publishPeek(at date: Date) {
        let p = queue.current(at: date)
        if p != peek { peek = p }
        scheduleClock()
    }

    func post(_ p: Peek) { queue.post(p); publishPeek(at: .now) }

    func toggleTimer() { timer.toggle(at: .now); tick() }
    func skip() { timer.skip(at: .now); tick() }
    func reset() { timer.reset(); tick() }

    func addToShelf(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let new = shelf.add(urls)
        tab = .shelf
        Haptics.tap(self, .generic)
        post(Peek(key: "shelf", symbol: "tray.and.arrow.down.fill", text: new == 0 ? "Already here" : "+\(new) · \(shelf.items.count) on shelf", duration: 2.5))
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
    }

    private func remindMeetings(at date: Date) {
        for e in Agenda.upcoming(events, at: date, limit: 3) {
            guard let mark = Agenda.dueMark(for: e, at: date, announced: announced[e.id] ?? []) else { continue }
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
        defaults?.set(try? JSONEncoder().encode(timer), forKey: "timer")
        defaults?.set(try? JSONEncoder().encode(shelf), forKey: "shelf")
    }

    /// Reads the internal battery through IOKit's public power-source API. Peeks when the charger is
    /// connected or removed, and warns at 20, 10 and 5 percent.
    func checkPower() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let source = list.first(where: {
                  (IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any])?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
              }),
              let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
              let reading = BatteryReading(description: desc) else { return }
        defer { if battery != reading { battery = reading } }
        if let last = battery, last.pluggedIn != reading.pluggedIn {
            quietLevelsUntil = .now.addingTimeInterval(2)
            post(Peek(key: "power", symbol: reading.pluggedIn ? "bolt.fill" : "powerplug",
                      text: reading.pluggedIn ? "Charging \(reading.percent)%" : "On battery", priority: .info, duration: 3))
        }
        if let mark = batteryAlerts.check(reading) {
            post(Peek(key: "lowBattery", symbol: "battery.25percent", text: "Battery \(mark)%", priority: .alert, duration: 6))
            Haptics.tap(self, .generic)
        }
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
                if image == nil, let search = CatalogArtwork.searchURL(for: track) {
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
        artworkTint = image.flatMap(Self.tint(of:)) ?? Palette.lavender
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
                self.tab = .tools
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
