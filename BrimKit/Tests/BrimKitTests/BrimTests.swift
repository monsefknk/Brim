import CoreGraphics
import Foundation
import Testing
@testable import BrimKit

let t0 = Date(timeIntervalSinceReferenceDate: 0)

@Suite struct GeometryTests {
    // Measured on a 14-inch MacBook Pro (1470 × 956 points).
    let mbp = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956), safeAreaTop: 32, leftArea: 645.5, rightArea: 645.5, menuBarHeight: 33)

    @Test func findsTheHardwareNotch() {
        #expect(mbp.hasHardwareNotch)
        #expect(mbp.closed == CGRect(x: 645.5, y: 924, width: 179, height: 32))
        #expect(mbp.open.midX == mbp.closed.midX && mbp.open.maxY == 956)
    }

    @Test func screensWithoutANotchGetAPill() {
        let g = NotchGeometry(screen: CGRect(x: 1470, y: 0, width: 2560, height: 1440), safeAreaTop: 0, leftArea: nil, rightArea: nil, menuBarHeight: 25)
        #expect(!g.hasHardwareNotch)
        #expect(g.closed.midX == 1470 + 1280 && g.closed.maxY == 1440 && g.closed.height == 25)
    }

    @Test func hotZone() {
        #expect(mbp.isHot(CGPoint(x: 735, y: 940), isOpen: false))        // on the notch
        #expect(mbp.isHot(CGPoint(x: 640, y: 950), isOpen: false))        // just beside it, within the margin
        #expect(!mbp.isHot(CGPoint(x: 600, y: 950), isOpen: false))       // menu bar, clicks pass through
        #expect(!mbp.isHot(CGPoint(x: 735, y: 880), isOpen: false))       // below it
        #expect(mbp.isHot(CGPoint(x: 735, y: 800), isOpen: true))         // inside the open panel
        #expect(mbp.isHot(CGPoint(x: 735, y: 957), isOpen: false))        // pinned against the top edge
    }

    @Test func openPanelStaysOnNarrowScreens() {
        let g = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 400, height: 300), safeAreaTop: 0, leftArea: nil, rightArea: nil, menuBarHeight: 24)
        #expect(g.open.minX == 0 || g.open.maxX <= 400)
    }
}

@Suite struct HoverTests {
    @Test func opensOnlyAfterADeliberatePause() {
        var h = HoverIntent()
        h.update(inside: true, at: t0)
        h.update(inside: true, at: t0 + 0.1)
        #expect(!h.isOpen)                                   // a quick sweep doesn't open it
        h.update(inside: true, at: t0 + 0.2)
        #expect(h.isOpen)
    }

    @Test func sweepingPastDoesNotOpen() {
        var h = HoverIntent()
        h.update(inside: true, at: t0); h.update(inside: false, at: t0 + 0.1); h.update(inside: true, at: t0 + 0.15)
        h.update(inside: true, at: t0 + 0.3)
        #expect(!h.isOpen)                                   // the dwell restarted at 0.15
    }

    @Test func closingHasAGracePeriod() {
        var h = HoverIntent()
        h.update(inside: true, at: t0); h.update(inside: true, at: t0 + 0.2)
        h.update(inside: false, at: t0 + 1)
        h.update(inside: false, at: t0 + 1.3)
        #expect(h.isOpen)
        h.update(inside: true, at: t0 + 1.35)                // came back in time
        h.update(inside: false, at: t0 + 1.5); h.update(inside: false, at: t0 + 2)
        #expect(!h.isOpen)
    }

    @Test func dragsOpenAtOnceAndPinningHoldsItOpen() {
        var h = HoverIntent()
        let changed = h.update(inside: true, dragging: true, at: t0)
        #expect(changed)
        h.pinned = true
        h.update(inside: false, at: t0 + 1); h.update(inside: false, at: t0 + 5)
        #expect(h.isOpen)
        #expect(h.nextDeadline() == nil)
    }
}

@Suite struct TimerTests {
    @Test func countsDownPausesAndResumes() {
        var t = FocusTimer(focus: 100, shortBreak: 10, longBreak: 30)
        t.start(at: t0)
        #expect(t.remaining(at: t0 + 40) == 60)
        t.pause(at: t0 + 40)
        #expect(t.remaining(at: t0 + 1000) == 60)
        t.start(at: t0 + 1000)
        #expect(abs(t.progress(at: t0 + 1030) - 0.7) < 1e-9)
    }

    @Test func everyFourthBreakIsLong() {
        var t = FocusTimer(focus: 10, shortBreak: 2, longBreak: 5)
        var now = t0, phases: [FocusTimer.Phase] = []
        for _ in 0..<8 {
            t.start(at: now); now += t.length
            #expect(t.tick(at: now) != nil)
            phases.append(t.phase)
        }
        #expect(phases == [.shortBreak, .focus, .shortBreak, .focus, .shortBreak, .focus, .longBreak, .focus])
        #expect(t.completedFocus == 4)
    }

    @Test func finishedPhaseWaitsForTheUser() {
        var t = FocusTimer(focus: 10)
        t.start(at: t0)
        #expect(t.tick(at: t0 + 9) == nil)
        #expect(t.tick(at: t0 + 10) == .focus)
        #expect(!t.isRunning && t.isIdle && t.phase == .shortBreak)
    }

    @Test func clockFormatting() {
        #expect(FocusTimer.clock(25 * 60) == "25:00")
        #expect(FocusTimer.clock(61.2) == "1:02")      // rounds up: never shows 0:00 while time is left
        #expect(FocusTimer.clock(0) == "0:00")
    }

    @Test func survivesARelaunch() throws {
        var t = FocusTimer(focus: 100); t.start(at: t0)
        let back = try JSONDecoder().decode(FocusTimer.self, from: JSONEncoder().encode(t))
        #expect(back.remaining(at: t0 + 30) == 70)
    }
}

@Suite struct PeekTests {
    @Test func higherPriorityWinsThenTheOtherGetsItsTurn() {
        var q = PeekQueue()
        q.post(Peek(key: "battery", symbol: "bolt", text: "Charging 80%", priority: .info, duration: 3))
        _ = q.current(at: t0)
        q.post(Peek(key: "timer", symbol: "bell", text: "Focus done", priority: .alert, duration: 4))
        #expect(q.current(at: t0 + 1)?.key == "timer")
        #expect(q.current(at: t0 + 4.9)?.key == "timer")
        // Battery lost its spot, so its 3 seconds start again now.
        #expect(q.current(at: t0 + 5.1)?.key == "battery")
        #expect(q.current(at: t0 + 7.9)?.key == "battery")
        #expect(q.current(at: t0 + 8.2) == nil)
    }

    @Test func sameKeyReplaces() {
        var q = PeekQueue()
        q.post(Peek(key: "battery", symbol: "bolt", text: "79%"))
        q.post(Peek(key: "battery", symbol: "bolt", text: "80%"))
        #expect(q.count == 1 && q.current(at: t0)?.text == "80%")
    }

    @Test func untimedPeeksStayUntilRemoved() {
        var q = PeekQueue()
        q.post(Peek(key: "timer", symbol: "timer", text: "12:00", priority: .ambient, duration: nil))
        #expect(q.current(at: t0 + 3600)?.key == "timer")
        q.post(Peek(key: "shelf", symbol: "tray", text: "2 files", duration: 2))
        #expect(q.current(at: t0 + 3601)?.key == "shelf")
        #expect(q.current(at: t0 + 3604)?.key == "timer")
        q.remove(key: "timer")
        #expect(q.current(at: t0 + 3605) == nil)
    }
}

@Suite struct ShelfTests {
    @Test func newestFirstWithoutDuplicates() {
        var s = Shelf()
        s.add([URL(fileURLWithPath: "/tmp/a.png"), URL(fileURLWithPath: "/tmp/b.pdf")])
        let added = s.add([URL(fileURLWithPath: "/tmp/./a.png")])
        #expect(added == 0)
        #expect(s.items.map(\.name) == ["a.png", "b.pdf"])
        #expect(s.summary == "2 files · 1 image")
    }

    @Test func capacityDropsTheOldest() {
        var s = Shelf(capacity: 3)
        for n in 1...5 { s.add([URL(fileURLWithPath: "/tmp/\(n).txt")]) }
        #expect(s.items.map(\.name) == ["5.txt", "4.txt", "3.txt"])
    }

    @Test func pruneForgetsMissingFiles() {
        var s = Shelf()
        s.add([URL(fileURLWithPath: "/tmp/keep"), URL(fileURLWithPath: "/tmp/gone")])
        s.prune { !$0.hasSuffix("gone") }
        #expect(s.items.map(\.name) == ["keep"])
    }
}

@Suite struct OutlineTests {
    let o = NotchOutline(rect: CGRect(x: 0, y: 0, width: 300, height: 100), flare: 10, corner: 20)

    @Test func edgeStartsAndEndsAtTheScreenTop() {
        let e = o.edge()
        #expect(abs(e.first!.x) < 1e-9 && abs(e.first!.y) < 1e-9)
        #expect(abs(e.last!.x - 300) < 1e-9 && abs(e.last!.y) < 1e-9)
        #expect(e.allSatisfy { $0.y <= 100 + 1e-9 })
    }

    @Test func lengthMatchesTheGeometry() {
        // Two flares and two corners are quarter circles; plus two sides and the bottom.
        let curves: CGFloat = .pi * 10 + .pi * 20
        let straights: CGFloat = 2 * (100 - 10 - 20) + (300 - 2 * 10 - 2 * 20)
        let expected = curves + straights
        #expect(abs(o.length - expected) < 0.5)      // polyline is a hair shorter than the true curve
    }

    @Test func traceIsProportional() {
        #expect(o.trace(0).count == 1)
        let half = NotchOutline.length(o.trace(0.5))
        #expect(abs(half - o.length / 2) < 1e-6)
        #expect(abs(o.trace(0.5).last!.x - 150) < 1e-6)     // symmetric: halfway is bottom centre
        #expect(abs(NotchOutline.length(o.trace(1)) - o.length) < 1e-6)
    }
}
