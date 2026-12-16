import AppKit
import BrimKit
import SwiftUI

@main
struct BrimApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        MenuBarExtra("Brim", systemImage: "rectangle.topthird.inset.filled") {
            Button(delegate.model.timer.isRunning ? "Pause Focus" : "Start Focus") { delegate.model.toggleTimer() }
            Button("Open Notch") { delegate.notch?.setOpen(true, pinnedFor: 4) }
            Divider()
            Button("Clear Shelf") { delegate.model.shelf.removeAll() }.disabled(delegate.model.shelf.items.isEmpty)
            Divider()
            Button("Quit Brim") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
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

/// Owns the panel over the notch and decides when it takes the mouse.
@MainActor
final class NotchController {
    let model: BrimModel
    private let panel: NSPanel
    private var geometry: NotchGeometry
    private var hover = HoverIntent()
    private var monitors: [Any] = []
    private var dragChangeCount = NSPasteboard(name: .drag).changeCount
    private var pending: DispatchWorkItem?

    init(model: BrimModel) {
        self.model = model
        geometry = Self.measure()
        panel = NSPanel(contentRect: geometry.window, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar + 1           // above the menu bar, public API only
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        install()
        panel.orderFrontRegardless()

        let handler: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.sample() } }
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: handler) as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { e in handler(e); return e } as Any)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remeasure() }
        }
        print("Brim: notch \(geometry.closed) hardware=\(geometry.hasHardwareNotch) window \(geometry.window)")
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
        hover.pinned = dragging || model.dropTargeted
        if hover.update(inside: geometry.isHot(p, isOpen: hover.isOpen), dragging: dragging, at: .now) { apply() }
        panel.ignoresMouseEvents = !geometry.isHot(p, isOpen: hover.isOpen)
        pending?.cancel()
        if let deadline = hover.nextDeadline() {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.sample() } }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, deadline.timeIntervalSinceNow), execute: work)
        }
    }

    func setOpen(_ open: Bool, pinnedFor seconds: TimeInterval) {
        if open { hover.update(inside: true, dragging: true, at: .now); hover.pinned = true }
        apply()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            MainActor.assumeIsolated { self?.hover.pinned = false; self?.sample() }
        }
    }

    private func apply() {
        model.isOpen = hover.isOpen
        if !hover.isOpen { model.dropTargeted = false }
    }
}
