import AppKit
import BrimKit
import Carbon.HIToolbox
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
        || ProcessInfo.processInfo.environment["BRIM_STRESS"] != nil
    let model = BrimModel(restore: !isDemo)
    var notch: NotchController?
    var levels: LevelWatcher?
    var events: EventWatcher?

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
        if !UserDefaults.standard.bool(forKey: "welcomed"), ProcessInfo.processInfo.environment["BRIM_STRESS"] == nil {
            WelcomeWindow.shared.show(model: model)
        }
        // Updates: shortly after launch if a day has passed, then twice a day.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [model] in MainActor.assumeIsolated { model.checkForUpdatesIfDue() } }
        let check = Timer(timeInterval: 12 * 3600, repeats: true) { [model] _ in MainActor.assumeIsolated { model.checkForUpdatesIfDue() } }
        check.tolerance = 600
        RunLoop.main.add(check, forMode: .common)
        if let run = ProcessInfo.processInfo.environment["BRIM_STRESS"] { run == "events" ? rehearse() : run == "files" ? rehearseFiles() : stress() }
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
        hotZone.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let catcher = HotZoneView()
        catcher.margin = NotchGeometry.hoverMargin
        catcher.hardwareNotch = geometry.hasHardwareNotch
        catcher.onPointer = { [weak self] in self?.wake() }
        catcher.takesFiles = { [weak self] in self?.model.tabs.shows(.shelf) ?? false }
        catcher.onDrag = { [weak self] in self?.dragArrived() }
        // Files let go over the closed notch before it opened still land on the shelf.
        catcher.onDrop = { [weak self] urls in self?.model.addToShelf(urls) }
        hotZone.contentView = catcher
        hotZone.orderFrontRegardless()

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

    private func install() {
        let w = geometry.window
        let layout = NotchLayout(window: w.size, open: geometry.open.size, notch: geometry.closed.size, notchCenterX: geometry.closed.midX - w.minX)
        panel.contentView = NSHostingView(rootView: NotchView(model: model, layout: layout))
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
        return board.changeCount != dragChangeCount && (board.types?.contains(.fileURL) ?? false)
    }

    private var lastIgnores = true

    func sample(_ type: NSEvent.EventType? = nil) {
        let p = NSEvent.mouseLocation
        if type == .leftMouseUp { dragChangeCount = NSPasteboard(name: .drag).changeCount }
        // Most mouse movement happens far from the notch: leave at once unless something is pending.
        let far = p.y < geometry.open.minY - 40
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

    private func turnTab(by step: Int) -> Bool {
        // A full shelf scrolls sideways itself (three files fit).
        if model.tab == .shelf, model.shelf.items.count > 3 { return false }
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
        setIgnoresMouse(!hover.isOpen)
    }

    static let debug = ProcessInfo.processInfo.environment["BRIM_DEBUG"] != nil
    /// Debug lines go to stderr, which isn't buffered, so they show up at once in a log file.
    static func log(_ text: String) { if debug { FileHandle.standardError.write(Data((text + "\n").utf8)) } }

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
    var margin: CGFloat = 8
    var hardwareNotch = true
    var onPointer: @MainActor () -> Void = {}
    /// Not while the Shelf is hidden.
    var takesFiles: @MainActor () -> Bool = { true }
    var onDrag: @MainActor () -> Void = {}
    var onDrop: @MainActor ([URL]) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    /// The window server only sends mouse events to pixels that aren't fully transparent. The notch
    /// itself is painted solid black (invisible: the notch, or Brim's own pill, is black there), so
    /// it always catches the pointer; the margin around it is nearly clear.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.01).setFill()
        bounds.fill()
        var core = bounds.insetBy(dx: margin, dy: 0)
        core.origin.y = margin
        core.size.height = bounds.height - margin
        if !hardwareNotch { core = core.insetBy(dx: 10, dy: 0) }
        NSColor.black.setFill()
        NSBezierPath(roundedRect: core, xRadius: 9, yRadius: 9).fill()
        core.origin.y += 9; core.size.height -= 9     // square top: it meets the screen edge
        core.fill()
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
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        MainActor.assumeIsolated { onDrop(urls) }
        return true
    }
}
