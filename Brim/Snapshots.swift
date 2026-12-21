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
        let charging = model { m in m.peek = Peek(key: "power", symbol: "bolt.fill", text: "82%") }
        let shelf = model { m in
            m.shelf.add(["Quarterly report.pdf", "Hero image.png", "Invoice 0142.pdf", "Notes.md", "Logo final v3.svg"].map { URL(fileURLWithPath: "/tmp/brim-demo/" + $0) })
            m.tab = .shelf
            m.timer = timer
        }
        let focusOpen = model { m in m.timer = timer; m.tab = .focus }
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
        let batteryPeek = model { m in m.battery = battery; m.peek = Peek(key: "battery", symbol: battery.symbol, text: "82%", priority: .ambient, duration: nil) }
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
                m.artworkTint = BrimModel.tint(of: cover) ?? .orange
                // Made-up words for the made-up song.
                m.lyrics = Lyrics(lines: [.init(time: 60, text: "Windows down, the sun is getting low"),
                                          .init(time: 70, text: "Every mile is gold along the coast road"),
                                          .init(time: 80, text: "Hold the moment, let the evening go")])
            }
        }
        save(scene(player(.vinyl), e: 1, crop: 260), dir.appending(path: "open-player.png"))
        save(scene(player(.cover), e: 1, crop: 260), dir.appending(path: "open-player-cover.png"))
        let closedMusic = player(.vinyl)
        closedMusic.timer = FocusTimer()
        closedMusic.peek = Peek(key: "music", symbol: "music.note", text: "", priority: .ambient, duration: nil)
        save(scene(closedMusic, e: 0, crop: 120), dir.appending(path: "closed-music.png"))

        for m in [running, focusOpen, nextUp, shelf, notes] { m.battery = battery; m.track = song; m.cpu = 0.23; m.memory = 0.61; m.calendarAccess = .granted; m.events = nextUp.events }
        save(scene(running, e: 0, crop: 120), dir.appending(path: "closed-timer.png"))
        save(scene(charging, e: 0, crop: 120), dir.appending(path: "closed-charging.png"))
        save(scene(focusOpen, e: 1, crop: 260), dir.appending(path: "open-focus.png"))
        save(scene(shelf, e: 1, crop: 260), dir.appending(path: "open-shelf.png"))
        save(scene(nextUp, e: 1, crop: 260), dir.appending(path: "open-next.png"))
        save(scene(notes, e: 1, crop: 260), dir.appending(path: "open-notes.png"))
        save(scene(meetingPeek, e: 0, crop: 120), dir.appending(path: "closed-meeting.png"))
        save(scene(batteryPeek, e: 0, crop: 120), dir.appending(path: "closed-battery.png"))
        save(scene(tools, e: 1, crop: 260), dir.appending(path: "open-tools.png"))
        save(scene(mirror, e: 1, crop: 260), dir.appending(path: "open-mirror.png"))
        let volume = model { m in m.peek = Peek(key: "level", symbol: "speaker.wave.2.fill", text: "62%", priority: .alert, level: 0.62) }
        save(scene(volume, e: 0, crop: 120), dir.appending(path: "closed-volume.png"))
        let pods = model { m in m.peek = Peek(key: "headphones", symbol: "airpodspro", text: "L 100% · R 90% · Case 75%", priority: .alert) }
        save(scene(pods, e: 0, crop: 120), dir.appending(path: "closed-airpods.png"))

        // Frames for the open/close GIF.
        let frames = dir.appending(path: "frames")
        try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let n = 24
        for i in 0...n {
            let t = Double(i) / Double(n)
            let eased = 1 - pow(2, -9 * t) * cos(t * 7.5)          // spring-like overshoot
            save(scene(focusOpen, e: max(0, CGFloat(eased)), crop: 260), frames.appending(path: String(format: "f%03d.png", i)))
        }
    }

    /// The Settings window, drawn offscreen by AppKit itself (forms don't go through ImageRenderer).
    static func renderSettings(to dir: URL) {
        let m = BrimModel(restore: false)
        m.shelf.add(["a.pdf", "b.png"].map { URL(fileURLWithPath: "/tmp/brim-demo/" + $0) })
        for (pane, name) in [(SettingsView.Pane.general, "settings-general"), (.music, "settings-music"), (.focus, "settings-focus")] {
            let host = NSHostingView(rootView: SettingsView(model: m, pane: pane).environment(\.colorScheme, .dark))
            host.frame = NSRect(x: 0, y: 0, width: 520, height: 440)
            let w = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .darkAqua)
            w.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.4)
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: name + ".png"))
            print("wrote \(name).png")
        }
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

    static func scene(_ m: BrimModel, e: CGFloat, crop: CGFloat) -> some View {
        let window = CGSize(width: NotchGeometry.openSize.width, height: NotchGeometry.openSize.height + 20)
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
            NotchView(model: m, layout: NotchLayout(window: window, notch: notch, notchCenterX: window.width / 2), fixedExpansion: e)
                .frame(width: window.width, height: window.height)
        }
        .frame(width: 900, height: crop, alignment: .top)
        .clipped()
        .tint(Palette.lavender)
        .accentColor(Palette.lavender)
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
