import AppKit
import BrimKit
import Carbon.HIToolbox
import SwiftUI

@main
struct BrimApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra("Brim", systemImage: "rectangle.topthird.inset.filled") {
            BrimMenu(model: delegate.model, notch: { delegate.notch })
        }
    }
}

struct BrimMenu: View {
    @Bindable var model: BrimModel
    var notch: () -> NotchController?
    var body: some View {
        Button(model.timer.isRunning ? "Pause Focus" : "Start Focus") { model.toggleTimer() }
        Button("Open Notch  (⌃⌥B)") { notch()?.toggleFromShortcut() }
        Toggle("Keep Awake", isOn: Binding(get: { model.awake != nil }, set: { $0 ? model.startAwake(minutes: nil) : model.stopAwake() }))
        Button("Pick Colour") { model.pickColor() }
        Divider()
        Picker("Focus Length", selection: $model.focusMinutes) {
            ForEach([15, 25, 45, 50], id: \.self) { Text("\($0) minutes").tag($0) }
        }
        Toggle("Trackpad Feedback", isOn: $model.haptics)
        Toggle("Battery in the Notch", isOn: $model.batteryInNotch)
        Toggle("Calendar in the Notch", isOn: Binding(get: { model.calendarAccess == .granted }, set: { model.setCalendar($0) }))
        Toggle("Open at Login", isOn: $model.opensAtLogin)
        Divider()
        Button("Clear Shelf") { model.shelf.removeAll() }.disabled(model.shelf.items.isEmpty)
        Divider()
        Button("Quit Brim") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = BrimModel(restore: !ProcessInfo.processInfo.arguments.contains("-snapshot"))
    var notch: NotchController?

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count {
            Snapshots.render(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        notch = NotchController(model: model)
        model.startClock()
        model.post(Peek(key: "hello", symbol: "sparkles", text: "Brim", duration: 2))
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
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var pending: DispatchWorkItem?
    /// Opened from the keyboard: stays open until the pointer has visited it, or a click lands elsewhere.
    private var openedByShortcut = false
    private var hotKey: EventHotKeyRef?
    nonisolated(unsafe) static weak var shared: NotchController?

    init(model: BrimModel) {
        self.model = model
        geometry = Self.measure()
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

        let moved: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { e in moved(e); return e } as Any)
        // Scrolls reach us only while the pointer is over the notch (elsewhere the panel ignores the mouse).
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            MainActor.assumeIsolated { self?.scrolled(e) ?? false } ? nil : e
        } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.clickedElsewhere() }
        } as Any)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remeasure() }
        }
        registerHotKey()
    }

    private func install() {
        let w = geometry.window
        let layout = NotchLayout(window: w.size, notch: geometry.closed.size, notchCenterX: geometry.closed.midX - w.minX)
        panel.contentView = NSHostingView(rootView: NotchView(model: model, layout: layout))
        panel.setFrame(w, display: true)
    }

    private func remeasure() { geometry = Self.measure(); install() }

    static func measure() -> NotchGeometry {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        return NotchGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                             leftArea: screen.auxiliaryTopLeftArea?.width, rightArea: screen.auxiliaryTopRightArea?.width,
                             menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY)
    }

    /// A drag is "in flight" if the drag pasteboard changed and the button is down.
    private var isDraggingFile: Bool {
        guard NSEvent.pressedMouseButtons & 1 == 1 else { return false }
        let c = NSPasteboard(name: .drag).changeCount
        return c != dragChangeCount && (NSPasteboard(name: .drag).types?.contains(.fileURL) ?? false)
    }

    func sample() {
        let p = NSEvent.mouseLocation
        let dragging = isDraggingFile
        if NSEvent.pressedMouseButtons & 1 == 0 { dragChangeCount = NSPasteboard(name: .drag).changeCount }
        let inside = geometry.isHot(p, isOpen: hover.isOpen)
        if openedByShortcut && inside { openedByShortcut = false }
        hover.pinned = dragging || model.dropTargeted || openedByShortcut
        if hover.update(inside: inside, dragging: dragging, at: .now) { apply() }
        panel.ignoresMouseEvents = !geometry.isHot(p, isOpen: hover.isOpen) && !openedByShortcut
        pending?.cancel()
        if let deadline = hover.nextDeadline() {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sample() } }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, deadline.timeIntervalSinceNow), execute: work)
        }
    }

    /// Two-finger swipe up closes the open notch; swipe down on the closed notch opens it at once.
    /// Returns true if the event was used.
    private func scrolled(_ e: NSEvent) -> Bool {
        let scale = e.hasPreciseScrollingDeltas ? 1.0 : 10.0
        let flip = e.isDirectionInvertedFromDevice ? -1.0 : 1.0
        let phase: SwipeDetector.Phase =
            !e.momentumPhase.isEmpty ? .momentum :
            e.phase.contains(.began) || e.phase.contains(.mayBegin) ? .began :
            e.phase.contains(.ended) || e.phase.contains(.cancelled) ? .ended :
            e.phase.contains(.changed) ? .changed : .none
        guard let dir = swipe.feed(fingerDX: e.scrollingDeltaX * scale * flip, fingerDY: e.scrollingDeltaY * scale * flip, phase: phase, at: .now) else { return false }
        switch dir {
        case .up where hover.isOpen:
            openedByShortcut = false
            hover.dismiss(); apply()
            panel.ignoresMouseEvents = !geometry.isHot(NSEvent.mouseLocation, isOpen: false)
            return true
        case .down where !hover.isOpen:
            hover.force(at: .now); apply()
            panel.ignoresMouseEvents = false
            return true
        default:
            return false
        }
    }

    private func clickedElsewhere() {
        guard openedByShortcut else { return }
        openedByShortcut = false
        hover.dismiss(); apply()
        panel.ignoresMouseEvents = true
    }

    func toggleFromShortcut() {
        if hover.isOpen {
            openedByShortcut = false
            hover.dismiss()
        } else {
            hover.force(at: .now)
            openedByShortcut = true
        }
        apply()
        panel.ignoresMouseEvents = !hover.isOpen
    }

    private func apply() {
        guard model.isOpen != hover.isOpen else { return }
        model.isOpen = hover.isOpen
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
