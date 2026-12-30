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

    @Test func hotZoneCoversTheNotchAndMargin() {
        #expect(mbp.hotZone == CGRect(x: 637.5, y: 916, width: 195, height: 40))
        #expect(mbp.hotZone.contains(mbp.closed))
    }

    @Test func windowLeavesRoomForTheShadow() {
        let w = mbp.window, o = mbp.reach
        #expect(mbp.open.size == NotchGeometry.openSize && w.midX == o.midX && w.maxY == o.maxY)
        // The shadow fades over about twice its 14-point radius, 6 points lower.
        #expect(o.minX - w.minX >= 28 && w.maxX - o.maxX >= 28 && o.minY - w.minY >= 34)
        #expect(!mbp.isHot(CGPoint(x: o.minX - 10, y: 900), isOpen: true))    // clicks on the shadow pass through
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

    @Test func aRepeatedPeekGetsItsFullTimeAgain() {
        var q = PeekQueue()
        // A volume key held for 3 s: a new level every 0.2 s, each worth 1.6 s on screen.
        for i in 0...15 {
            let t = t0 + Double(i) * 0.2
            q.post(Peek(key: "level", symbol: "speaker", text: "\(i)%", priority: .alert, duration: 1.6))
            #expect(q.current(at: t)?.text == "\(i)%")
        }
        #expect(q.current(at: t0 + 3 + 1.5)?.key == "level")
        #expect(q.current(at: t0 + 3 + 1.7) == nil)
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

    @Test func pruneKeepsFilesOnADisconnectedDisk() {
        var s = Shelf()
        s.add(["/Volumes/Stick/a.pdf", "/Volumes/Here/b.pdf", "/Users/me/c.pdf"].map { URL(fileURLWithPath: $0) })
        s.prune { $0 == "/Volumes/Here" }              // that disk is connected, but its file is gone
        #expect(s.items.map(\.path) == ["/Volumes/Stick/a.pdf"])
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
        let sides: CGFloat = 2 * (100 - 10 - 20)
        let bottom: CGFloat = 300 - 2 * 10 - 2 * 20
        let straights = sides + bottom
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

@Suite struct DismissTests {
    @Test func swipedClosedStaysClosedUntilThePointerLeaves() {
        var h = HoverIntent()
        h.force(at: t0)
        #expect(h.isOpen)
        h.dismiss()
        h.update(inside: true, at: t0 + 1); h.update(inside: true, at: t0 + 3)
        #expect(!h.isOpen)                                   // resting on the notch doesn't reopen it
        h.update(inside: false, at: t0 + 4)
        h.update(inside: true, at: t0 + 5); h.update(inside: true, at: t0 + 5.3)
        #expect(h.isOpen)                                    // leaving and coming back does
    }

    @Test func aFileDragOverridesTheDismissal() {
        var h = HoverIntent()
        h.dismiss()
        h.update(inside: true, dragging: true, at: t0)
        #expect(h.isOpen && !h.suppressed)
    }
}

@Suite struct SwipeTests {
    @Test func oneTrackpadGestureFiresOnce() {
        var s = SwipeDetector()
        var fired: [SwipeDetector.Direction] = []
        if let d = s.feed(fingerDX: 0, fingerDY: 4, phase: .began, at: t0) { fired.append(d) }
        for i in 1...20 { if let d = s.feed(fingerDX: 0.5, fingerDY: 6, phase: .changed, at: t0 + Double(i) * 0.01) { fired.append(d) } }
        if let d = s.feed(fingerDX: 0, fingerDY: 0, phase: .ended, at: t0 + 0.3) { fired.append(d) }
        for _ in 0..<10 { if let d = s.feed(fingerDX: 0, fingerDY: 8, phase: .momentum, at: t0 + 0.4) { fired.append(d) } }
        #expect(fired == [.up])
    }

    @Test func smallOrSlantedMovementIsIgnored() {
        var s = SwipeDetector()
        _ = s.feed(fingerDX: 0, fingerDY: 0, phase: .began, at: t0)
        #expect(s.feed(fingerDX: 0, fingerDY: -12, phase: .changed, at: t0) == nil)
        #expect(s.feed(fingerDX: 0, fingerDY: 0, phase: .ended, at: t0) == nil)       // too short
        _ = s.feed(fingerDX: 0, fingerDY: 0, phase: .began, at: t0 + 1)
        #expect(s.feed(fingerDX: 50, fingerDY: 30, phase: .changed, at: t0 + 1) == nil) // neither up nor sideways
        _ = s.feed(fingerDX: 0, fingerDY: 0, phase: .began, at: t0 + 2)
        #expect(s.feed(fingerDX: 30, fingerDY: 0, phase: .changed, at: t0 + 2) == nil)  // sideways needs more
    }

    @Test func sidewaysSwipesFireOncePerGesture() {
        var s = SwipeDetector()
        var fired: [SwipeDetector.Direction] = []
        for (n, dx) in [(0.0, -9.0), (1.0, 9.0)] {
            _ = s.feed(fingerDX: 0, fingerDY: 0, phase: .began, at: t0 + n)
            for i in 1...20 { if let d = s.feed(fingerDX: dx, fingerDY: 1, phase: .changed, at: t0 + n + Double(i) * 0.01) { fired.append(d) } }
            _ = s.feed(fingerDX: 0, fingerDY: 0, phase: .ended, at: t0 + n + 0.3)
        }
        #expect(fired == [.left, .right])
    }

    @Test func downSwipes() {
        var s = SwipeDetector()
        _ = s.feed(fingerDX: 0, fingerDY: 0, phase: .began, at: t0)
        #expect(s.feed(fingerDX: 2, fingerDY: -40, phase: .changed, at: t0) == .down)
    }

    @Test func mouseWheelClicksGroupByTime() {
        var s = SwipeDetector()
        #expect(s.feed(fingerDX: 0, fingerDY: 10, phase: .none, at: t0) == nil)
        #expect(s.feed(fingerDX: 0, fingerDY: 10, phase: .none, at: t0 + 0.1) == nil)
        #expect(s.feed(fingerDX: 0, fingerDY: 10, phase: .none, at: t0 + 0.2) == .up)
        #expect(s.feed(fingerDX: 0, fingerDY: 10, phase: .none, at: t0 + 1) == nil)   // new gesture, starts over
    }
}

@Suite struct AgendaTests {
    func event(_ title: String, inMinutes m: Double, length: Double = 30, allDay: Bool = false) -> AgendaEvent {
        AgendaEvent(id: title, title: title, start: t0 + m * 60, end: t0 + (m + length) * 60, isAllDay: allDay)
    }

    @Test func upcomingSkipsAllDayAndFinished() {
        let list = Agenda.upcoming([event("Later", inMinutes: 90), event("Holiday", inMinutes: -60, length: 1440, allDay: true),
                                    event("Done", inMinutes: -60), event("Now", inMinutes: -10), event("Soon", inMinutes: 5)], at: t0)
        #expect(list.map(\.title) == ["Now", "Soon", "Later"])
    }

    @Test func remindersAtTenFiveOneAndStart() {
        let e = event("Standup", inMinutes: 12)
        var announced = Set<Int>(), fired: [Int] = []
        for second in stride(from: 0.0, through: 13 * 60, by: 10) {
            if let m = Agenda.dueMark(for: e, at: t0 + second, announced: announced) { announced.insert(m); fired.append(m) }
        }
        #expect(fired == [10, 5, 1, 0])
    }

    @Test func wakingFromSleepGivesOneCurrentReminderNotABacklog() {
        let e = event("Review", inMinutes: 3)
        #expect(Agenda.dueMark(for: e, at: t0, announced: []) == 5)
        #expect(Agenda.dueMark(for: e, at: t0, announced: [1]) == nil)     // already past it
    }

    @Test func relativeText() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        #expect(Agenda.relative(event("a", inMinutes: 3.2), at: t0, calendar: cal) == "in 4 min")
        #expect(Agenda.relative(event("a", inMinutes: 0.5), at: t0, calendar: cal) == "now")
        #expect(Agenda.relative(event("a", inMinutes: -5, length: 25), at: t0, calendar: cal) == "ends in 20 min")
        #expect(Agenda.relative(event("a", inMinutes: 150), at: t0, calendar: cal) == "at 02:30")   // t0 is midnight UTC, Jan 1 2001
    }

    @Test func meetingLinks() {
        #expect(MeetingLink.find(in: nil, "Room 4", "Join: https://us02web.zoom.us/j/8812345678?pwd=abc.") == URL(string: "https://us02web.zoom.us/j/8812345678?pwd=abc"))
        #expect(MeetingLink.find(in: "https://meet.google.com/abc-defg-hij") == URL(string: "https://meet.google.com/abc-defg-hij"))
        #expect(MeetingLink.find(in: "<https://teams.microsoft.com/l/meetup-join/19%3ameeting_X/0?context=1>")?.host == "teams.microsoft.com")
        #expect(MeetingLink.find(in: "https://example.com/zoom.us/j/1", "Lunch") == nil)
    }
}

@Suite struct BatteryTests {
    @Test func readsIOKitDescriptions() {
        let r = BatteryReading(description: ["Current Capacity": 41, "Max Capacity": 50, "Power Source State": "Battery Power",
                                             "Is Charging": false, "Time to Empty": 135, "Time to Full Charge": -1])
        #expect(r == BatteryReading(percent: 82, pluggedIn: false, charging: false, minutesToEmpty: 135))
        #expect(r?.detail == "2:15 left")
        #expect(BatteryReading(description: ["Max Capacity": 0]) == nil)
    }

    @Test func symbolsAndDetails() {
        #expect(BatteryReading(percent: 82, pluggedIn: false, charging: false).symbol == "battery.75percent")
        #expect(BatteryReading(percent: 9, pluggedIn: false, charging: false).symbol == "battery.0percent")
        #expect(BatteryReading(percent: 50, pluggedIn: true, charging: true, minutesToFull: 40).symbol == "battery.100percent.bolt")
        #expect(BatteryReading(percent: 76, pluggedIn: true, charging: false).symbol == "powerplug.fill")
        #expect(BatteryReading(percent: 50, pluggedIn: true, charging: true).detail == "Charging")         // no estimate yet
        #expect(BatteryReading(percent: 50, pluggedIn: true, charging: true, minutesToFull: 40).detail == "Full in 0:40")
        #expect(BatteryReading(percent: 100, pluggedIn: true, charging: false).detail == "Charged")
        // Measured on this Mac: AC attached, IsCharging = No, held at 76% (pmset: "AC attached; not charging").
        let held = BatteryReading(description: ["Current Capacity": 76, "Max Capacity": 100, "Power Source State": "AC Power",
                                                "Is Charging": false, "Time to Empty": 0, "Time to Full Charge": 0])
        #expect(held?.detail == "On hold")
        #expect(held?.explanation.contains("holding the charge at 76%") == true)
        #expect(BatteryReading(percent: 60, pluggedIn: false, charging: false, minutesToEmpty: -1).detail == nil)
    }

}

@Suite struct NowPlayingTests {
    @Test func parsesMusicAndSpotify() {
        let music = NowPlayingParser.parse("Clair de Lune\tDebussy\tplaying\t65.2\t302.5", player: .music)
        #expect(music == Track(player: .music, title: "Clair de Lune", artist: "Debussy", isPlaying: true, position: 65.2, duration: 302.5))
        let spotify = NowPlayingParser.parse("Song\tBand\tpaused\t10\t200000", player: .spotify)
        #expect(spotify?.duration == 200 && spotify?.isPlaying == false)
        #expect(abs((spotify?.progress ?? 0) - 0.05) < 1e-9)
    }

    @Test func decimalCommasAndEmptyAnswers() {
        #expect(NowPlayingParser.parse("A\tB\tplaying\t12,5\t100,0", player: .music)?.position == 12.5)
        #expect(NowPlayingParser.parse("", player: .music) == nil)
        #expect(NowPlayingParser.parse("only\tfour\tparts\there", player: .music) == nil)
    }

    @Test func timeFormat() {
        #expect(NowPlayingParser.time(222.9) == "3:42")
        #expect(NowPlayingParser.time(-3) == "0:00")
    }

    @Test func parsesAlbumAndArtwork() {
        let s = NowPlayingParser.parse("Song\tBand\tplaying\t1\t200000\tRecord\thttps://i.scdn.co/image/ab67", player: .spotify)
        #expect(s?.album == "Record")
        #expect(s?.artworkURL == "https://i.scdn.co/image/ab67")
        #expect(s?.duration == 200)
        // Music sends no address; AppleScript's "missing value" means none.
        #expect(NowPlayingParser.parse("A\tB\tpaused\t1\t2\tC\t", player: .music)?.artworkURL == nil)
        #expect(NowPlayingParser.parse("A\tB\tpaused\t1\t2\tC\tmissing value", player: .spotify)?.artworkURL == nil)
    }

    @Test func youtubeMusicLines() {
        let chrome = Browser.all[0]
        let t = NowPlayingParser.parse("Song\tArtist\tplaying\t42.5\tNaN\tAlbum\thttps://lh3.googleusercontent.com/x=w544", player: .youtubeMusic, browser: chrome)
        #expect(t?.duration == 0)              // a live stream reports NaN
        #expect(t?.position == 42.5)
        #expect(t?.browser == chrome)
        #expect(t?.player.bundleID == nil)
    }

    @Test func browserScriptsEscapeTheJavaScript() {
        let js = NowPlayingParser.youtubeMusicJS(command: .next)
        let chrome = NowPlayingParser.browserScript(Browser.all[0], javaScript: js)
        #expect(chrome.contains("execute t javascript \"document.querySelector('.next-button')?.click()\""))
        let safari = NowPlayingParser.browserScript(Browser.all.last!, javaScript: "say(\"hi\")")
        #expect(safari.contains("do JavaScript \"say(\\\"hi\\\")\" in t"))
        #expect(NowPlayingParser.youtubeMusicJS.contains("\\t"))     // the separator survives into the page
    }

    @Test func seekUsesADotWhateverTheLocale() {
        #expect(NowPlayingParser.appleScript(.seek(61.5), player: .music) == "tell application \"Music\" to set player position to 61.50")
        #expect(NowPlayingParser.appleScript(.playPause, player: .spotify) == "tell application \"Spotify\" to playpause")
        #expect(NowPlayingParser.youtubeMusicJS(command: .seek(10)).contains("currentTime=10.0"))
    }

    @Test func sourcesAskTheRightPlayers() {
        #expect(PlayerSource.automatic.players == [.spotify, .music])
        #expect(!PlayerSource.automatic.players.contains(.youtubeMusic))
        #expect(PlayerSource.youtubeMusic.players == [.youtubeMusic])
        #expect(PlayerSource(rawValue: "spotify") == .spotify)
    }

    @Test func songKeyIgnoresPosition() {
        let a = Track(player: .music, title: "A", artist: "B", isPlaying: true, position: 1, duration: 9)
        var b = a; b.position = 5; b.isPlaying = false
        #expect(a.songKey == b.songKey)
    }

    @Test func catalogSearchAndPick() {
        let t = Track(player: .music, title: "The One", artist: "Kodaline", isPlaying: true, position: 0, duration: 197)
        let url = CatalogArtwork.searchURL(for: t)!.absoluteString
        #expect(url.hasPrefix("https://itunes.apple.com/search?"))
        #expect(url.contains("term=Kodaline%20The%20One") && url.contains("entity=song"))
        let json = """
        {"resultCount":2,"results":[
          {"trackName":"The One (Live)","artistName":"Someone Else","artworkUrl100":"https://is1.mzstatic.com/a/100x100bb.jpg"},
          {"trackName":"The One","artistName":"Kodaline","artworkUrl100":"https://is1.mzstatic.com/b/100x100bb.jpg"}]}
        """.data(using: .utf8)!
        #expect(CatalogArtwork.artworkURL(fromSearchResponse: json, for: t)?.absoluteString == "https://is1.mzstatic.com/b/600x600bb.jpg")
        #expect(CatalogArtwork.artworkURL(fromSearchResponse: Data("{\"results\":[]}".utf8), for: t) == nil)
        #expect(CatalogArtwork.searchURL(for: Track(player: .music, title: "", artist: "", isPlaying: false, position: 0, duration: 0)) == nil)
    }

    @Test func sourceLabelAndByline() {
        var t = Track(player: .music, title: "Demons", artist: "Doja Cat", isPlaying: true, position: 0, duration: 100)
        #expect(t.sourceLabel == "Apple Music" && t.byline == "Doja Cat")
        t.album = "Scarlet"
        #expect(t.byline == "Doja Cat — Scarlet")
        t.album = "Demons"
        #expect(t.byline == "Doja Cat")      // a single named after the song adds nothing
        t.player = .youtubeMusic
        #expect(t.sourceLabel == "YouTube Music")
    }

    @Test func pausedSongStaysWhileThePlayerIsOpen() {
        let last = Track(player: .music, title: "The One", artist: "Kodaline", isPlaying: true, position: 100, duration: 197)
        let kept = TrackContinuity.resolve(found: nil, previous: last, playerStillOpen: true, positionNow: 104)
        #expect(kept?.isPlaying == false && kept?.position == 104 && kept?.title == "The One")
        #expect(TrackContinuity.resolve(found: nil, previous: last, playerStillOpen: false, positionNow: 104) == nil)
        var other = last; other.title = "Next"
        #expect(TrackContinuity.resolve(found: other, previous: last, playerStillOpen: true, positionNow: 0) == other)
    }

    @Test func vinylHoldsItsAngleWhenPaused() {
        var spin = SpinClock()
        #expect(spin.angle(at: t0) == 0)
        spin.set(playing: true, at: t0)
        #expect(abs(spin.angle(at: t0 + 0.9) - 180) < 0.001)          // 33⅓ rpm is 200° a second
        spin.set(playing: false, at: t0 + 0.9)
        #expect(abs(spin.angle(at: t0 + 60) - 180) < 0.001)           // still while paused
        spin.set(playing: true, at: t0 + 60)
        spin.set(playing: true, at: t0 + 60.5)                         // a repeat doesn't restart it
        #expect(abs(spin.angle(at: t0 + 60.9) - 0) < 0.001 || abs(spin.angle(at: t0 + 60.9) - 360) < 0.001)
    }
}

@Suite struct LoadTests {
    @Test func cpuLoadIsTheBusyShareBetweenSamples() {
        let a = CPUTicks(user: 1000, system: 500, idle: 8500, nice: 0)
        let b = CPUTicks(user: 1300, system: 600, idle: 9100, nice: 0)
        #expect(abs(CPUTicks.load(from: a, to: b) - 0.4) < 1e-12)
        #expect(CPUTicks.load(from: b, to: b) == 0)
        #expect(CPUTicks.load(from: b, to: a) == 0)       // counters reset: no nonsense
    }

    @Test func memoryUsed() {
        let m = MemoryLoad.used(appPages: 300_000, wiredPages: 150_000, compressedPages: 50_000, pageSize: 16_384, physical: 16 << 30)
        #expect(abs(m - 0.4768) < 0.001)
    }
}

@Suite struct ToolTests {
    @Test func swatchFormats() {
        let s = Swatch(red: 0.4, green: 0.86, blue: 0.62)
        #expect(s.hex == "#66DB9E" && s.rgb == "rgb(102, 219, 158)")
        #expect(Swatch(red: 1.2, green: -0.1, blue: 0.5).hex == "#FF0080")     // clamped
    }

    @Test func readableTextOnSwatches() {
        #expect(Swatch(r: 255, g: 255, b: 255).prefersDarkText)
        #expect(!Swatch(r: 0, g: 0, b: 0).prefersDarkText)
        #expect(Swatch(r: 255, g: 204, b: 0).prefersDarkText)      // yellow wants black text
        #expect(!Swatch(r: 0, g: 64, b: 160).prefersDarkText)      // navy wants white
    }

    @Test func historyIsNewestFirstWithoutRepeats() {
        var h = SwatchHistory(); h.capacity = 3
        for v: UInt8 in [1, 2, 3, 2, 4] { h.add(Swatch(r: v, g: v, b: v)) }
        #expect(h.swatches.map(\.r) == [4, 2, 3])
    }

    @Test func awakeLabels() {
        #expect(AwakeSession(until: t0 + 42 * 60 - 5).label(at: t0) == "Awake · 42 min")
        #expect(AwakeSession(until: t0 + 65 * 60).label(at: t0) == "Awake · 1:05")
        #expect(AwakeSession(until: nil).label(at: t0) == "Awake")
        #expect(!AwakeSession(until: t0).isActive(at: t0 + 1) && AwakeSession(until: nil).isActive(at: t0 + 1e6))
    }
}

@Suite struct ExtrasTests {
    @Test func lyricsFollowTheSong() {
        let l = Lyrics(lrc: "[ar: someone]\n[00:05.00] First line\n[00:09.50]\n[00:12.00][01:00.00] Chorus\nno stamp")!
        #expect(l.lines.count == 4)
        #expect(l.line(at: 2) == nil)
        #expect(l.line(at: 5) == "First line")
        #expect(l.line(at: 9.6) == nil)          // an instrumental gap
        #expect(l.line(at: 30) == "Chorus" && l.line(at: 61) == "Chorus")
        #expect(Lyrics(lrc: "just words\nno times") == nil)
    }

    @Test func lyricsRequestAndAnswer() {
        let t = Track(player: .music, title: "Demons", artist: "Doja Cat", album: "Scarlet", isPlaying: true, position: 0, duration: 196.4)
        let url = LyricsSource.requestURL(for: t)!.absoluteString
        #expect(url.hasPrefix("https://lrclib.net/api/get?") && url.contains("duration=196") && url.contains("album_name=Scarlet"))
        let ok = Data(#"{"syncedLyrics":"[00:01.00] Hi","instrumental":false}"#.utf8)
        #expect(LyricsSource.lyrics(fromResponse: ok)?.line(at: 2) == "Hi")
        #expect(LyricsSource.lyrics(fromResponse: Data(#"{"syncedLyrics":null,"instrumental":true}"#.utf8)) == nil)
    }

    @Test func lyricsSearchPicksTheRightVersion() {
        let t = Track(player: .music, title: "Demons (feat. Someone) [Remastered]", artist: "Doja Cat", album: "Demons - Single", isPlaying: true, position: 0, duration: 196.4)
        let url = LyricsSource.searchURL(for: t)!.absoluteString
        #expect(url.hasPrefix("https://lrclib.net/api/search?track_name=Demons&"))
        let answer = Data("""
        [{"trackName":"Demons","artistName":"Imagine Dragons","duration":196,"syncedLyrics":"[00:01.00] wrong artist"},
         {"trackName":"Demons","artistName":"Doja Cat","duration":240,"syncedLyrics":"[00:01.00] wrong length"},
         {"trackName":"Demons","artistName":"Doja Cat","duration":196.2,"syncedLyrics":null},
         {"trackName":"demons","artistName":"Doja Cat, Someone","duration":197,"syncedLyrics":"[00:01.00] right"}]
        """.utf8)
        #expect(LyricsSource.lyrics(fromSearchResponse: answer, for: t)?.line(at: 2) == "right")
        var live = t; live.duration = 0
        #expect(LyricsSource.searchURL(for: live) == nil)           // no length, no way to tell versions apart
    }

    @Test func plainTitles() {
        #expect(LyricsSource.plainTitle("Heroes - 2017 Remaster") == "Heroes")
        #expect(LyricsSource.plainTitle("Heroes - Single Version") == "Heroes")
        #expect(LyricsSource.plainTitle("One (Live)") == "One (Live)")           // another recording
        #expect(LyricsSource.plainTitle("Stay With Me") == "Stay With Me")
        #expect(LyricsSource.plainTitle("Anti-Hero") == "Anti-Hero")
        #expect(LyricsSource.plainTitle("(With You)") == "(With You)")
    }

    @Test func failedFetchesAreRetriedAfterAMinute() {
        var g = FetchGate()
        let once = [0.0, 500].map { g.shouldFetch("a", at: t0 + $0) }
        #expect(once == [true, false])                   // once per song
        g.failed("a", at: t0 + 500)
        let again = [530.0, 561, 562].map { g.shouldFetch("a", at: t0 + $0) }
        #expect(again == [false, true, false])
        let next = g.shouldFetch("b", at: t0 + 600)
        g.failed("a", at: t0 + 600)                      // an old song's failure
        let later = g.shouldFetch("b", at: t0 + 900)
        #expect(next && !later)
    }

    @Test func versionsCompare() {
        #expect(AppVersion("v1.1")! > AppVersion("1.0")!)
        #expect(AppVersion("1.10")! > AppVersion("1.9")!)
        #expect(AppVersion("1.0.0")! == AppVersion("1.0")!)
        #expect(AppVersion("beta") == nil && AppVersion("1.x") == nil)
    }

    @Test func releaseFromGitHub() {
        let json = Data("""
        {"tag_name":"v1.1","html_url":"https://github.com/monsefknk/Brim/releases/tag/v1.1","body":"New","draft":false,"prerelease":false,
         "assets":[{"name":"Brim.zip","browser_download_url":"https://github.com/monsefknk/Brim/releases/download/v1.1/Brim.zip"}]}
        """.utf8)
        let r = Release.latest(fromResponse: json)
        #expect(r?.version == AppVersion("1.1")! && r?.zipURL?.lastPathComponent == "Brim.zip")
        let elsewhere = Data(#"{"tag_name":"v9","html_url":"https://x.y","assets":[{"name":"a.zip","browser_download_url":"https://evil.example/a.zip"}]}"#.utf8)
        #expect(Release.latest(fromResponse: elsewhere) == nil)
        // A release without a download is still news; a download from anywhere else isn't one.
        let page = #""tag_name":"v9","html_url":"https://github.com/monsefknk/Brim/releases/tag/v9""#
        let bare = Release.latest(fromResponse: Data("{\(page),\"assets\":[]}".utf8))
        #expect(bare?.version == AppVersion("9")! && bare?.zipURL == nil)
        let fake = Data("{\(page),\"assets\":[{\"name\":\"a.zip\",\"browser_download_url\":\"https://evilgithub.com/a.zip\"}]}".utf8)
        #expect(Release.latest(fromResponse: fake)?.zipURL == nil)
        #expect(Release.latest(fromResponse: Data(#"{"message":"API rate limit exceeded"}"#.utf8)) == nil)
    }
}

@Suite struct BrightnessTests {
    @Test func curveMatchesTheSlider() {
        // Slider position and light output, read off a MacBook Air whose display peaks at 420.
        for (slider, light) in [(0.0, 0.0), (0.25, 12.36), (0.5, 140), (0.6408, 185.93), (0.7608, 241.09), (1, 420)] {
            #expect(abs(BrightnessCurve.slider(light: light, full: 420)! - slider) < 0.01)
        }
        #expect(BrightnessCurve.slider(light: 500, full: 420) == 1)
        #expect(BrightnessCurve.slider(light: 10, full: 0) == nil)
    }

    /// Feeds readings of (level, seconds, idle) and returns which ones showed the bar.
    private func shown(_ w: inout BrightnessWatch, _ readings: [(Double, Double, Double)]) -> [Bool] {
        readings.map { w.feed($0.0, idle: $0.2, at: t0 + $0.1) }
    }

    /// Readings that move evenly from a level, untouched by hand. Spelled out: older compilers give up on it in one line.
    private func ramp(_ steps: ClosedRange<Int>, level: Double, by rise: Double, from start: Double, every gap: Double) -> [(Double, Double, Double)] {
        steps.map { step -> (Double, Double, Double) in
            let n = Double(step)
            let light: Double = level + n * rise
            let time: Double = start + n * gap
            return (light, time, 0)
        }
    }

    @Test func keyPressesShowWhetherTheyJumpOrFade() {
        var w = BrightnessWatch()
        let jump = shown(&w, [(0.5, 0, 0), (0.5625, 60, 0)])
        #expect(jump == [false, true])                   // the first reading is just where it is
        let fade = shown(&w, ramp(1...6, level: 0.5625, by: 0.0104, from: 120, every: 0.04))
        #expect(fade.contains(true))                     // a fade over a quarter second
    }

    @Test func slowDriftStaysHidden() {
        var w = BrightnessWatch()
        let drift = shown(&w, ramp(0...40, level: 0.5, by: 0.005, from: 0, every: 0.2))
        #expect(!drift.contains(true))
    }

    @Test func dimmingAndComingBackStayHidden() {
        var w = BrightnessWatch()
        // Nobody there, so macOS dims; back again; and then a real key press.
        let seen = shown(&w, [(0.8, 0, 0), (0.4, 120, 120), (0.8, 200, 0), (0.7375, 210, 0)])
        #expect(seen == [false, false, false, true])
    }

    @Test func quietAroundAWakeUp() {
        var w = BrightnessWatch()
        _ = shown(&w, [(0.8, 0, 0)])
        w.quiet(until: t0 + 3)
        let seen = shown(&w, [(0.2, 1, 0), (0.8, 2, 0), (0.86, 4, 0)])
        #expect(seen == [false, false, true])
    }
}

@Suite struct AccentTests {
    @Test func choiceSurvivesARelaunch() {
        let pink = Accent.custom(Accent.presets[2].swatch)
        #expect(Accent(saved: pink.saved) == pink && pink.name == "Pink")
        #expect(Accent(saved: Accent.system.saved) == .system && Accent(saved: nil) == .system)
        #expect(Accent.custom(Swatch(r: 1, g: 2, b: 3)).name == "Custom (#010203)")
        #expect(Swatch(hex: "nope") == nil && Swatch(hex: "#12345") == nil)
    }

    @Test func darkColoursAreLightenedForTheBlackNotch() {
        for p in Accent.presets { #expect(p.swatch.visibleOnBlack == p.swatch) }
        for dark in [Swatch(r: 0, g: 0, b: 0), Swatch(r: 0, g: 0, b: 180), Swatch(r: 80, g: 0, b: 40)] {
            let seen = dark.visibleOnBlack
            #expect((seen.luminance + 0.05) / 0.05 >= 4.5)
            #expect(seen.b >= seen.g)                                         // still the same kind of colour
        }
    }
}

@Suite struct HeadphoneTests {
    private func json(_ name: String, _ fields: String, group: String = "device_connected") -> Data {
        Data("{\"SPBluetoothDataType\":[{\"\(group)\":[{\"\(name)\":{\(fields)}}]}]}".utf8)
    }
    private let pro = #""device_vendorID":"0x004C","device_productID":"0x2024","device_minorType":"Headphones""#
    private let levels = #","device_batteryLevelLeft":"100%","device_batteryLevelRight":"90%","device_batteryLevelCase":"75%""#

    @Test func readsAirPodsEvenWhenRenamed() {
        let r = HeadphoneReport(named: "Pods of Sam", inProfilerJSON: json("Pods of Sam", pro + levels))
        #expect(r == HeadphoneReport(kind: .airPodsPro, levels: [.left: 1, .right: 0.9, .case: 0.75]))
        #expect(HeadphoneReport(named: "Speaker", inProfilerJSON: json("Pods of Sam", pro)) == nil)
        // Devices that aren't connected still list the levels they had last time.
        #expect(HeadphoneReport(named: "Pods of Sam", inProfilerJSON: json("Pods of Sam", pro + levels, group: "device_not_connected")) == nil)
    }

    @Test func otherHeadphonesHaveOneLevel() {
        let sony = HeadphoneReport(named: "WH-1000XM5", inProfilerJSON: json("WH-1000XM5", #""device_batteryLevelMain":"70%""#))
        #expect(sony == HeadphoneReport(kind: .headphones, levels: [.whole: 0.7]))
        let box = HeadphoneReport(named: "Boom", inProfilerJSON: json("Boom", #""device_minorType":"Speaker""#))
        #expect(box == HeadphoneReport(kind: .speaker, levels: [:]))
    }

    @Test func arrivalStaysLongEnoughToRead() {
        var a = HeadphoneArrival(name: "Pods", kind: .airPodsPro, at: t0)
        #expect(a.endsAt == t0 + 4.5 && !a.isComplete)
        a.learn(HeadphoneReport(kind: .airPodsPro, levels: [.left: 1, .right: 0.9]), at: t0 + 0.2)
        #expect(a.readings[.left]?.at == t0 + HeadphoneArrival.landed)       // rings wait for the landing
        a.learn(HeadphoneReport(kind: .airPodsPro, levels: [.left: 0.99, .right: 0.9, .case: 0.5]), at: t0 + 2)
        #expect(a.readings[.left]?.at == t0 + HeadphoneArrival.landed && a.readings[.left]?.level == 0.99)
        #expect(a.isComplete && abs(a.endsAt.timeIntervalSince(t0) - 5.4) < 0.001)
    }

    @Test func oneConnectionIsShownOnce() {
        var g = ArrivalGate(present: ["mouse"])
        let first = g.update(["mouse", "pods"], at: t0)
        let output = g.chosen("pods", at: t0 + 1)                             // becomes the output a second later
        _ = g.update(["mouse"], at: t0 + 100)
        let flicker = g.update(["mouse", "pods"], at: t0 + 101)               // a call starts: gone for a moment
        _ = g.update(["mouse"], at: t0 + 200)
        let later = g.update(["mouse", "pods"], at: t0 + 300)
        #expect(first == "pods" && !output && flicker == nil && later == "pods")
    }

    @Test func springsStartAtRestAndSettle() {
        #expect(Motion.spring(-1, response: 0.5, damping: 0.6) == 0 && Motion.spring(0, response: 0.5, damping: 0.6) == 0)
        #expect(abs(Motion.spring(3, response: 0.5, damping: 0.6) - 1) < 0.001)
        let peak = stride(from: 0.0, to: 1, by: 0.01).map { Motion.spring($0, response: 0.5, damping: 0.6) }.max()!
        #expect(peak > 1.02 && peak < 1.2)
    }
}

@Suite struct PowerMomentTests {
    @Test func wordsFollowTheBattery() {
        func words(_ connected: Bool, _ r: BatteryReading) -> [String] {
            let m = PowerMoment(connected: connected, reading: r, at: t0)
            return [m.title, m.detail]
        }
        #expect(words(true, BatteryReading(percent: 64, pluggedIn: true, charging: true, minutesToFull: 48)) == ["Charging", "Full in 0:48"])
        #expect(words(true, BatteryReading(percent: 64, pluggedIn: true, charging: true, minutesToFull: 0)) == ["Charging", "Working out the time"])
        #expect(words(true, BatteryReading(percent: 80, pluggedIn: true, charging: false)) == ["Plugged In", "Running on power"])
        #expect(words(true, BatteryReading(percent: 100, pluggedIn: true, charging: false)) == ["Fully Charged", "Running on power"])
        #expect(words(false, BatteryReading(percent: 64, pluggedIn: false, charging: false, minutesToEmpty: 263)) == ["Unplugged", "4:23 left"])
        #expect(words(false, BatteryReading(percent: 64, pluggedIn: false, charging: false)) == ["Unplugged", "On battery"])
    }

    @Test func aMomentIsShort() {
        let r = BatteryReading(percent: 50, pluggedIn: true, charging: true)
        for connected in [true, false] {
            let m = Moment.power(PowerMoment(connected: connected, reading: r, at: t0))
            #expect(m.endsAt > t0 + 3 && m.endsAt < t0 + 5 && m.startedAt == t0)
        }
    }
}

@Suite struct HappeningTests {
    private func words(_ w: Happening.What) -> [String] {
        let h = Happening(w, at: t0)
        return [h.title, h.detail]
    }

    @Test func wordsForEachOne() {
        #expect(words(.timer(finished: .focus, next: 300)) == ["Focus Done", "Time for a 5 min break"])
        #expect(words(.timer(finished: .shortBreak, next: 1500)) == ["Break Over", "Ready for 25 min of focus?"])
        #expect(words(.batteryLow(BatteryReading(percent: 20, pluggedIn: false, charging: false, minutesToEmpty: 65))) == ["Low Battery", "1:05 left, plug in soon"])
        #expect(words(.batteryLow(BatteryReading(percent: 10, pluggedIn: false, charging: false))) == ["Low Battery", "Plug in soon"])
        #expect(words(.batteryFull(BatteryReading(percent: 100, pluggedIn: true, charging: false))) == ["Fully Charged", "You can unplug now"])
        #expect(words(.batteryFull(BatteryReading(percent: 80, pluggedIn: true, charging: false)))[0] == "Charged to 80%")
        #expect(words(.meeting(title: "Standup", start: t0 + 299, video: true)) == ["Standup", "Starts in 5 min · video call"])
        #expect(words(.meeting(title: "Standup", start: t0 + 1, video: false)) == ["Standup", "Starting now"])
        #expect(words(.unlocked(hour: 9, away: 12 * 60)) == ["Good Morning", "Away for 12 min"])
        #expect(words(.unlocked(hour: 15, away: 125 * 60)) == ["Good Afternoon", "Away for 2 h 5 min"])
        #expect(words(.unlocked(hour: 23, away: nil)) == ["Good Evening", "Welcome back"])
    }

    @Test func drivesSayWhatIsFree() {
        let d = Drive(name: "Backup", total: 512_110_190_592, free: 186_000_000_000)
        #expect(d.detail == "186 GB free of 512 GB")
        #expect(abs((d.used ?? 0) - 0.637) < 0.001)
        #expect(Drive(name: "Stick").detail == "Connected" && Drive(name: "Stick").used == nil)
        let sizes: [(Int64, String)] = [(7_520_000_000, "7.5 GB"), (2_000_398_934_016, "2 TB"), (999_900_000, "1 GB"), (64_000_000_000, "64 GB"), (0, "0 bytes")]
        for (bytes, text) in sizes { #expect(Drive.size(bytes) == text) }
    }

    @Test func onlyRealDrivesCount() {
        func shown(_ c: String?, inside: Bool = false, network: Bool = false, hidden: Bool = false) -> Bool {
            Drive.isWorthShowing(connection: c, isInternal: inside, isNetwork: network, isHidden: hidden)
        }
        #expect(shown("USB") && shown("PCI-Express") && shown("Secure Digital", inside: true))
        #expect(!shown("Virtual Interface") && !shown("Disk Image"))
        #expect(!shown("Apple Fabric", inside: true) && !shown(nil, network: true) && !shown("USB", hidden: true))
    }
}

@Suite struct BatteryWatchTests {
    private func on(_ p: Int) -> BatteryReading { BatteryReading(percent: p, pluggedIn: true, charging: true) }
    private func held(_ p: Int) -> BatteryReading { BatteryReading(percent: p, pluggedIn: true, charging: false) }
    private func off(_ p: Int) -> BatteryReading { BatteryReading(percent: p, pluggedIn: false, charging: false) }

    @Test func warnsAtTwentyAndTen() {
        var w = BatteryWatch()
        let levels = [22, 21, 20, 19, 11, 10, 9, 5]
        let said = levels.map { w.update(off($0), cable: false, at: t0) }
        #expect(said == [nil, nil, .low, nil, nil, .low, nil, nil])
        _ = w.update(on(5), cable: true, at: t0)
        let pulled = w.update(off(15), cable: false, at: t0)       // the unplug animation just said 15%
        let later = w.update(off(10), cable: false, at: t0)
        #expect(pulled == nil && later == .low)
    }

    @Test func startingUpLowIsNotNews() {
        var w = BatteryWatch()
        let first = w.update(off(15), cable: false, at: t0)
        let next = w.update(off(14), cable: false, at: t0 + 60)
        #expect(first == nil && next == nil)
    }

    @Test func fullOnceChargingReallyStops() {
        var w = BatteryWatch()
        _ = w.update(on(99), cable: true, at: t0)
        let paused = w.update(held(99), cable: true, at: t0 + 10)
        let waits = w.isWaiting
        _ = w.update(on(99), cable: true, at: t0 + 12)              // only a pause
        let stopped = w.update(held(100), cable: true, at: t0 + 60)
        let done = w.update(held(100), cable: true, at: t0 + 69)
        let again = w.update(held(100), cable: true, at: t0 + 200)
        #expect(paused == nil && waits && stopped == nil && done == .full && again == nil && !w.isWaiting)
    }

    @Test func pluggedInFullOrHeldEarlyIsNotNews() {
        var w = BatteryWatch()
        let already = [0.0, 30].map { w.update(held(100), cable: true, at: t0 + $0) }
        #expect(already == [nil, nil])
        _ = w.update(on(50), cable: true, at: t0 + 40)
        let hot = [50.0, 80].map { w.update(held(50), cable: true, at: t0 + $0) }     // paused half full: not done
        #expect(hot == [nil, nil])
    }
}

@Suite struct MomentLineTests {
    private let timer = Happening(.timer(finished: .focus, next: 300), at: t0)
    private let drive = Happening(.drive(Drive(name: "Stick")), at: t0)
    private var plug: Moment { .power(PowerMoment(connected: true, reading: BatteryReading(percent: 50, pluggedIn: true, charging: true), at: t0)) }

    @Test func oneAfterTheOther() {
        var l = MomentLine()
        l.add(.happening(timer), at: t0, blocked: false)
        l.add(.happening(drive), at: t0 + 1, blocked: false)
        #expect(l.current?.kind == .timer)
        l.advance(at: t0 + 5.2, blocked: false)
        #expect(l.current?.kind == .drive && l.current?.startedAt == t0 + 5.2)
        l.advance(at: t0 + 9.8, blocked: false)
        #expect(l.current == nil)
    }

    @Test func theChargerComesFirst() {
        var l = MomentLine()
        l.add(.happening(timer), at: t0, blocked: false)
        l.add(plug, at: t0 + 1, blocked: false)
        #expect(l.current?.kind == .charger)
        l.advance(at: t0 + 4.4, blocked: false)
        #expect(l.current?.kind == .timer)                          // hardly seen, so it's shown again
    }

    @Test func waitsForTheNotchAndTheLock() {
        var l = MomentLine()
        l.add(plug, at: t0, blocked: true)
        l.add(.happening(timer), at: t0, blocked: true)
        l.add(.happening(drive), at: t0, blocked: true)
        #expect(l.current == nil)
        l.add(.happening(Happening(.unlocked(hour: 9, away: 600), at: t0 + 600)), at: t0 + 600, blocked: false)
        #expect(l.current?.kind == .unlock)
        l.advance(at: t0 + 603.4, blocked: false)
        #expect(l.current?.kind == .timer)
        l.advance(at: t0 + 604, blocked: true)                      // opened: gone
        l.advance(at: t0 + 610, blocked: false)
        #expect(l.current == nil)                                   // and the drive is old news
    }

    @Test func forgetsWhatIsNoLongerTrue() {
        var l = MomentLine()
        let low = Happening(.batteryLow(BatteryReading(percent: 20, pluggedIn: false, charging: false)), at: t0)
        l.add(.happening(low), at: t0, blocked: false)
        l.forget(.lowBattery)
        #expect(l.current == nil)
        l.add(.happening(drive), at: t0, blocked: false)
        l.add(.happening(Happening(.drive(Drive(name: "Second partition")), at: t0)), at: t0, blocked: false)
        l.advance(at: t0 + 4.6, blocked: false)
        #expect(l.current == nil)
    }
}

@Suite struct DownloadsTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private func mark(_ agent: String, _ id: String, age: TimeInterval = 1) -> String {
        "0083;" + String(UInt64(1_700_000_000 - age), radix: 16) + ";" + agent + ";" + id
    }
    private func file(_ id: UInt64, _ name: String, _ mark: String?, size: Int64 = 1_000_000) -> FolderEntry {
        FolderEntry(id: id, name: name, size: size, mark: mark)
    }

    @Test func airDropAndDownloadsAreToldApart() {
        let old = file(1, "old.pdf", mark("sharingd", "A", age: 90000))
        var w = DownloadsWatch(present: [old])
        let photo = file(2, "Beach.heic", mark("sharingd", "B")), second = file(3, "Cat.heic", mark("sharingd", "C"))
        let app = file(4, "App.dmg", mark("Safari", "D")), chat = file(5, "chat.jpg", mark("WhatsApp", ""))
        let got = w.update([old, photo, second, app, chat], at: now)
        #expect(got == [.init(origin: .airDrop, files: FileBatch(name: "Beach.heic", count: 2, bytes: 2_000_000)),
                        .init(origin: .browser, files: FileBatch(name: "App.dmg", bytes: 1_000_000))])
        let again = w.update([old, photo, second, app, chat], at: now + 5)
        #expect(again.isEmpty && !w.isWaiting)
    }

    @Test func renamingMovingAndUnzippingAreNotNews() {
        let zip = file(1, "photos.zip", mark("Brave", "Z"))
        var w = DownloadsWatch(present: [])
        let first = w.update([zip], at: now)
        let unzipped = FolderEntry(id: 2, name: "photos", size: 0, isFolder: true, mark: mark("Brave", "Z"))
        let moved = file(3, "from-desktop.pdf", mark("sharingd", "M", age: 86400))
        let second = w.update([file(1, "renamed.zip", mark("Brave", "Z")), unzipped, moved], at: now + 3)
        #expect(first.count == 1 && second.isEmpty)
    }

    @Test func waitsUntilADownloadIsDone() {
        var w = DownloadsWatch(present: [])
        let during = w.update([file(1, "Movie.mp4.crdownload", nil), file(2, "Firefox.zip", nil, size: 0), file(3, ".hidden", mark("sharingd", "H"))], at: now)
        let waits = w.isWaiting                                    // for Firefox's empty stand-in
        let done = w.update([file(1, "Movie.mp4", mark("Chrome", "K")), file(9, "Firefox.zip", mark("Firefox", "F"))], at: now + 2)
        #expect(during.isEmpty && waits && !w.isWaiting)
        #expect(done == [.init(origin: .browser, files: FileBatch(name: "Firefox.zip", count: 2, bytes: 2_000_000))])
    }

    @Test func aMarkCanComeAMomentLater() {
        var w = DownloadsWatch(present: [])
        let bare = w.update([file(1, "note.txt", nil)], at: now)
        let marked = w.update([file(1, "note.txt", mark("sharingd", "N"))], at: now + 2)
        #expect(bare.isEmpty && marked.count == 1)
        // Something saved here by hand never gets one, and stops being waited for.
        _ = w.update([file(2, "mine.txt", nil)], at: now)
        _ = w.update([file(2, "mine.txt", nil)], at: now + 7)
        #expect(!w.isWaiting)
    }

    @Test func wordsAndPictures() {
        func words(_ w: Happening.What) -> [String] { let h = Happening(w, at: t0); return [h.title, h.detail] }
        #expect(words(.airDrop(FileBatch(name: "Beach.heic", bytes: 2_400_000), sent: false)) == ["Beach.heic", "Received with AirDrop · 2.4 MB"])
        #expect(words(.airDrop(FileBatch(name: "a.pdf", count: 3), sent: true)) == ["3 files", "Sent with AirDrop"])
        #expect(words(.download(FileBatch(name: "App.dmg", bytes: 84_000_000))) == ["App.dmg", "Downloaded · 84 MB"])
        let symbols = ["a.HEIC", "b.mov", "c.zip", "d.pdf", "Folder"].map { FileBatch(name: $0).symbol }
        #expect(symbols == ["photo.fill", "film.fill", "zipper.page", "doc.text.fill", "folder.fill"])
        let asks = MomentKind.allCases.filter(\.needsDownloads)
        #expect(asks == [.airDrop, .download])
    }
}

@Suite struct TabChoiceTests {
    private let all = ["music", "focus", "shelf", "notes"]

    @Test func hidingKeepsTheOrder() {
        var c = TabChoice(all: all)
        c.set("focus", shown: false)
        c.set("music", shown: false)
        c.set("music", shown: true)
        #expect(c.shown == ["music", "shelf", "notes"] && !c.shows("focus"))
    }

    @Test func oneTabAlwaysStays() {
        var c = TabChoice(all: all)
        for t in all { c.set(t, shown: false) }
        #expect(c.shown == ["notes"] && !c.canHide("notes"))
        #expect(TabChoice(all: all, hidden: Set(all)).shown == all)
        #expect(TabChoice(all: all, hidden: ["gone", "focus"]).hidden == ["focus"])
    }

    @Test func swipesSkipHiddenTabs() {
        let c = TabChoice(all: all, hidden: ["focus", "shelf"])
        #expect(c.step(from: "music", by: 1) == "notes" && c.step(from: "notes", by: -1) == "music")
        #expect(c.step(from: "notes", by: 1) == nil && c.step(from: "music", by: -1) == nil)
    }

    @Test func hidingTheOpenTabMovesToTheNearest() {
        let c = TabChoice(all: all, hidden: ["focus", "notes"])
        #expect(c.nearest(to: "focus") == "shelf" && c.nearest(to: "notes") == "shelf" && c.nearest(to: "music") == "music")
    }
}

@Suite struct WakeTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func meeting(in minutes: Double) -> AgendaEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return AgendaEvent(id: "m", title: "Standup", start: start, end: start.addingTimeInterval(1800))
    }

    @Test func withNothingPlannedItSleepsAMinute() {
        #expect(Wake.next(after: now, deadlines: [nil, nil]) == now.addingTimeInterval(60))
        #expect(Wake.next(after: now, deadlines: [], soon: true) == now.addingTimeInterval(5))
    }

    @Test func theTimerEndsOnTime() {
        let end = now.addingTimeInterval(12.5)
        #expect(Wake.next(after: now, deadlines: [now.addingTimeInterval(40), end, nil]) == end)
        #expect(Wake.next(after: now, deadlines: [now.addingTimeInterval(1500)]) == now.addingTimeInterval(60))
    }

    @Test func everyReminderIsOnTime() {
        // 5 minutes 20 seconds before, the next mark is the one at five minutes.
        let soon = Wake.next(after: now, deadlines: [], events: [meeting(in: 5 + 20.0 / 60)])
        #expect(abs(soon.timeIntervalSince(now) - 20) < 0.001)
        // Right on a mark, that mark is being announced now: the next one counts.
        #expect(Wake.next(after: now, deadlines: [], events: [meeting(in: 5)]) == now.addingTimeInterval(60))
        let start = Wake.next(after: now, deadlines: [], events: [meeting(in: 0.5)])
        #expect(abs(start.timeIntervalSince(now) - 30) < 0.001)
    }

    @Test func somethingLateNeverSpins() {
        let late = Wake.next(after: now, deadlines: [now.addingTimeInterval(-100)])
        #expect(late > now && late < now.addingTimeInterval(1))
    }

    /// A whole focus session with a meeting in it, waking only when told to.
    @Test func aSessionNeedsFewWakeUps() {
        var timer = FocusTimer()
        timer.start(at: now)
        let events = [meeting(in: 12)]
        var at = now, wakes = 0, announced: Set<Int> = [], finished: Date?
        while finished == nil, wakes < 200 {
            at = Wake.next(after: at, deadlines: [timer.endsAt], events: events)
            wakes += 1
            if let mark = Agenda.dueMark(for: events[0], at: at, announced: announced) { announced.insert(mark) }
            if timer.tick(at: at) != nil { finished = at }
        }
        #expect(finished == now.addingTimeInterval(25 * 60))
        #expect(announced == [10, 5, 1, 0])
        #expect(wakes < 35)
    }
}

@Suite struct DropSpotTests {
    @Test func theMiddleIsTheShelf() {
        #expect(DropSpot.at(300, in: 0...600) == .shelf)         // under the notch
        #expect(DropSpot.at(-20, in: 0...600) == .shelf)
        #expect(DropSpot.at(380, in: 0...600) == .airDrop)
        #expect(DropSpot.at(700, in: 100...700) == .airDrop)
        #expect(DropSpot.at(400, in: 100...700) == .shelf)
    }
}

@Suite struct NotchKeyTests {
    @Test func arrowsAndNumbersChangeTabs() {
        #expect(NotchKey.action(code: 123, typing: false, modified: false) == .previousTab)
        #expect(NotchKey.action(code: 124, typing: false, modified: false) == .nextTab)
        #expect(NotchKey.action(code: 18, typing: false, modified: false) == .tab(0))
        #expect(NotchKey.action(code: 26, typing: false, modified: false) == .tab(6))
        #expect(NotchKey.action(code: 49, typing: false, modified: false) == .playPause)
    }

    @Test func aNoteKeepsItsKeys() {
        for code: UInt16 in [123, 124, 18, 49] { #expect(NotchKey.action(code: code, typing: true, modified: false) == nil) }
        #expect(NotchKey.action(code: 53, typing: true, modified: false) == .close)
    }

    @Test func otherShortcutsPassThrough() {
        #expect(NotchKey.action(code: 53, typing: false, modified: true) == nil)
        #expect(NotchKey.action(code: 0, typing: false, modified: false) == nil)
    }
}

@Suite struct OwnCopiesTests {
    private let root = "/Users/me/Library/Application Support/Brim/Dropped"

    @Test func onlyItsOwnFoldersCanGo() {
        let found = OwnCopies.folder(of: "\(root)/A1/Beach.heic", root: root)
        #expect(found == "\(root)/A1")
        let inside: [String] = ["", "/", "/loose.txt", "/../Beach.heic", "/A1/", "/A1/..", "/A1/deep/file", "x/A1/file"]
        let elsewhere: [String] = ["/Users/me/Desktop/Beach.heic", "/", ""]
        for path in inside.map({ "\(root)\($0)" }) + elsewhere {
            let folder = OwnCopies.folder(of: path, root: root)
            #expect(folder == nil)
        }
        #expect(OwnCopies.folder(of: "/A1/file", root: "") == nil)
        #expect(OwnCopies.folder(of: "/A1/file", root: "/") == nil)
    }

    @Test func aFolderStaysWhileAnyOfItsFilesDoes() {
        let one = "\(root)/A/1.jpg", two = "\(root)/A/2.jpg", other = "\(root)/B/3.jpg", mine = "/Users/me/Desktop/4.jpg"
        let afterOne = OwnCopies.unneeded(before: [one, two, other, mine], after: [two], root: root)
        #expect(afterOne == ["\(root)/B"])
        let afterAll = OwnCopies.unneeded(before: [one, two, mine], after: [], root: root)
        #expect(afterAll == ["\(root)/A"])
        let notOurs = OwnCopies.unneeded(before: [mine], after: [], root: root)
        #expect(notOurs.isEmpty)
    }
}

@Suite struct BreakTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func aBreakCanStartByItself() {
        var t = FocusTimer()
        t.start(at: now)
        let end = now.addingTimeInterval(25 * 60)
        let finished = t.tick(at: end, startsBreaks: true)
        #expect(finished == .focus && t.phase == .shortBreak && t.isRunning)
        #expect(t.remaining(at: end) == 5 * 60)
        // The next session waits.
        let over = t.tick(at: end.addingTimeInterval(5 * 60), startsBreaks: true)
        #expect(over == .shortBreak && t.phase == .focus && t.isIdle)
    }

    @Test func otherwiseItWaits() {
        var t = FocusTimer()
        t.start(at: now)
        // The Mac slept through the end: a break that starts by itself is still a whole one.
        var slept = t
        let late = now.addingTimeInterval(3 * 3600)
        _ = slept.tick(at: late, startsBreaks: true)
        #expect(slept.remaining(at: late) == 5 * 60)
        _ = t.tick(at: late)
        #expect(!t.isRunning && t.phase == .shortBreak)
    }
}

@Suite struct HomeTests {
    @Test func theTabsBelowThePanelKeepItOpen() {
        let g = NotchGeometry(screen: CGRect(x: 0, y: 0, width: 1470, height: 956), safeAreaTop: 32, leftArea: 645.5, rightArea: 645.5, menuBarHeight: 32)
        let gap = CGPoint(x: 735, y: g.open.minY - 4), tabs = CGPoint(x: 735, y: g.open.minY - 20), below = CGPoint(x: 735, y: g.reach.minY - 3)
        #expect(g.isHot(gap, isOpen: true))
        #expect(g.isHot(tabs, isOpen: true))
        #expect(!g.isHot(below, isOpen: true))
        #expect(!g.isHot(tabs, isOpen: false))
    }

    @Test func theClipboardKeepsTheNewestFirst() {
        var h = ClipHistory()
        h.add("one"); h.add("two"); h.add("one")
        #expect(h.texts == ["one", "two"])
        let blank = h.add("  \n"), huge = h.add(String(repeating: "x", count: ClipHistory.longest + 1))
        #expect(!blank && !huge)
        for i in 0..<50 { h.add("text \(i)") }
        #expect(h.texts.count == ClipHistory.capacity)
        #expect(h.texts.first == "text 49")
    }

    @Test func passwordsAreLeftOut() {
        #expect(ClipHistory.mayKeep(types: ["public.utf8-plain-text"]))
        #expect(!ClipHistory.mayKeep(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
    }

    @Test func homeTakesAppsOnceAndNothingElse() {
        var h = HomeApps(["/Applications/A.app/", "/Applications/A.app", "/tmp/file.txt", "relative.app"])
        #expect(h.paths == ["/Applications/A.app"])
        for i in 0..<20 { h.add("/Applications/\(i).app") }
        #expect(h.isFull && h.paths.count == HomeApps.capacity)
        h.remove("/Applications/A.app")
        #expect(!h.isFull)
    }

    @Test func appsOnHomeCanBeChangedAndMoved() {
        var h = HomeApps(["/A.app", "/B.app", "/C.app"])
        h.replace("/B.app", with: "/D.app/")
        #expect(h.paths == ["/A.app", "/D.app", "/C.app"])
        h.replace("/A.app", with: "/C.app")             // there already: they trade places
        #expect(h.paths == ["/C.app", "/D.app", "/A.app"])
        let odd = h.replace("/C.app", with: "/tmp/x.txt")
        #expect(!odd)
        h.move("/A.app", by: -1)
        h.move("/C.app", by: -1)
        #expect(h.paths == ["/C.app", "/A.app", "/D.app"])
        #expect(!h.canMove("/D.app", by: 1))
        #expect(h.canMove("/D.app", by: -1))
    }

    @Test func appsAreReadFromTheDock() {
        let good: [String: Any] = ["tile-data": ["file-data": ["_CFURLString": "file:///Applications/My%20App.app/"]]]
        let odd: [Any] = [good, "text", ["tile-data": 3], ["tile-data": ["file-data": ["_CFURLString": "https://example.com"]]]]
        #expect(HomeApps.inDock(odd) == ["/Applications/My App.app"])
    }
}
