import AppKit
import BrimKit

/// Debug only (`BRIM_BENCH=1`): runs the notch through what it does all day, on made-up content, and
/// logs what each part costs: processor time, wake-ups, and frames that came late.
@MainActor
final class Bench: NSObject {
    private struct Part { var name: String; var seconds: Double; var start: () -> Void; var step: ((Int) -> Void)?; var every = 0.0 }

    private let model: BrimModel
    private var link: CADisplayLink?
    private var last = 0.0
    private var gaps: [Double] = []
    /// The latest frame on each tab, to see which one is slow to appear.
    private var worst: [String: Double] = [:]

    init(model: BrimModel) { self.model = model }

    func run(in view: NSView, only: String) {
        // Real files, so their icons are really looked up.
        model.shelf.add(["/System/Applications/Notes.app", "/System/Applications/Music.app", "/System/Library/CoreServices/Finder.app", "/Applications"].map { URL(fileURLWithPath: $0) })
        let link = view.displayLink(target: self, selector: #selector(frame))
        let song = Track(player: .spotify, title: "Golden Hour Drive", artist: "Low Tide", album: "Coastline", isPlaying: true, position: 74, duration: 214)
        let tabs = BrimModel.Tab.allCases.filter { $0 != .mirror }
        let kinds = MomentKind.allCases
        let m = model
        let parts = [
            Part(name: "closed", seconds: 10) { m.isOpen = false },
            Part(name: "closed, timer on", seconds: 8) { m.timer.start(at: .now) },
            Part(name: "player, playing", seconds: 6) { m.timer.reset(); m.track = song; m.trackFetchedAt = .now; m.isOpen = true; m.tab = .player },
            Part(name: "player, paused", seconds: 4) { m.showCommand(.playPause) },
            Part(name: "focus, song playing", seconds: 5) { m.showCommand(.playPause); m.tab = .focus; m.timer.start(at: .now) },
            Part(name: "opening and closing", seconds: 6, start: { m.timer.reset() }, step: { _ in m.isOpen.toggle() }, every: 0.5),
            Part(name: "changing tabs", seconds: 5, start: { m.isOpen = true }, step: { [self] in
                worst[m.tab.rawValue] = max(worst[m.tab.rawValue] ?? 0, gaps.suffix(24).max() ?? 0)
                m.tab = tabs[$0 % tabs.count]
            }, every: 0.35),
            Part(name: "animations", seconds: 14, start: { m.isOpen = false; m.track = nil }, step: { m.preview(kinds[$0 % kinds.count]) }, every: 1.4),
        ].filter { only == "1" || $0.name.hasPrefix(only) }
        Task {
            try? await Task.sleep(for: .seconds(3))
            link.add(to: .main, forMode: .common)
            self.link = link
            for part in parts {
                part.start()
                try? await Task.sleep(for: .seconds(0.8))        // past the change itself
                // Watching frames costs something too, so not where nothing should move.
                link.isPaused = part.name.hasPrefix("closed") || part.name.hasSuffix("paused")
                gaps = []; last = 0
                let before = Self.usage(), began = Date.now, ticks = model.ticks
                if let step = part.step {
                    var i = 0
                    while Date.now.timeIntervalSince(began) < part.seconds { step(i); i += 1; try? await Task.sleep(for: .seconds(part.every)) }
                } else {
                    try? await Task.sleep(for: .seconds(part.seconds))
                }
                let after = Self.usage(), time = Date.now.timeIntervalSince(began)
                let usual = gaps.sorted().dropFirst(gaps.count / 2).first ?? 0
                let late = gaps.filter { $0 > usual * 1.6 }
                NotchController.log(String(format: "bench: %@: %.2f%% cpu, %.1f wake-ups/s, %d ticks, %d frames, %d late, worst %.0f ms",
                                           part.name.padding(toLength: 20, withPad: " ", startingAt: 0), (after.cpu - before.cpu) / time * 100,
                                           Double(after.wakes - before.wakes) / time, model.ticks - ticks, gaps.count, late.count, (gaps.max() ?? 0) * 1000))
            }
            NotchController.log("bench: latest frame per tab: " + worst.sorted { $0.value > $1.value }.map { "\($0.key) \(Int($0.value * 1000))" }.joined(separator: ", "))
            NotchController.log("bench: done, \(Self.usage().memory / 1_048_576) MB")
            exit(0)
        }
    }

    /// A day's use in under a minute, nearly invisible: memory should level off, not climb.
    /// `only` is one part of it: "tabs", "shelf", "drops", "moments", or a tab's name to go back and forth
    /// between that one and Focus. Opening and closing is always there.
    func soak(_ view: NSView, only: String? = nil) {
        func does(_ part: String) -> Bool { only == nil || only == part }
        view.window?.alphaValue = 0.02
        let one = BrimModel.Tab.allCases.first { $0.key == only }
        let tabs = one.map { [.focus, $0, .focus, $0, .focus, $0] } ?? BrimModel.Tab.allCases.filter { $0 != .mirror }
        let m = model, kinds = MomentKind.allCases
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: "/System/Applications"), includingPropertiesForKeys: nil)) ?? []
        NotchController.log("soak: turning through \(one != nil || does("tabs") ? tabs.map(\.key).joined(separator: " ") : "nothing"), 0 MB")
        Task {
            try? await Task.sleep(for: .seconds(2))
            for round in 0..<8 {
                for i in 0..<12 {
                    m.isOpen = true
                    for tab in tabs { if one != nil || does("tabs") { m.tab = tab }; try? await Task.sleep(for: .milliseconds(45)) }
                    if does("shelf"), !files.isEmpty { m.drop([files[(round * 12 + i) % files.count]], on: .shelf) }
                    m.dropTargeted = does("drops") && i % 2 == 0
                    try? await Task.sleep(for: .milliseconds(45))
                    m.dropTargeted = false
                    m.isOpen = false
                    if does("moments") { m.preview(kinds[i % kinds.count]) }
                    try? await Task.sleep(for: .milliseconds(120))
                }
                NotchController.log("soak: \((round + 1) * 12) openings, \(Self.usage().memory / 1_048_576) MB, shelf \(m.shelf.items.count)")
            }
            m.isOpen = false
            try? await Task.sleep(for: .seconds(6))
            NotchController.log("soak: after a rest, \(Self.usage().memory / 1_048_576) MB")
            exit(0)
        }
    }

    /// Saves what's really on screen while the notch opens, changes tabs and closes.
    func film(_ view: NSView, to dir: URL) {
        let m = model
        m.track = Track(player: .spotify, title: "Golden Hour Drive", artist: "Low Tide", album: "Coastline", isPlaying: true, position: 74, duration: 214)
        Task {
            try? await Task.sleep(for: .seconds(2))
            for (name, change) in [("open", { m.isOpen = true }), ("tab", { m.tab = .focus }), ("drop", { m.dropTargeted = true }), ("close", { m.isOpen = false })] as [(String, () -> Void)] {
                change()
                let began = Date.now
                var shots: [(Int, NSBitmapImageRep)] = []
                while Date.now.timeIntervalSince(began) < 0.5 {
                    try? await Task.sleep(for: .milliseconds(12))
                    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { break }
                    let at = Int(Date.now.timeIntervalSince(began) * 1000)
                    view.cacheDisplay(in: view.bounds, to: rep)
                    shots.append((at, rep))
                }
                for (at, rep) in shots { try? rep.representation(using: .png, properties: [:])?.write(to: dir.appending(path: String(format: "%@-%03d.png", name, at))) }
                try? await Task.sleep(for: .seconds(0.5))
                if name == "drop" { m.dropTargeted = false }
            }
            exit(0)
        }
    }

    @objc private func frame(_ link: CADisplayLink) {
        // Measured by the clock on the wall: a busy main thread makes the next call late.
        let now = CACurrentMediaTime()
        if last > 0 { gaps.append(now - last) }
        last = now
    }

    private static func usage() -> (cpu: Double, wakes: UInt64, memory: UInt64) {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let ticks = Double(info.ri_user_time + info.ri_system_time)
        return (ticks * Double(base.numer) / Double(base.denom) / 1e9, info.ri_pkg_idle_wkups + info.ri_interrupt_wkups, info.ri_phys_footprint)
    }
}

/// A drag that nobody is making, for the rehearsal.
@MainActor
final class MadeUpDrag: NSObject, @preconcurrency NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingLocation: NSPoint
    let draggingSource: Any?
    init(board: NSPasteboard, at point: CGPoint, source: Any?) {
        draggingPasteboard = board
        draggingLocation = point
        draggingSource = source
        super.init()
    }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}

/// Stands in for Photos: promises a file and writes it when asked.
final class PromiseSource: NSObject, NSFilePromiseProviderDelegate {
    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "Beach.jpg" }
    func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        do { try Data([0xFF, 0xD8, 0xFF]).write(to: url); completionHandler(nil) } catch { completionHandler(error) }
    }
}
