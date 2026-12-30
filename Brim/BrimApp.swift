import AppKit
import BrimKit
import Carbon.HIToolbox
import OSLog
import SwiftUI

@main
struct BrimApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra {
            BrimMenu(model: delegate.model)
        } label: {
            Image(nsImage: MenuGlyph.image)
        }
    }
}

/// Just two things: everything else lives in the notch or the Settings window.
struct BrimMenu: View {
    var model: BrimModel
    var body: some View {
        Button("Settings…") { SettingsWindow.shared.show(model: model) }
            .keyboardShortcut(",")
        Divider()
        Button("Quit Brim") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Pictures and the stress run use made-up content, so they get a model that saves nothing.
    private static let isDemo = ProcessInfo.processInfo.arguments.contains { $0.hasSuffix("-snapshot") }
        || ProcessInfo.processInfo.environment["BRIM_STRESS"] != nil || ProcessInfo.processInfo.environment["BRIM_BENCH"] != nil
    let model = BrimModel(restore: !isDemo)
    var notch: NotchController?
    var levels: LevelWatcher?
    var events: EventWatcher?
    private var bench: Bench?

    /// ⌘Q in one of Brim's windows closes the window. Brim has no Dock icon to come back from, so it only
    /// quits when it's asked to in its menu.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let event = NSApp.currentEvent
        let byKey = event?.type == .keyDown && event?.modifierFlags.contains(.command) == true
        if byKey, closeWindows() { return .terminateCancel }
        Logger(subsystem: "dev.portfolio.brim", category: "quit").notice("quitting, \(byKey ? "with the keyboard" : "from the menu or by another app", privacy: .public)")
        NotchController.log("brim: quitting\(byKey ? " with the keyboard" : "")")
        return .terminateNow
    }

    /// Returns false if there were none.
    private func closeWindows() -> Bool {
        let open = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
        for w in open { if let p = w as? NSOpenPanel { p.cancel(nil) } else { w.performClose(nil) } }
        return !open.isEmpty
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-settings-snapshot"), i + 1 < args.count {
            Snapshots.renderSettings(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if let i = args.firstIndex(of: "-moments-snapshot"), i + 1 < args.count {
            Snapshots.renderMoments(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count {
            Snapshots.render(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        notch = NotchController(model: model)
        NotchController.log("brim: tabs: \(model.tabs.shown.map(\.key).joined(separator: " "))")
        model.startClock()
        model.post(Peek(key: "hello", symbol: "sparkles", text: "Brim", duration: 2))
        levels = LevelWatcher(model: model)
        levels?.start()
        events = EventWatcher(model: model)
        events?.start()
        if !UserDefaults.standard.bool(forKey: "welcomed"), !Self.isDemo {
            WelcomeWindow.shared.show(model: model)
        }
        // Updates: shortly after launch if a day has passed, then twice a day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [model] in MainActor.assumeIsolated { model.checkForUpdatesIfDue() } }
        let check = Timer(timeInterval: 12 * 3600, repeats: true) { [model] _ in MainActor.assumeIsolated { model.checkForUpdatesIfDue() } }
        check.tolerance = 600
        RunLoop.main.add(check, forMode: .common)
        if let run = ProcessInfo.processInfo.environment["BRIM_STRESS"] { 
            switch run {
            case "events": rehearse()
            case "files": rehearseFiles()
            case "keys": rehearseKeys()
            case "drops": rehearseDrops()
            case "notes": rehearseNotes()
            case "tabs": rehearseTabs()
            case "home": rehearseHome()
            case "windows": rehearseWindows()
            case "closed": rehearseClosed()
            default: stress()
            }
        }
        if let run = ProcessInfo.processInfo.environment["BRIM_BENCH"], let view = notch?.view {
            bench = Bench(model: model)
            if run.hasPrefix("/") { bench?.film(view, to: URL(fileURLWithPath: run)) } else if run.hasPrefix("soak") { bench?.soak(view, only: run.split(separator: "-").last.map(String.init).flatMap { $0 == "soak" ? nil : $0 }) } else { bench?.run(in: view, only: run) }
        }
        // Tries the updater on a local zip. It goes through the same signature checks as a download.
        if let zip = ProcessInfo.processInfo.environment["BRIM_UPDATE_ZIP"] { model.install(from: URL(fileURLWithPath: zip)) }
    }

    /// Debug only: a timer ends and a meeting comes up while the Mac is locked, then someone comes
    /// back. The log should say unlock, timer, meeting, none.
    private func rehearse() {
        events?.locked()
        model.timer = FocusTimer(focus: 1)
        model.timer.start(at: .now)
        model.events = [AgendaEvent(id: "rehearsal", title: "Rehearsal", start: .now.addingTimeInterval(5 * 60), end: .now.addingTimeInterval(3600))]
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [events] in MainActor.assumeIsolated { events?.unlocked() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { NotchController.log("brim: rehearsal done"); exit(0) }
    }

    /// Debug only: watches the folder in BRIM_DOWNLOADS for a while.
    private func rehearseFiles() {
        model.setAnimates(.airDrop, true)
        model.setAnimates(.download, true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 22) { NotchController.log("brim: rehearsal done"); exit(0) }
    }

    /// Debug only: presses keys in the open notch and drops files on both spots. The notch never
    /// takes the keyboard here, and no AirDrop window opens (the file doesn't exist).
    private func rehearseKeys() {
        guard let notch else { return }
        notch.openForRehearsal()
        model.track = Track(player: .music, title: "Rehearsal", artist: "Test", isPlaying: true, position: 10, duration: 200)
        let keys: [(String, UInt16)] = [("3", 20), ("right", 124), ("left", 123), ("left", 123), ("space", 49), ("7", 26), ("right", 124), ("1", 18), ("a", 0), ("escape", 53)]
        Task {
            for (name, code) in keys {
                notch.press(code)
                try? await Task.sleep(for: .seconds(0.35))
                NotchController.log("keys: \(name) -> \(model.tab.key), \(model.isOpen ? "open" : "closed"), timer \(model.timer.isRunning ? "on" : "off")")
            }
            model.drop([URL(fileURLWithPath: "/System/Applications/Notes.app")], on: .shelf)
            NotchController.log("drop: shelf has \(model.shelf.items.count)")
            model.drop([URL(fileURLWithPath: "/System/Applications/Notes.app")], on: .shelf)
            NotchController.log("drop: again, shelf has \(model.shelf.items.count), \(model.shelfNote ?? "no note")")
            model.drop([URL(fileURLWithPath: "/no/such/file.txt")], on: .airDrop)
            NotchController.log("drop: AirDrop refused, \(model.shelfNote ?? "no note")")
            exit(0)
        }
    }

    /// Debug only: writes in the notes the way a keyboard does. Demo notes; the real ones aren't touched.
    private func rehearseNotes() {
        guard let notch, let host = notch.view as? NotchHost else { return }
        func find(_ v: NSView) -> NoteScroll? { (v as? NoteScroll) ?? v.subviews.lazy.compactMap(find).first }
        model.notes = "First line"
        notch.openForRehearsal()
        model.tab = .notes
        Task {
            func wait() async { try? await Task.sleep(for: .seconds(0.4)) }
            func say(_ what: String, _ ok: Bool) { NotchController.log("notes: \(ok ? "ok" : "WRONG") \(what)") }
            await wait(); await wait()
            guard let scroll = find(host) else { say("there's no text view", false); exit(1) }
            let note = scroll.note, middle = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
            say("shows what was there", note.string == "First line")
            say("takes the keyboard", host.window?.makeFirstResponder(note) == true && host.window?.firstResponder is NSText)
            note.setSelectedRange(NSRange(location: note.string.utf16.count, length: 0))
            note.insertText(", and é ✓ 😀", replacementRange: note.selectedRange())
            await wait()
            say("what's typed is kept", model.notes == "First line, and é ✓ 😀")
            say("the cursor stays at the end", note.selectedRange().location == note.string.utf16.count)
            notch.press(123)
            say("arrows move in the text, not between tabs", model.tab == .notes)
            say("a short note leaves swipes alone", !notch.isLongNote(at: middle))
            /// The Edit menu's command for a key, sent where it would go if the notch had the keyboard. The test doesn't take that from anyone.
            @MainActor func command(_ letter: String) -> Bool {
                let items = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] } ?? []
                guard let item = items.first(where: { $0.keyEquivalent == letter && $0.keyEquivalentModifierMask == .command }), let action = item.action else { return false }
                return note.tryToPerform(action, with: item)
            }
            let asked = Date.now, z = command("z")
            var textAfter = -1.0, keptAfter = -1.0
            while Date.now.timeIntervalSince(asked) < 3, textAfter < 0 || keptAfter < 0 {
                if textAfter < 0, note.string == "First line" { textAfter = Date.now.timeIntervalSince(asked) }
                if keptAfter < 0, model.notes == "First line" { keptAfter = Date.now.timeIntervalSince(asked) }
                try? await Task.sleep(for: .milliseconds(5))
            }
            NotchController.log("notes: undone after \(Int(textAfter * 1000)) ms, kept after \(Int(keptAfter * 1000)) ms")
            say("⌘Z (\(z)): text \(note.string), kept \(model.notes)", note.string == "First line" && model.notes == "First line")
            let a = command("a")
            say("⌘A (\(a)) picks \(note.selectedRange().length) letters", note.selectedRange().length == note.string.utf16.count)
            model.notes = ""; await wait()
            say("Clear empties it", note.string.isEmpty)
            model.notes = (1...30).map { "Line \($0)" }.joined(separator: "\n"); await wait()
            say("a long note scrolls, \(Int(note.frame.height)) in \(Int(scroll.contentSize.height))", scroll.overflows && notch.isLongNote(at: middle))
            say("but not beside the text", !notch.isLongNote(at: NSPoint(x: middle.x, y: host.bounds.maxY - 6)))
            say("files aren't its business", !note.registeredDraggedTypes.contains(.fileURL))
            say("same letters as before", note.font == NoteText.font && note.textColor == .white)
            model.tab = .focus; await wait(); model.tab = .notes; await wait(); await wait()
            say("still there after another tab", find(host)?.note.string == model.notes)
            NotchController.log("notes: pointer at \(host.window?.mouseLocationOutsideOfEventStream ?? .zero)")
            try? await Task.sleep(for: .seconds(1.5))
            if let v = find(host), let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds), v.window != nil {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: FileManager.default.temporaryDirectory.appending(path: "brim-notes.png"))
            }
            exit(0)
        }
    }

    /// Debug only: a closed Brim must leave nothing on screen, or swiping between desktops shows a second notch.
    private func rehearseClosed() {
        guard let notch, let host = notch.view else { return }
        /// How far down anything is drawn, and the strongest pixel there is.
        func drawn(_ v: NSView) -> (height: Int, strength: Double) {
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds), let data = rep.bitmapData else { return (-1, 1) }
            memset(data, 0, rep.bytesPerRow * rep.pixelsHigh)
            v.cacheDisplay(in: v.bounds, to: rep)
            let scale = CGFloat(rep.pixelsHigh) / v.bounds.height
            var lowest = 0, strongest = 0.0
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                    let a = Double(rep.colorAt(x: x, y: y)?.alphaComponent ?? 0)
                    strongest = max(strongest, a)
                    if a > 0.6 { lowest = y }
                }
            }
            return (Int(CGFloat(lowest) / scale), strongest)
        }
        func say(_ what: String, _ ok: Bool, _ d: (height: Int, strength: Double)) {
            NotchController.log("closed: \(ok ? "ok" : "WRONG") \(what): down to \(d.height) pt, strongest \(Int(d.strength * 100))%")
        }
        /// Every size it's drawn at on the way, so it neither jumps in late nor vanishes early.
        func way(_ seconds: Double) async -> [Int] {
            let began = Date.now
            var heights: [Int] = []
            while Date.now.timeIntervalSince(began) < seconds {
                try? await Task.sleep(for: .milliseconds(8))
                // Just below the notch's middle, a strip one pixel wide: quick enough not to hold up the animation.
                let strip = NSRect(x: host.bounds.midX, y: 0, width: 1, height: host.bounds.height)
                guard let rep = host.bitmapImageRepForCachingDisplay(in: strip) else { continue }
                host.cacheDisplay(in: strip, to: rep)
                let scale = CGFloat(rep.pixelsHigh) / strip.height
                let lowest = (0..<rep.pixelsHigh).last { (rep.colorAt(x: 0, y: $0)?.alphaComponent ?? 0) > 0.6 } ?? -1
                heights.append(Int(CGFloat(lowest + 1) / scale))
            }
            return heights
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            var d = drawn(host); say("closed", d.strength == 0, d)
            if let c = notch.catcher { d = drawn(c); say("the catcher", d.strength > 0 && d.strength < 0.02, d) }
            model.isOpen = true
            NotchController.log("closed: opening \(await way(0.7))")
            d = drawn(host); say("open", d.height > 150, d)
            model.isOpen = false
            NotchController.log("closed: closing \(await way(1.2))")
            d = drawn(host); say("closed again", d.strength == 0, d)
            model.preview(.unlock); try? await Task.sleep(for: .seconds(1))
            d = drawn(host); say("an animation", d.height > 60, d)
            try? await Task.sleep(for: .seconds(4.5))
            d = drawn(host); say("after it", d.strength == 0, d)
            exit(0)
        }
    }

    /// Debug only: closing Brim's windows must leave it running.
    private func rehearseWindows() {
        Task {
            for round in 1...2 {
                SettingsWindow.shared.show(model: model, pane: .home)
                try? await Task.sleep(for: .seconds(1))
                let titled = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
                titled.forEach { $0.performClose(nil) }
                try? await Task.sleep(for: .seconds(1.5))
                NotchController.log("windows: \(round): closed \(titled.count), still running, \(NSApp.isActive ? "STILL IN FRONT" : "front given back")")
            }
            model.chooseApp()
            try? await Task.sleep(for: .seconds(2))
            let panels = NSApp.windows.compactMap { $0 as? NSOpenPanel }.filter(\.isVisible)
            panels.forEach { $0.cancel(nil) }
            try? await Task.sleep(for: .seconds(2))
            NotchController.log("windows: picker closed (\(panels.count)), still running, \(NSApp.isActive ? "STILL IN FRONT" : "front given back")")
            @MainActor func commandQ() {
                guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: 0, context: nil, characters: "q", charactersIgnoringModifiers: "q", isARepeat: false, keyCode: 12) else { return }
                NSApp.postEvent(e, atStart: false)
            }
            if NSApp.isActive { NotchController.log("windows: ⌘Q with nothing open"); commandQ(); try? await Task.sleep(for: .seconds(2)) }
            SettingsWindow.shared.show(model: model)
            try? await Task.sleep(for: .seconds(1))
            commandQ()
            try? await Task.sleep(for: .seconds(2))
            NotchController.log("windows: ⌘Q in Settings: still running, \(NSApp.isActive ? "STILL IN FRONT" : "front given back")")
            exit(0)
        }
    }

    /// Debug only: the clipboard history, on a pasteboard of its own, and the volume, set to what it is already.
    private func rehearseHome() {
        func say(_ what: String, _ ok: Bool) { NotchController.log("home: \(what): \(ok ? "ok" : "WRONG")") }
        let board = NSPasteboard.withUniqueName()
        func put(_ text: String, _ types: [NSPasteboard.PasteboardType] = []) {
            board.clearContents()
            board.setString(text, forType: .string)
            types.forEach { board.setString("", forType: $0) }
            model.readClipboard(board)
        }
        model.keepsClipboard = true
        model.clips.clear()
        put("first"); put("second"); put("secret", [.init("org.nspasteboard.ConcealedType")]); put("first")
        say("keeps copies, not passwords", model.clips.texts == ["first", "second"])
        board.releaseGlobally()
        model.setTab(.clipboard, shown: false)
        say("hiding the tab forgets them", model.clips.texts.isEmpty)
        model.setTab(.clipboard, shown: true)
        if let level = levels?.level, level > 0 {
            levels?.setVolume(level)
            say("volume stays where it's put", abs((levels?.level ?? -1) - level) < 0.02)
        } else {
            NotchController.log("home: volume: this output has none to set, or is muted")
        }
        let dock = BrimModel.dockApps()
        NotchController.log("home: \(dock.paths.count) apps from the Dock")
        notch?.openForRehearsal()
        say("opens on Home", model.tab == .home && model.volume == levels?.level)
        exit(0)
    }

    /// Debug only: after every change of tab, only the chosen one's icon and name may be bright.
    private func rehearseTabs() {
        guard let notch, let host = notch.view else { return }
        notch.openForRehearsal()
        let shown = model.tabs.shown.filter { $0 != .mirror }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            var wrong = 0
            for from in shown {
                for to in shown where to != from {
                    model.tab = from; try? await Task.sleep(for: .seconds(0.12))
                    model.tab = to; try? await Task.sleep(for: .seconds(0.65))
                    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
                    host.cacheDisplay(in: host.bounds, to: rep)
                    let scale = CGFloat(rep.pixelsWide) / host.bounds.width, y = Int((NotchGeometry.openSize.height + NotchGeometry.dockGap + NotchGeometry.dockHeight / 2) * scale)
                    var bright: [CGFloat] = []
                    for x in stride(from: Int(62 * scale), to: Int(630 * scale), by: 1) {
                        let lit = (y - Int(7 * scale)...y + Int(7 * scale)).contains { (rep.colorAt(x: x, y: $0)?.brightnessComponent ?? 0) > 0.93 }
                        if lit { bright.append(CGFloat(x) / scale) }
                    }
                    let width = (bright.last ?? 0) - (bright.first ?? 0)
                    if width > 100, wrong == 0 { try? rep.representation(using: .png, properties: [:])?.write(to: FileManager.default.temporaryDirectory.appending(path: "brim-tabs.png")) }
                    if width > 100 || bright.isEmpty { wrong += 1; NotchController.log("tabs: \(from.key) to \(to.key): bright from \(Int(bright.first ?? 0)) to \(Int(bright.last ?? 0))") }
                }
            }
            NotchController.log("tabs: \(wrong) of \(shown.count * (shown.count - 1)) changes left more than one lit")
            exit(0)
        }
    }

    /// Debug only: made-up drags, on pasteboards of their own, through the same code as real ones.
    private func rehearseDrops() {
        guard let notch, let host = notch.view as? NotchHost else { return }
        notch.openForRehearsal()
        let middle = (host.span.lowerBound + host.span.upperBound) / 2, right = host.span.upperBound - 40
        let source = PromiseSource()
        func drag(_ name: String, at x: CGFloat, from: Any? = nil, fill: (NSPasteboard) -> Void) async {
            let board = NSPasteboard.withUniqueName()
            board.clearContents()
            fill(board)
            let info = MadeUpDrag(board: board, at: CGPoint(x: x, y: 60), source: from)
            let answer = host.draggingEntered(info)
            let shown = model.dropTargeted ? model.dropSpot.rawValue : "nothing"
            var took = false
            if !answer.isEmpty { took = host.performDragOperation(info) }
            try? await Task.sleep(for: .seconds(1))
            NotchController.log("drop: \(name): spot \(shown), \(took ? "taken" : "refused"), shelf: \(model.shelf.items.map(\.name).joined(separator: ", ")), spots gone: \(!model.dropTargeted)")
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            await drag("two files", at: middle) { $0.writeObjects(["/System/Applications/Notes.app", "/System/Applications/Music.app"].map { URL(fileURLWithPath: $0) as NSURL }) }
            // macOS hands promised files over only during a real drag, and throws otherwise: this stops just before.
            let photo = NSPasteboard.withUniqueName()
            photo.clearContents()
            photo.writeObjects([NSFilePromiseProvider(fileType: "public.jpeg", delegate: source)])
            NotchController.log("drop: a promised photo: welcome \(DragContents.isWelcome(photo)), promises \(photo.readObjects(forClasses: [NSFilePromiseReceiver.self])?.count ?? 0)")
            await drag("a picture", at: middle) { $0.setData(NSImage(systemSymbolName: "star", accessibilityDescription: nil)?.tiffRepresentation, forType: .tiff) }
            await drag("text", at: middle) { $0.setString("hello", forType: .string) }
            await drag("from the Shelf itself", at: middle, from: host) { $0.writeObjects([URL(fileURLWithPath: "/System/Applications/Mail.app") as NSURL]) }
            host.model?.isOpen = true
            let info = MadeUpDrag(board: .withUniqueName(), at: CGPoint(x: right, y: 60), source: nil)
            info.draggingPasteboard.clearContents()
            info.draggingPasteboard.writeObjects([URL(fileURLWithPath: "/no/such/file") as NSURL])
            _ = host.draggingEntered(info)
            NotchController.log("drop: far right is \(model.dropSpot.rawValue)")
            host.draggingExited(info)
            // Its own test file goes to the Trash and is taken out again.
            let folder = model.copies.appending(path: "trash-test"), file = folder.appending(path: "Brim test \(UUID().uuidString.prefix(8)).txt")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data("test".utf8).write(to: file)
            var binned: [URL] = []
            let ok = BrimModel.binContents(of: folder.path) { binned.append($0) }
            let there = binned.first.map { FileManager.default.fileExists(atPath: $0.path) && $0.lastPathComponent.hasPrefix("Brim test") } ?? false
            NotchController.log("drop: to the Trash: \(ok && there && !FileManager.default.fileExists(atPath: file.path) ? "ok" : "WRONG")")
            if there, binned.count == 1 { try? FileManager.default.removeItem(at: binned[0]) }
            try? FileManager.default.removeItem(at: folder)
            let copies = { (try? FileManager.default.contentsOfDirectory(atPath: self.model.copies.path).count) ?? 0 }
            let before = copies()
            model.shelf.removeAll()
            NotchController.log("drop: copies \(before), after clearing \(copies()), Notes still there: \(FileManager.default.fileExists(atPath: "/System/Applications/Notes.app"))")
            exit(0)
        }
    }

    /// Debug only: what crashed before, fast. Plays every animation over the one before it, opens
    /// the notch halfway through the last, flips the camera tab on and off, and presses
    /// play/pause on a made-up song (on screen only, no player is told).
    private func stress() {
        let tabs: [BrimModel.Tab] = [.mirror, .tools, .mirror, .player, .mirror, .shelf]
        for (i, kind) in MomentKind.allCases.reversed().enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.4) { [model] in MainActor.assumeIsolated { model.preview(kind) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.3) { [model] in MainActor.assumeIsolated { model.isOpen = true } }
        for i in 0..<60 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.8 + Double(i) * 0.12) { [model] in
                MainActor.assumeIsolated {
                    model.tab = tabs[i % tabs.count]
                    model.dropTargeted = i % 7 == 3
                    model.dropSpot = i % 2 == 0 ? .shelf : .airDrop
                    if model.track == nil || model.track?.title != "Stress" {
                        model.track = Track(player: .music, title: "Stress", artist: "Test", isPlaying: true, position: 10, duration: 200)
                    }
                    model.showCommand(i % 3 == 0 ? .seek(42) : .playPause)
                    if i == 59 { NotchController.log("brim: stress done"); exit(0) }
                }
            }
        }
    }
}

/// A panel that can take keyboard focus (for Notes) without activating the app.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Owns the panel over the notch and decides when it takes the mouse.
@MainActor
final class NotchController {
    let model: BrimModel
    private let panel: NotchPanel
    private var geometry: NotchGeometry
    private var hover = HoverIntent()
    private var swipe = SwipeDetector()
    private var monitors: [Any] = []
    private var liveMonitors: [Any] = []
    private let hotZone = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var pending: DispatchWorkItem?
    /// Opened from the keyboard: stays open until the pointer has visited it, or a click lands elsewhere.
    private var openedByShortcut = false
    private var hotKey: EventHotKeyRef?
    nonisolated(unsafe) static weak var shared: NotchController?

    init(model: BrimModel) {
        self.model = model
        // With the lid closed and no other display there may be no screen at all: start at a usual size.
        geometry = Self.measure() ?? NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), safeAreaTop: 32,
                                                   leftArea: 640, rightArea: 640, menuBarHeight: 32)
        panel = NotchPanel(contentRect: geometry.window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar + 1           // above the menu bar, public API only
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        install()
        panel.orderFrontRegardless()
        Self.shared = self

        // A tiny catcher over the notch: it notices the pointer or a file drag arriving, so Brim
        // doesn't have to watch every mouse movement on the screen while it's closed.
        hotZone.setFrame(geometry.hotZone, display: false)
        hotZone.level = .statusBar
        hotZone.isOpaque = false
        hotZone.backgroundColor = .clear
        hotZone.hasShadow = false
        hotZone.ignoresMouseEvents = false
        hotZone.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let catcher = HotZoneView()
        catcher.onPointer = { [weak self] in self?.wake() }
        catcher.takesFiles = { [weak self] in self?.model.tabs.shows(.shelf) ?? false }
        catcher.onDrag = { [weak self] in self?.dragArrived() }
        // Files let go over the closed notch before it opened still land on the shelf.
        catcher.onDrop = { [weak self] board in self?.model.take(board, for: .shelf) ?? false }
        hotZone.contentView = catcher
        hotZone.orderFrontRegardless()

        // Once ⌃⌥B has opened it, the notch can be used without the mouse.
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated {
                guard let self, e.window === self.panel, self.hover.isOpen else { return false }
                return self.pressed(e)
            } ? nil : e
        } as Any)

        // Scrolls reach us only while the pointer is over the notch (elsewhere the panel ignores the mouse).
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            MainActor.assumeIsolated {
                // Brim's own Settings window scrolls too; that's not a swipe on the notch.
                guard let self, e.window === self.panel || e.window === self.hotZone else { return false }
                return self.scrolled(e)
            } ? nil : e
        } as Any)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remeasure() }
        }
        registerHotKey()
    }

    var view: NSView? { panel.contentView }
    var catcher: NSView? { hotZone.contentView }

    private func install() {
        let w = geometry.window
        let layout = NotchLayout(window: w.size, open: geometry.open.size, notch: geometry.closed.size, notchCenterX: geometry.closed.midX - w.minX,
                                 hasHardwareNotch: geometry.hasHardwareNotch)
        let host = NotchHost(rootView: NotchView(model: model, layout: layout))
        host.model = model
        host.span = (layout.notchCenterX - layout.open.width / 2)...(layout.notchCenterX + layout.open.width / 2)
        panel.contentView = host
        panel.setFrame(w, display: true)
    }

    /// Screens change often (displays, arrangement, the lid); rebuild only when the notch really moved,
    /// and keep the last place while there's no screen at all.
    private func remeasure() {
        guard let g = Self.measure(), g != geometry else { return }
        geometry = g
        install()
        hotZone.setFrame(geometry.hotZone, display: true)
    }

    // MARK: Mouse watching, only while needed

    /// The pointer reached the notch: start following it.
    private func wake() {
        Self.log("brim: pointer reached the notch")
        watchMouse(true)
        sample()
    }

    private func dragArrived() {
        guard model.tabs.shows(.shelf) else { return }
        hover.update(inside: true, dragging: true, at: .now)
        apply()
        model.tab = .shelf
        setIgnoresMouse(false)
        watchMouse(true)
    }

    /// Global mouse monitors cost a little for every movement anywhere on screen, so they run only
    /// while the notch is open, about to open, or waiting for the pointer to leave.
    private func watchMouse(_ on: Bool) {
        if on == !liveMonitors.isEmpty { return }
        if on {
            let moved: (NSEvent) -> Void = { [weak self] e in
                let type = e.type
                MainActor.assumeIsolated { self?.sample(type) }
            }
            liveMonitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp], handler: moved) as Any)
            liveMonitors.append(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]) { e in moved(e); return e } as Any)
            liveMonitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.clickedElsewhere() }
            } as Any)
        } else {
            let old = liveMonitors
            liveMonitors = []
            // Not from inside a monitor's own callback.
            DispatchQueue.main.async { old.forEach(NSEvent.removeMonitor) }
        }
    }

    private var needsMouse: Bool {
        hover.isOpen || hover.suppressed || pending != nil || openedByShortcut || hover.nextDeadline() != nil
    }

    static func measure() -> NotchGeometry? {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        else { return nil }
        return NotchGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                             leftArea: screen.auxiliaryTopLeftArea?.width, rightArea: screen.auxiliaryTopRightArea?.width,
                             menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY)
    }

    /// A file drag is in flight if the drag pasteboard changed since the last mouse-up and holds files.
    /// Asking the pasteboard server is an IPC round trip, so it happens only on drag events near the notch.
    private var isDraggingFile: Bool {
        let board = NSPasteboard(name: .drag)
        return board.changeCount != dragChangeCount && DragContents.isWelcome(board)
    }

    private var lastIgnores = true

    func sample(_ type: NSEvent.EventType? = nil) {
        let p = NSEvent.mouseLocation
        if type == .leftMouseUp { dragChangeCount = NSPasteboard(name: .drag).changeCount }
        // Most mouse movement happens far from the notch: leave at once unless something is pending.
        let far = p.y < geometry.reach.minY - 40
        if far && !needsMouse {
            setIgnoresMouse(true)
            watchMouse(false)
            return
        }
        let dragging = type == .leftMouseDragged && !far && isDraggingFile && model.tabs.shows(.shelf)
        let inside = geometry.isHot(p, isOpen: hover.isOpen)
        if openedByShortcut && inside { openedByShortcut = false }
        hover.pinned = dragging || model.dropTargeted || openedByShortcut
        if hover.update(inside: inside, dragging: dragging, at: .now) { apply() }
        setIgnoresMouse(!geometry.isHot(p, isOpen: hover.isOpen) && !openedByShortcut)
        pending?.cancel()
        pending = nil
        if let deadline = hover.nextDeadline() {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.pending = nil; self?.sample() } }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, deadline.timeIntervalSinceNow), execute: work)
        }
        if !needsMouse && !geometry.isHot(p, isOpen: false) { watchMouse(false) }
    }

    /// A note that's longer than its box scrolls under the fingers instead of closing the notch.
    func isLongNote(at point: NSPoint) -> Bool {
        guard model.tab == .notes, let content = panel.contentView else { return false }
        var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        while let v = view {
            if let note = v as? NoteScroll { return note.overflows }
            view = v.superview
        }
        return false
    }

    /// Two-finger swipe up closes the open notch; swipe down on the closed notch opens it at once.
    /// Left and right go to the next and the previous tab, the way pages turn.
    /// Returns true if the event was used.
    private func scrolled(_ e: NSEvent) -> Bool {
        let scale = e.hasPreciseScrollingDeltas ? 1.0 : 10.0
        let flip = e.isDirectionInvertedFromDevice ? -1.0 : 1.0
        let phase: SwipeDetector.Phase =
            !e.momentumPhase.isEmpty ? .momentum :
            e.phase.contains(.began) || e.phase.contains(.mayBegin) ? .began :
            e.phase.contains(.ended) || e.phase.contains(.cancelled) ? .ended :
            e.phase.contains(.changed) ? .changed : .none
        guard let dir = swipe.feed(fingerDX: -e.scrollingDeltaX * scale * flip, fingerDY: e.scrollingDeltaY * scale * flip, phase: phase, at: .now) else { return false }
        switch dir {
        case .up where hover.isOpen && e.window === panel && isLongNote(at: e.locationInWindow): return false
        case .up where hover.isOpen:
            openedByShortcut = false
            hover.dismiss(); apply()
            setIgnoresMouse(!geometry.isHot(NSEvent.mouseLocation, isOpen: false))
            return true
        case .down where !hover.isOpen:
            hover.force(at: .now); apply()
            setIgnoresMouse(false)
            return true
        case .left where hover.isOpen: return turnTab(by: 1)
        case .right where hover.isOpen: return turnTab(by: -1)
        default:
            return false
        }
    }

    private func pressed(_ e: NSEvent) -> Bool {
        let modified = !e.modifierFlags.intersection([.command, .option, .control]).isEmpty
        switch NotchKey.action(code: e.keyCode, typing: panel.firstResponder is NSText, modified: modified) {
        case .previousTab: _ = turnTab(by: -1, scrolls: false)
        case .nextTab: _ = turnTab(by: 1, scrolls: false)
        case .tab(let i):
            guard model.tabs.shown.indices.contains(i) else { return false }
            model.tab = model.tabs.shown[i]
        case .playPause: if model.tab == .focus { model.toggleTimer() } else { model.control(.playPause) }
        case .close:
            openedByShortcut = false
            hover.dismiss(); apply()
            setIgnoresMouse(true)
        case nil: return false
        }
        return true
    }

    /// For the rehearsal: opens without taking the keyboard, and takes a made-up key press.
    func openForRehearsal() { hover.force(at: .now); openedByShortcut = true; apply() }
    func press(_ code: UInt16) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                       characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) else { return }
        if hover.isOpen { _ = pressed(e) }
    }

    private func turnTab(by step: Int, scrolls: Bool = true) -> Bool {
        // A full shelf scrolls sideways itself (five files fit).
        if scrolls, model.tab == .shelf, model.shelf.items.count > 5 { return false }
        if scrolls, model.tab == .clipboard, model.clips.texts.count > 4 { return false }
        guard let next = model.tabs.step(from: model.tab, by: step) else { return false }
        model.tab = next
        Haptics.tap(model, .alignment)
        return true
    }

    /// Setting this talks to the window server, so only do it when the value changes.
    private func setIgnoresMouse(_ ignore: Bool) {
        guard ignore != lastIgnores else { return }
        lastIgnores = ignore
        panel.ignoresMouseEvents = ignore
    }

    private func clickedElsewhere() {
        guard openedByShortcut else { return }
        openedByShortcut = false
        hover.dismiss(); apply()
        setIgnoresMouse(true)
    }

    func toggleFromShortcut() {
        if hover.isOpen {
            openedByShortcut = false
            hover.dismiss()
        } else {
            hover.force(at: .now)
            openedByShortcut = true
            watchMouse(true)
        }
        apply()
        if hover.isOpen { panel.makeKey() }         // closing gives the keyboard back
        setIgnoresMouse(!hover.isOpen)
    }

    nonisolated static let debug = ProcessInfo.processInfo.environment["BRIM_DEBUG"] != nil
    /// Debug lines go to stderr, which isn't buffered, so they show up at once in a log file.
    nonisolated static func log(_ text: String) { if debug { FileHandle.standardError.write(Data((text + "\n").utf8)) } }

    private func apply() {
        guard model.isOpen != hover.isOpen else { return }
        model.isOpen = hover.isOpen
        Self.log("brim: \(hover.isOpen ? "opened" : "closed")")
        Haptics.tap(model, hover.isOpen ? .levelChange : .alignment)
        if !hover.isOpen {
            model.dropTargeted = false
            panel.makeFirstResponder(nil)
            if panel.isKeyWindow { panel.resignKey() }
        }
    }

    // MARK: Global shortcut ⌃⌥B (Carbon hot keys need no Accessibility permission)

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { NotchController.shared?.toggleFromShortcut() } }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4252_494D), id: 1)   // 'BRIM'
        RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &hotKey)
    }
}

/// Watches the notch area while Brim is closed: pointer arrivals and file drags.
final class HotZoneView: NSView {
    var onPointer: @MainActor () -> Void = {}
    /// Not while the Shelf is hidden.
    var takesFiles: @MainActor () -> Bool = { true }
    var onDrag: @MainActor () -> Void = {}
    var onDrop: @MainActor (NSPasteboard) -> Bool = { _ in false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(DragContents.types)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    /// The window server only sends mouse events to pixels that aren't fully transparent, so this is
    /// nearly clear. Not black, even right behind the notch: swiping between desktops moves this window
    /// too, and it would be seen as a second notch.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.01).setFill()
        bounds.fill()
    }

    override func mouseEntered(with event: NSEvent) { MainActor.assumeIsolated { onPointer() } }
    override func mouseMoved(with event: NSEvent) { MainActor.assumeIsolated { onPointer() } }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        MainActor.assumeIsolated {
            guard takesFiles() else { return [] }
            onDrag()
            return .copy
        }
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { MainActor.assumeIsolated { takesFiles() ? .copy : [] } }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { MainActor.assumeIsolated { takesFiles() } }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        MainActor.assumeIsolated { onDrop(sender.draggingPasteboard) }
    }
}
