import AppKit
import BrimKit
import SwiftUI

/// Renders README images: the notch on a mock desktop (wallpaper + menu bar), with fixed state.
@MainActor
enum Snapshots {
    static let screenW: CGFloat = 1470, notch = CGSize(width: 179, height: 32)

    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)

        func model(_ setup: (BrimModel) -> Void) -> BrimModel {
            let m = BrimModel(restore: false)
            m.now = base
            m.showsWhileClosed = true
            setup(m)
            return m
        }
        // Two sessions already done, the third 9 min 18 s in.
        var t = FocusTimer(), x = base.addingTimeInterval(-3 * 3600)
        for _ in 0..<2 { t.start(at: x); x += t.length; _ = t.tick(at: x); t.skip(at: x) }
        t.start(at: base.addingTimeInterval(-9 * 60 - 18))
        let timer = t

        let running = model { m in
            m.timer = timer
            m.peek = Peek(key: "timer", symbol: "timer", text: FocusTimer.clock(timer.remaining(at: base)), priority: .ambient, duration: nil)
        }
        let shelf = model { m in
            m.shelf.add(["Quarterly report.pdf", "Hero image.png", "Invoice 0142.pdf", "Notes.md", "Logo final v3.svg"].map { URL(fileURLWithPath: "/tmp/brim-demo/" + $0) })
            m.tab = .shelf
            m.timer = timer
        }
        let focusOpen = model { m in m.timer = timer; m.tab = .focus }
        for spot in [DropSpot.shelf, .airDrop] {
            save(scene(model { m in m.tab = .shelf; m.dropTargeted = true; m.dropSpot = spot }, e: 1, crop: 300), dir.appending(path: "open-drop-\(spot.rawValue).png"))
        }
        save(scene(model { m in m.tab = .shelf }, e: 1, crop: 300), dir.appending(path: "empty-shelf.png"))
        save(scene(model { m in m.tab = .player }, e: 1, crop: 300), dir.appending(path: "empty-player.png"))
        let fewer = model { m in
            m.timer = timer; m.tab = .focus
            for t in [BrimModel.Tab.player, .next, .mirror, .notes] { m.setTab(t, shown: false) }
        }
        save(scene(fewer, e: 1, crop: 300), dir.appending(path: "fewer-tabs.png"))
        let nextUp = model { m in
            m.timer = timer; m.tab = .next; m.calendarAccess = .granted
            m.events = [
                AgendaEvent(id: "1", title: "Design review", start: base.addingTimeInterval(-20 * 60), end: base.addingTimeInterval(10 * 60), colorHex: "FF9F0A"),
                AgendaEvent(id: "2", title: "Standup", start: base.addingTimeInterval(4 * 60), end: base.addingTimeInterval(19 * 60),
                            joinURL: URL(string: "https://meet.google.com/abc-defg-hij"), colorHex: "0A84FF"),
                AgendaEvent(id: "3", title: "1:1 with Sam", start: base.addingTimeInterval(95 * 60), end: base.addingTimeInterval(125 * 60), colorHex: "BF5AF2"),
            ]
        }
        let battery = BatteryReading(percent: 82, pluggedIn: false, charging: false, minutesToEmpty: 263)
        let song = Track(player: .music, title: "Gymnopédie No. 1", artist: "Erik Satie", isPlaying: false, position: 74, duration: 187)
        let mirror = model { m in m.battery = battery; m.tab = .mirror; m.timer = timer; m.track = song; m.cpu = 0.23; m.memory = 0.61 }
        let tools = model { m in
            m.battery = battery; m.track = song; m.cpu = 0.23; m.memory = 0.61; m.tab = .tools; m.timer = timer
            m.awake = AwakeSession(until: base.addingTimeInterval(42 * 60))
            for hex in ["0A84FF", "FF9F0A", "1E1E2E", "F4E9D8", "A196FF"] {
                let v = UInt32(hex, radix: 16)!
                m.swatches.add(Swatch(r: UInt8(v >> 16), g: UInt8((v >> 8) & 0xFF), b: UInt8(v & 0xFF)))
            }
        }
        let meetingPeek = model { m in m.peek = Peek(key: "meeting", symbol: "video.fill", text: "Standup · 5 min", priority: .info) }
        let notes = model { m in
            m.timer = timer; m.tab = .notes
            m.notes = "Call the bank before 4\nIdeas: notch swipe to close ✓, calendar join button ✓\nBuy coffee beans"
        }

        // The player, with a made-up cover (no real album art in the repo).
        let cover = demoCover()
        func player(_ style: ArtworkStyle) -> BrimModel {
            model { m in
                m.battery = battery; m.cpu = 0.23; m.memory = 0.61; m.timer = timer; m.tab = .player
                m.calendarAccess = .granted; m.events = nextUp.events
                m.track = Track(player: .spotify, title: "Golden Hour Drive", artist: "Low Tide", album: "Coastline", isPlaying: true, position: 74, duration: 214)
                m.trackFetchedAt = base
                m.artworkStyle = style
                m.artwork = cover
                m.coverTint = BrimModel.tint(of: cover)
                // Made-up words for the made-up song.
                m.lyrics = Lyrics(lines: [.init(time: 60, text: "Windows down, the sun is getting low"),
                                          .init(time: 70, text: "Every mile is gold along the coast road"),
                                          .init(time: 80, text: "Hold the moment, let the evening go")])
            }
        }
        save(scene(player(.vinyl), e: 1, crop: 300), dir.appending(path: "open-player.png"))
        save(scene(player(.cover), e: 1, crop: 300), dir.appending(path: "open-player-cover.png"))
        let closedMusic = player(.vinyl)
        closedMusic.timer = FocusTimer()
        closedMusic.peek = Peek(key: "music", symbol: "music.note", text: "", priority: .ambient, duration: nil)
        save(scene(closedMusic, e: 0, crop: 120), dir.appending(path: "closed-music.png"))

        let home = player(.vinyl)
        home.tab = .home; home.volume = 0.62; home.timer = FocusTimer()
        home.homeApps = HomeApps(["Safari", "Mail", "Messages", "Notes", "Maps", "Photos", "Music", "Calendar"].map { "/System/Applications/\($0).app" }.map {
            FileManager.default.fileExists(atPath: $0) ? $0 : "/Applications/" + ($0 as NSString).lastPathComponent })
        save(scene(home, e: 1, crop: 300), dir.appending(path: "open-home.png"))
        let quiet = model { m in m.tab = .home; m.volume = 0.1; m.battery = battery }
        save(scene(quiet, e: 1, crop: 300), dir.appending(path: "empty-home.png"))
        save(scene(model { m in m.tab = .clipboard; m.battery = battery }, e: 1, crop: 300), dir.appending(path: "off-clipboard.png"))
        let clips = model { m in
            m.tab = .clipboard; m.battery = battery; m.keepsClipboard = true
            for t in ["let area = width * height", "The meeting moved to Thursday at three, same room as last time. Bring the printed plan.", "https://example.com/holiday-photos", "12 Harbour Street"] { m.clips.add(t) }
        }
        save(scene(clips, e: 1, crop: 300), dir.appending(path: "open-clipboard.png"))
        for m in [running, focusOpen, nextUp, shelf, notes] { m.battery = battery; m.track = song; m.cpu = 0.23; m.memory = 0.61; m.calendarAccess = .granted; m.events = nextUp.events }
        save(scene(running, e: 0, crop: 120), dir.appending(path: "closed-timer.png"))
        save(scene(focusOpen, e: 1, crop: 300), dir.appending(path: "open-focus.png"))
        save(scene(shelf, e: 1, crop: 300), dir.appending(path: "open-shelf.png"))
        save(scene(nextUp, e: 1, crop: 300), dir.appending(path: "open-next.png"))
        save(scene(notes, e: 1, crop: 300), dir.appending(path: "open-notes.png"))
        save(scene(meetingPeek, e: 0, crop: 120), dir.appending(path: "closed-meeting.png"))
        save(scene(tools, e: 1, crop: 300), dir.appending(path: "open-tools.png"))
        save(scene(mirror, e: 1, crop: 300), dir.appending(path: "open-mirror.png"))
        let volume = model { m in m.peek = Peek(key: "level", symbol: "speaker.wave.2.fill", text: "62%", priority: .alert, level: 0.62) }
        save(scene(volume, e: 0, crop: 120), dir.appending(path: "closed-volume.png"))
        // Frames for the open/close GIF.
        let frames = dir.appending(path: "frames")
        try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let n = 24
        for i in 0...n {
            let t = Double(i) / Double(n)
            let eased = 1 - pow(2, -9 * t) * cos(t * 7.5)          // spring-like overshoot
            save(scene(focusOpen, e: max(0, CGFloat(eased)), crop: 300), frames.appending(path: String(format: "f%03d.png", i)))
        }
    }

    /// Headphones, the charger and the other moments, as frames for GIFs and a few stills. The
    /// others share one picture, all at the same time.
    static func renderMoments(to dir: URL) {
        let base = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func model(_ m: Moment) -> BrimModel {
            let b = BrimModel(restore: false)
            b.now = base
            b.setMoment(m)
            return b
        }
        func frames(_ folder: String, _ count: Int, _ picture: (Double) -> some View) {
            let f = dir.appending(path: folder)
            try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            for i in 0..<count { autoreleasepool { save(picture(Double(i) / 25), f.appending(path: String(format: "%03d.png", i))) } }
        }
        func arrival(_ name: String, _ kind: HeadphoneKind, _ levels: [HeadphonePart: Double], after s: Double) -> BrimModel {
            var a = HeadphoneArrival(name: name, kind: kind, at: base)
            if s > 0 { a.learn(HeadphoneReport(kind: kind, levels: levels), at: base.addingTimeInterval(s)) }
            return model(.headphones(a))
        }
        func power(_ connected: Bool, _ percent: Int) -> BrimModel {
            let r = BatteryReading(percent: percent, pluggedIn: connected, charging: connected && percent < 100, minutesToEmpty: 263, minutesToFull: 48)
            return model(.power(PowerMoment(connected: connected, reading: r, at: base)))
        }
        func tile(_ m: BrimModel, _ t: Double) -> some View {
            scene(m, e: 0, crop: 200, momentTime: t).frame(width: 360, height: 200).clipped()
        }
        func grid(_ rows: [[BrimModel]], _ t: Double) -> some View {
            VStack(spacing: 8) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: 8) { ForEach(rows[r].indices, id: \.self) { tile(rows[r][$0], t) } }
                }
            }
        }
        func happening(_ w: Happening.What) -> BrimModel { model(.happening(Happening(w, at: base))) }

        let eight = [[happening(.timer(finished: .focus, next: 300)),
                    happening(.meeting(title: "Team Standup", start: base.addingTimeInterval(300), video: true)),
                    happening(.drive(Drive(name: "Holiday Photos", total: 512_000_000_000, free: 186_000_000_000))),
                    happening(.airDrop(FileBatch(name: "Beach.heic", bytes: 2_400_000), sent: false))],
                   [happening(.batteryLow(BatteryReading(percent: 20, pluggedIn: false, charging: false, minutesToEmpty: 65))),
                    happening(.batteryFull(BatteryReading(percent: 100, pluggedIn: true, charging: false))),
                    happening(.unlocked(hour: 9, away: 12 * 60)),
                    happening(.download(FileBatch(name: "Holiday Video.mp4", bytes: 84_000_000)))]]
        frames("eight", 90) { grid(eight, $0) }
        // The file ones side by side, to look at closely.
        let files = [[happening(.airDrop(FileBatch(name: "Beach.heic", bytes: 2_400_000), sent: false)),
                      happening(.airDrop(FileBatch(name: "Notes.pdf", bytes: 380_000), sent: true)),
                      happening(.download(FileBatch(name: "App.dmg", count: 3, bytes: 384_000_000)))]]
        for t in [0.3, 0.5, 0.64, 0.76, 0.9, 1.05, 1.3, 3.2] { save(grid(files, t), dir.appending(path: String(format: "files-%.2f.png", t))) }
        // The less common sides of them.
        let rare = [[happening(.timer(finished: .longBreak, next: 1500)),
                     happening(.meeting(title: "A meeting with quite a long name about the quarterly plan", start: base, video: false)),
                     happening(.drive(Drive(name: "CARD", isCard: true, total: 64_000_000_000, free: 3_000_000_000)))],
                    [happening(.batteryLow(BatteryReading(percent: 7, pluggedIn: false, charging: false))),
                     happening(.batteryFull(BatteryReading(percent: 80, pluggedIn: true, charging: false))),
                     happening(.drive(Drive(name: "Stick")))]]
        save(grid(rare, 3.2), dir.appending(path: "rare.png"))
        save(grid([[arrival("WH-1000XM5", .headphones, [.whole: 0.7], after: 1), arrival("Old Headphones", .headphones, [:], after: 0), power(true, 12)]], 3.4),
             dir.appending(path: "single.png"))
        let pods = arrival("AirPods Pro", .airPodsPro, [.left: 1, .right: 0.9, .case: 0.18], after: 1.3)
        frames("airpods", 88) { scene(pods, e: 0, crop: 210, momentTime: $0) }
        let plug = power(true, 64), unplug = power(false, 64)
        frames("charger", 150) { scene($0 < 3.6 ? plug : unplug, e: 0, crop: 210, momentTime: $0 < 3.6 ? $0 : $0 - 3.6) }
    }

    /// The Settings window, drawn offscreen by AppKit itself (forms don't go through ImageRenderer).
    static func renderSettings(to dir: URL) {
        let m = BrimModel(restore: false)
        m.accent = .custom(Accent.presets[0].swatch)
        m.shelf.add(["a.pdf", "b.png"].map { URL(fileURLWithPath: "/tmp/brim-demo/" + $0) })
        m.homeApps = HomeApps(["Mail", "Messages", "Notes", "Maps", "Photos"].map { "/System/Applications/\($0).app" })
        for pane in SettingsView.Pane.allCases {
            if pane == .tabs { m.setTab(.mirror, shown: false); m.setTab(.notes, shown: false) }
            let name = "settings-" + pane.rawValue.lowercased()
            let host = NSHostingView(rootView: SettingsView(model: m, pane: pane).environment(\.colorScheme, .dark))
            host.frame = NSRect(origin: .zero, size: SettingsView.size)
            let w = NSWindow(contentRect: host.frame, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Brim Settings"
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.4)
            // With the window's own frame, so that its title bar is in the picture.
            let whole = host.superview ?? host
            guard let rep = whole.bitmapImageRepForCachingDisplay(in: whole.bounds) else { continue }
            whole.cacheDisplay(in: whole.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
        }
        (m.showLyrics, m.coverLookup) = (false, false)     // as a new user finds them
        for page in 0..<3 {
            let host = NSHostingView(rootView: WelcomeView(model: m, done: {}, page: page))
            host.frame = NSRect(x: 0, y: 0, width: 560, height: 460)
            let w = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.4)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: "welcome-\(page + 1).png"))
        }
    }

    /// A sunset over the sea, drawn in code.
    static func demoCover() -> NSImage {
        NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.55, blue: 0.30, alpha: 1), NSColor(red: 0.85, green: 0.25, blue: 0.45, alpha: 1),
                                NSColor(red: 0.30, green: 0.15, blue: 0.45, alpha: 1)])!.draw(in: r, angle: -90)
            NSColor(red: 1, green: 0.85, blue: 0.45, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 95, y: 95, width: 110, height: 110)).fill()
            NSColor(red: 0.12, green: 0.10, blue: 0.30, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 300, height: 130).fill()
            NSColor(white: 1, alpha: 0.35).setFill()
            for (i, w) in [140.0, 100, 70, 44].enumerated() {
                NSRect(x: 150 - w / 2, y: 112 - Double(i) * 18, width: w, height: 4).fill()
            }
            return true
        }
    }

    static func scene(_ m: BrimModel, e: CGFloat, crop: CGFloat, momentTime: Double? = nil) -> some View {
        let g = NotchGeometry(screen: CGRect(x: 0, y: 0, width: screenW, height: 956), safeAreaTop: notch.height,
                              leftArea: (screenW - notch.width) / 2, rightArea: (screenW - notch.width) / 2, menuBarHeight: notch.height)
        let window = g.window.size
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.42), Color(red: 0.55, green: 0.38, blue: 0.62), Color(red: 0.95, green: 0.62, blue: 0.48)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            // Menu bar.
            HStack(spacing: 18) {
                Image(systemName: "applelogo").font(.system(size: 13, weight: .semibold))
                Text("Finder").fontWeight(.bold)
                Text("File"); Text("Edit"); Text("View"); Text("Go")
                Spacer()
                Image(systemName: "wifi"); Image(systemName: "battery.75percent")
                Text(Date(timeIntervalSinceReferenceDate: 800_000_000), format: .dateTime.weekday().hour().minute())
            }
            .font(.system(size: 13))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: notch.height)
            .background(.black.opacity(0.18))
            NotchView(model: m, layout: NotchLayout(window: window, open: g.open.size, notch: notch, notchCenterX: window.width / 2), fixedExpansion: e, fixedMomentTime: momentTime)
                .frame(width: window.width, height: window.height)
        }
        .frame(width: 900, height: crop, alignment: .top)
        .clipped()
        .tint(Palette.accent)
        .accentColor(Palette.accent)
    }

    /// App icons can be HDR, and one of them would turn the whole picture into an HDR one.
    static func plain(_ image: NSImage) -> NSImage? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 128, pixelsHigh: 128, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?
            .retagging(with: .sRGB) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 128, height: 128))
        NSGraphicsContext.restoreGraphicsState()
        let flat = NSImage(size: NSSize(width: 128, height: 128))
        flat.addRepresentation(rep)
        return flat
    }

    static func save(_ view: some View, _ url: URL) {
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage else { print("render failed \(url.lastPathComponent)"); return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.lastPathComponent)")
    }
}
