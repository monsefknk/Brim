import AppKit
import AudioToolbox
import BrimKit
import CoreAudio
import IOKit
import SwiftUI

// MARK: - Volume, brightness and headphones

/// Watches the sound output and the built-in display's brightness and posts a slim bar beside the
/// notch when either changes, and a pop-up when headphones become the output. Everything here is an
/// event from Core Audio or the I/O registry; nothing is polled.
@MainActor
final class LevelWatcher {
    private let model: BrimModel
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var quietUntil = Date.distantPast
    private var display: io_registry_entry_t = 0
    private var notifications: IONotificationPortRef?
    private var interest: io_object_t = 0
    private var brightness = BrightnessWatch()
    private var arrivals = ArrivalGate()
    static weak var shared: LevelWatcher?

    init(model: BrimModel) { self.model = model }

    func start() {
        Self.shared = self
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.outputChanged(announce: true) }
        }
        arrivals = ArrivalGate(present: Set(Self.bluetoothOutputs().keys))     // already there: no news
        var list = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.devicesChanged() }
        }
        outputChanged(announce: false)
        watchBrightness()
    }

    // Volume

    /// Volume listeners are plain functions: Swift wraps a closure in a new block for every call, so
    /// Core Audio never found the one to remove, and every switch of output left another behind.
    private func outputChanged(announce: Bool) {
        var volume = volumeAddress, mute = muteAddress
        if device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListener(device, &volume, outputLevelChanged, nil)
            AudioObjectRemovePropertyListener(device, &mute, outputLevelChanged, nil)
        }
        device = Self.defaultOutput()
        quietUntil = .now.addingTimeInterval(1)     // switching devices isn't a volume change
        guard device != kAudioObjectUnknown else { return }
        AudioObjectAddPropertyListener(device, &volume, outputLevelChanged, nil)
        AudioObjectAddPropertyListener(device, &mute, outputLevelChanged, nil)
        if announce, Self.isBluetooth(device), let id = Self.text(device, kAudioDevicePropertyDeviceUID), arrivals.chosen(id, at: .now) {
            announceHeadphones(Self.text(device, kAudioObjectPropertyName) ?? "Headphones")
        }
    }

    fileprivate func volumeChanged(on changed: AudioObjectID) {
        if changed == device, model.isOpen { model.volume = level }
        guard changed == device, Date.now > quietUntil, model.showsWhileClosed, model.levelBars, !model.isOpen, let v = Self.volume(of: device) else { return }
        let muted = Self.isMuted(device) || v < 0.005
        NotchController.log("brim: volume \(Int((v * 100).rounded()))%\(muted ? " muted" : "")")
        let symbol = muted ? "speaker.slash.fill" : v < 0.34 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        model.post(Peek(key: "level", symbol: symbol, text: muted ? "Muted" : "\(Int((v * 100).rounded()))%",
                        priority: .alert, duration: 1.6, level: muted ? 0 : Double(v)))
    }

    /// The volume now, or nil when the output has none that can be set (many displays).
    var level: Double? {
        var addr = volumeAddress, canSet = DarwinBoolean(false)
        guard let v = Self.volume(of: device), AudioObjectIsPropertySettable(device, &addr, &canSet) == noErr, canSet.boolValue else { return nil }
        return Self.isMuted(device) ? 0 : Double(v)
    }

    func setVolume(_ level: Double) {
        var addr = volumeAddress, v = Float32(level)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        guard level > 0, Self.isMuted(device) else { return }
        var mute = muteAddress, off = UInt32(0)
        AudioObjectSetPropertyData(device, &mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
    }

    private var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }
    private var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutput() -> AudioObjectID {
        var id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func volume(of device: AudioObjectID) -> Float32? {
        var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                              mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &addr), AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &v) == noErr else { return nil }
        return v
    }

    private static func isMuted(_ device: AudioObjectID) -> Bool {
        var m = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &addr) else { return false }
        return AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &m) == noErr && m != 0
    }

    private static func isBluetooth(_ device: AudioObjectID) -> Bool {
        var t = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &t) == noErr else { return false }
        return t == kAudioDeviceTransportTypeBluetooth || t == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func text(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    /// The Bluetooth devices that can play sound now: their identifiers and names.
    private static func bluetoothOutputs() -> [String: String] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [:] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [:] }
        var found: [String: String] = [:]
        for id in ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size) where isBluetooth(id) {
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var bytes = UInt32(0)
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0, let uid = text(id, kAudioDevicePropertyDeviceUID) else { continue }
            found[uid] = text(id, kAudioObjectPropertyName) ?? "Headphones"
        }
        return found
    }

    // Headphones

    private func devicesChanged() {
        let outputs = Self.bluetoothOutputs()
        if let id = arrivals.update(Set(outputs.keys), at: .now), let name = outputs[id] { announceHeadphones(name) }
    }

    private func announceHeadphones(_ name: String) {
        guard model.animates(.headphones) else { return }
        NotchController.log("brim: headphones connected")
        askForLevels(name, for: model.showArrival(name: name, kind: HeadphoneKind(name: name)))
    }

    /// The levels come in over the first seconds, often the buds before the case, so it asks a few times.
    private func askForLevels(_ name: String, for id: UUID) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["-json", "-detailLevel", "basic", "SPBluetoothDataType"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let report = HeadphoneReport(named: name, inProfilerJSON: data)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let shown = self.model.learn(report, for: id), !shown.isComplete else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self.askForLevels(name, for: id) } }
                }
            }
        }
    }

    // Brightness

    /// The built-in display's registry entry carries its light output and announces every change.
    private func watchBrightness() {
        var entries: io_iterator_t = 0
        let match = ["IOProviderClass": "IOService", "IOPropertyExistsMatch": "IOMFBBrightnessLevel"] as CFDictionary
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &entries) == KERN_SUCCESS else { return }
        while case let entry = IOIteratorNext(entries), entry != 0 {
            if display == 0, Self.number(entry, "external") != 1, Self.number(entry, "BLNitsCap") != nil { display = entry } else { IOObjectRelease(entry) }
        }
        IOObjectRelease(entries)
        guard display != 0, let port = IONotificationPortCreate(kIOMainPortDefault) else {
            NotchController.log("brim: no built-in display to watch")
            return
        }
        notifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        let added = IOServiceAddInterestNotification(port, display, kIOGeneralInterest, { _, _, _, _ in
            MainActor.assumeIsolated { LevelWatcher.shared?.brightnessChanged() }
        }, nil, &interest)
        NotchController.log("brim: watching brightness, now \(readBrightness().map { "\(Int(($0 * 100).rounded()))%" } ?? "unknown") (\(added))")
        brightnessChanged()

        // The screen fades out and in around sleep; that isn't someone changing it.
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LevelWatcher.shared?.brightness.quiet(until: .distantFuture) }
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LevelWatcher.shared?.brightness.quiet(until: .now.addingTimeInterval(3)) }
        }
    }

    private static func number(_ entry: io_registry_entry_t, _ key: String) -> Double? {
        (IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue
    }

    private func readBrightness() -> Double? {
        guard let light = Self.number(display, "IOMFBBrightnessLevel"), let full = Self.number(display, "BLNitsCap") else { return nil }
        return BrightnessCurve.slider(light: light, full: full)
    }

    private func brightnessChanged() {
        guard let b = readBrightness() else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        guard brightness.feed(b, idle: idle, at: .now), Date.now > model.quietLevelsUntil, model.showsWhileClosed, model.levelBars else { return }
        NotchController.log("brim: brightness \(Int((b * 100).rounded()))%")
        model.post(Peek(key: "level", symbol: b < 0.5 ? "sun.min.fill" : "sun.max.fill", text: "\(Int((b * 100).rounded()))%",
                        priority: .alert, duration: 1.6, level: b))
    }
}

/// Core Audio calls this on a thread of its own.
private func outputLevelChanged(_ device: AudioObjectID, _ count: UInt32, _ addresses: UnsafePointer<AudioObjectPropertyAddress>,
                                _ context: UnsafeMutableRawPointer?) -> OSStatus {
    DispatchQueue.main.async { MainActor.assumeIsolated { LevelWatcher.shared?.volumeChanged(on: device) } }
    return noErr
}

// MARK: - Lyrics, AirDrop and updates

extension BrimModel {
    /// Fetches timed lyrics once per song from LRCLIB: the exact song first, then a search by title.
    /// If the network failed, the same song is tried again a minute later at the earliest.
    func loadLyrics(for track: Track?) {
        guard showLyrics, let track else { return }
        let key = track.songKey
        guard lyricsGate.shouldFetch(key, at: .now) else { return }
        lyrics = nil
        guard let exact = LyricsSource.requestURL(for: track) else { return }
        Task {
            var found: Lyrics?
            do {
                found = LyricsSource.lyrics(fromResponse: try await Self.askLyrics(exact))
                if found == nil, let search = LyricsSource.searchURL(for: track) {
                    found = LyricsSource.lyrics(fromSearchResponse: try await Self.askLyrics(search), for: track)
                }
            } catch {
                self.lyricsGate.failed(key, at: .now)
            }
            guard key == self.lyricsGate.key else { return }
            self.lyrics = found
            NotchController.log("brim: lyrics for \(key): \(found.map { "\($0.lines.count) lines" } ?? "none")")
        }
    }

    /// Throws when LRCLIB couldn't answer; "not found" is an answer.
    private static func askLyrics(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Brim (https://github.com/monsefknk/Brim)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 || status >= 500 { throw URLError(.badServerResponse) }
        return data
    }

    /// Sends files with AirDrop. Brim stays in the background, so it comes forward first or the
    /// AirDrop window can open behind other apps.
    /// Returns false when this Mac can't send them.
    @discardableResult
    func airDrop(_ paths: [String]) -> Bool {
        guard !paths.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return false }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        if service.canPerform(withItems: urls) {
            Front.take()
            // The service only keeps a weak hold on this.
            let sender = AirDropSender { [weak self] in self?.airDropped(urls) }
            airDropSender = sender
            service.delegate = sender
            service.perform(withItems: urls)
            return true
        }
        post(Peek(key: "airdrop", symbol: "exclamationmark.circle", text: "AirDrop is off", duration: 3))
        return false
    }

    private func airDropped(_ urls: [URL]) {
        NotchController.log("brim: airdrop sent")
        airDropSender = nil
        guard animates(.airDrop), let first = urls.first else { return }
        let bytes = urls.reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        show(.happening(Happening(.airDrop(FileBatch(name: first.lastPathComponent, count: urls.count, bytes: bytes), sent: true), at: .now)))
    }

    static let releasesURL = URL(string: "https://api.github.com/repos/monsefknk/Brim/releases/latest")!
    static var appVersion: AppVersion {
        AppVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") ?? AppVersion("1.0")!
    }

    /// Asks GitHub for the newest release. Quietly on a schedule; with a message when asked.
    func checkForUpdates(manual: Bool) {
        if manual { updateStatus = "Checking…" }
        Task {
            var request = URLRequest(url: Self.releasesURL, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            guard let data = try? await URLSession.shared.data(for: request).0 else {
                if manual { self.updateStatus = "Couldn't reach GitHub. Try again later." }
                return
            }
            guard let release = Release.latest(fromResponse: data) else {
                if manual { self.updateStatus = "GitHub didn't give a clear answer. Try again later." }
                return
            }
            self.defaults?.set(Date.now.timeIntervalSince1970, forKey: "lastUpdateCheck")
            if release.version > Self.appVersion {
                self.update = release
                self.updateStatus = nil
                if manual || self.defaults?.string(forKey: "announcedUpdate") != release.version.description {
                    self.defaults?.set(release.version.description, forKey: "announcedUpdate")
                    self.post(Peek(key: "update", symbol: "arrow.down.circle.fill", text: "Brim \(release.version) is out", priority: .info, duration: 5))
                }
            } else if manual {
                self.updateStatus = "You're up to date (\(Self.appVersion))."
            }
        }
    }

    /// Checks at most once a day.
    func checkForUpdatesIfDue() {
        guard checksForUpdates else { return }
        let last = defaults?.double(forKey: "lastUpdateCheck") ?? 0
        if Date.now.timeIntervalSince1970 - last > 20 * 3600 { checkForUpdates(manual: false) }
    }

    /// Downloads the release, checks it's signed by the same developer as this copy, swaps it in
    /// once Brim has quit, and opens it again.
    func installUpdate() {
        guard let release = update else { return }
        guard let zip = release.zipURL else { NSWorkspace.shared.open(release.pageURL); return }
        updateStatus = "Downloading \(release.version)…"
        install(from: zip)
    }

    func install(from zip: URL) {
        let current = Bundle.main.bundleURL
        Task {
            do {
                let (file, _) = try await URLSession.shared.download(from: zip)
                let staged = try await Task.detached { try Updater.stage(zip: file, beside: current) }.value
                updateStatus = "Restarting…"
                try Updater.swapAfterQuit(current: current, with: staged)
                NSApp.terminate(nil)
            } catch {
                updateStatus = "Update failed: \(error.localizedDescription)."
                NotchController.log("brim: update failed: \(error.localizedDescription)")
            }
        }
    }
}

enum Updater {
    struct Failure: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    /// Unzips the download, checks it, and puts the new app next to the current one, under another
    /// name. Everything that can go wrong goes wrong here, while Brim is still running and can say so.
    static func stage(zip: URL, beside current: URL) throws -> URL {
        let files = FileManager.default
        let folder = current.deletingLastPathComponent()
        guard files.isWritableFile(atPath: folder.path) else { throw Failure("Brim can't change the folder it's in") }
        let dir = files.temporaryDirectory.appendingPathComponent("brim-update-\(UUID().uuidString)")
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: dir); try? files.removeItem(at: zip) }
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path]).status == 0 else { throw Failure("couldn't unzip the download") }
        let app = dir.appendingPathComponent("Brim.app")
        guard files.fileExists(atPath: app.path) else { throw Failure("the download has no Brim.app") }
        try verify(app)
        let staged = folder.appendingPathComponent(".Brim-update.app")
        try? files.removeItem(at: staged)
        do {
            guard run("/usr/bin/ditto", [app.path, staged.path]).status == 0 else { throw Failure("couldn't copy the new version") }
            try verify(staged)
        } catch {
            try? files.removeItem(at: staged)
            throw error
        }
        return staged
    }

    /// The signature is whole, from the same team as the running copy, and it's Brim.
    private static func verify(_ app: URL) throws {
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]).status == 0 else { throw Failure("the download's signature isn't valid") }
        guard let mine = team(of: Bundle.main.bundleURL), let theirs = team(of: app), mine == theirs else {
            throw Failure("the download isn't signed by the same developer")
        }
        guard Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier else { throw Failure("the download is a different app") }
    }

    /// Two renames, done by a small shell script once Brim has quit (it gives up after 30 seconds).
    /// If the second one fails, the old version goes back in place. Either way Brim opens again.
    static let swapScript = """
    n=0
    while kill -0 "$1" 2>/dev/null; do
      n=$((n+1)); if [ $n -gt 150 ]; then rm -rf "$3"; exit 1; fi
      sleep 0.2
    done
    old="$2.old"
    rm -rf "$old"
    if mv "$2" "$old"; then
      if mv "$3" "$2"; then rm -rf "$old"; else mv "$old" "$2"; fi
    fi
    rm -rf "$3"
    /usr/bin/open -g "$2"
    """

    static func swapAfterQuit(current: URL, with staged: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", swapScript, "brim-update", String(ProcessInfo.processInfo.processIdentifier), current.path, staged.path]
        try p.run()
    }

    private static func team(of app: URL) -> String? {
        let out = run("/usr/bin/codesign", ["-dv", app.path]).output
        guard let line = out.split(separator: "\n").first(where: { $0.hasPrefix("TeamIdentifier=") }) else { return nil }
        let team = String(line.dropFirst("TeamIdentifier=".count))
        return team == "not set" || team.isEmpty ? nil : team
    }

    private static func run(_ tool: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        guard (try? p.run()) != nil else { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

// MARK: - Welcome

@MainActor
final class WelcomeWindow {
    static let shared = WelcomeWindow()
    private var window: NSWindow?

    func show(model: BrimModel) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: WelcomeView(model: model) { [weak self] in self?.close() })
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { Front.giveBack() }
            }
            w.center()
            window = w
        }
        Front.take()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        UserDefaults.standard.set(true, forKey: "welcomed")
        window?.close()
    }
}

struct WelcomeView: View {
    @Bindable var model: BrimModel
    var done: () -> Void
    @State var page = 0
    private let pages = 3

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: hello
                case 1: tour
                default: privacy
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            .id(page)

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<pages, id: \.self) { i in
                        Capsule().fill(i == page ? Palette.accent : .white.opacity(0.2)).frame(width: i == page ? 18 : 6, height: 6)
                    }
                }
                Spacer()
                if page > 0 { Button("Back") { withAnimation(.snappy) { page -= 1 } }.buttonStyle(.plain).foregroundStyle(.secondary) }
                Button(page == pages - 1 ? "Start using Brim" : "Continue") {
                    if page == pages - 1 { done() } else { withAnimation(.snappy) { page += 1 } }
                }
                .buttonStyle(ProminentStyle())
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28).padding(.bottom, 24)
        }
        .frame(width: 560, height: 460)
        .background(
            Color(white: 0.075).ignoresSafeArea()
        )
        .environment(\.colorScheme, .dark)
        .tint(Palette.accent)
    }

    private var hello: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
            Text("Welcome to Brim").font(.system(size: 30, weight: .bold))
            Text("Your MacBook's notch, put to work.").font(.title3)
            Text("Move the pointer up to the notch and it opens. Move away and it closes.\nOr press ⌃ ⌥ B from anywhere.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.top, 6)
        }
        .padding(.horizontal, 40)
    }

    private var tour: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What's inside").font(.system(size: 24, weight: .bold))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 12) {
                TourItem(symbol: "music.note", title: "Music", text: "Apple Music, Spotify or YouTube Music, with lyrics.")
                TourItem(symbol: "timer", title: "Focus", text: "Pomodoro sessions traced along the notch.")
                TourItem(symbol: "tray", title: "Shelf", text: "Drag files to the notch to keep them or AirDrop them.")
                TourItem(symbol: "calendar", title: "Next up", text: "Your meetings, with a Join button.")
                TourItem(symbol: "house", title: "Home", text: "Music, your day, volume and your apps.")
                TourItem(symbol: "sparkles", title: "Animations", text: "AirPods, the charger and more drop out of the notch.")
            }
            Text("Settings and Quit live in the menu bar icon.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 32).padding(.top, 30)
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Only what you choose").font(.system(size: 24, weight: .bold))
            Text("macOS asks before Brim can use your music players, calendar or camera. Brim has no account and collects nothing; it only goes online for covers, lyrics and update checks.")
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                WelcomeRow(symbol: "music.note", title: "Music players", text: "Asked the first time a player is open.") { EmptyView() }
                Divider().opacity(0.4)
                WelcomeRow(symbol: "calendar", title: "Calendar", text: "For Next up and meeting reminders.") {
                    Toggle("", isOn: Binding(get: { model.calendarAccess == .granted }, set: { model.setCalendar($0) })).labelsHidden()
                }
                Divider().opacity(0.4)
                WelcomeRow(symbol: "text.quote", title: "Lyrics", text: "Song title, artist, album and length go to lrclib.net.") {
                    Toggle("", isOn: $model.showLyrics).labelsHidden()
                }
                Divider().opacity(0.4)
                WelcomeRow(symbol: "photo", title: "Missing covers", text: "Song title and artist go to Apple's iTunes catalogue.") {
                    Toggle("", isOn: $model.coverLookup).labelsHidden()
                }
                Divider().opacity(0.4)
                WelcomeRow(symbol: "power", title: "Open at login", text: "So the notch is always ready.") {
                    Toggle("", isOn: $model.opensAtLogin).labelsHidden()
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 4)
            .background(.white.opacity(0.06), in: .rect(cornerRadius: 14))
        }
        .padding(.horizontal, 32).padding(.top, 30)
    }
}

private struct TourItem: View {
    var symbol: String, title: String, text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.accent)
                .frame(width: 30, height: 30).background(Palette.accent.opacity(0.14), in: .rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct WelcomeRow<Trailing: View>: View {
    var symbol: String, title: String, text: String
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            trailing().toggleStyle(.switch).controlSize(.small)
        }
        .padding(.vertical, 9)
    }
}

// MARK: - The slim bar beside the notch

/// A thin level bar, for the right-hand wing.
struct SlimLevel: View {
    var level: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white).frame(width: max(4, g.size.width * level))
            }
        }
        .frame(height: 5)
        .animation(.snappy(duration: 0.18), value: level)
    }
}

/// Hears from macOS when an AirDrop has gone out.
@MainActor
final class AirDropSender: NSObject, NSSharingServiceDelegate {
    private let sent: () -> Void
    init(sent: @escaping () -> Void) { self.sent = sent }
    func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { sent(); Front.giveBack() }
    /// Also when it's cancelled.
    func sharingService(_ service: NSSharingService, didFailToShareItems items: [Any], error: any Error) { Front.giveBack() }
}
