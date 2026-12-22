import AppKit
import AVFoundation
import BrimKit
import SwiftUI
import UniformTypeIdentifiers

/// Layout numbers, in the window's SwiftUI coordinates (origin top-left).
struct NotchLayout {
    var window: CGSize
    var open: CGSize           // the open panel; the window around it leaves room for the shadow
    var notch: CGSize          // the hardware notch (or pill)
    var notchCenterX: CGFloat  // relative to the window

    /// Both wings get the width the peek's text needs (symmetry looks calmer than a lopsided notch).
    static func wingWidth(for peek: Peek?) -> CGFloat {
        guard let text = peek?.text else { return 0 }
        if peek?.key == "music" { return 40 }        // just a cover and a meter
        if peek?.level != nil { return 74 }          // an icon and a slim bar
        let w = (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
        return max(NotchGeometry.wingWidth, min(180, ceil(w) + 26))
    }

    func rect(expansion e: CGFloat, wing: CGFloat) -> CGRect {
        let closedW = notch.width + 2 * wing + 2 * flare(0)
        let closed = CGRect(x: notchCenterX - closedW / 2, y: 0, width: closedW, height: notch.height)
        let open = CGRect(x: notchCenterX - self.open.width / 2, y: 0, width: self.open.width, height: self.open.height)
        return CGRect(x: closed.minX + (open.minX - closed.minX) * e, y: 0,
                      width: closed.width + (open.width - closed.width) * e,
                      height: closed.height + (open.height - closed.height) * e)
    }
    /// The small panel for a moment, `a` of the way open from `base`.
    func moment(from base: CGRect, _ a: CGFloat) -> CGRect {
        let s = MomentView.size, x = notchCenterX - s.width / 2
        return CGRect(x: base.minX + (x - base.minX) * a, y: 0, width: base.width + (s.width - base.width) * a, height: base.height + (s.height - base.height) * a)
    }
    func flare(_ e: CGFloat) -> CGFloat { 6 + 8 * e }
    func corner(_ e: CGFloat) -> CGFloat { 10 + 14 * e }
}

struct NotchShape: Shape {
    var flare: CGFloat
    var corner: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, corner) }
        set { flare = newValue.first; corner = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addLines(NotchOutline(rect: rect, flare: flare, corner: corner).edge())
        p.closeSubpath()       // closes along the top edge of the screen
        return p
    }
}

struct NotchView: View {
    @Bindable var model: BrimModel
    var layout: NotchLayout
    /// For snapshots: a fixed expansion instead of the animated open/closed state.
    var fixedExpansion: CGFloat?
    /// For snapshots: this many seconds into a moment.
    var fixedMomentTime: Double?
    @Environment(\.accessibilityReduceMotion) private var calm

    private var e: CGFloat { fixedExpansion ?? (model.isOpen ? 1 : 0) }
    private var wingKey: String { model.peek.map { "\($0.key)\($0.text.count > 8)" } ?? "" }

    var body: some View {
        let wing = NotchLayout.wingWidth(for: model.peek)
        let moment = model.isOpen ? nil : model.moment
        let a: CGFloat = moment == nil ? 0 : fixedMomentTime.map { Motion.spring($0, response: 0.5, damping: 0.7) } ?? 1
        let r = layout.moment(from: layout.rect(expansion: e, wing: moment == nil ? wing : 0), a)
        let flare = layout.flare(e) + 4 * a, corner = layout.corner(e) + 16 * a
        ZStack(alignment: .topLeading) {
            NotchShape(flare: flare, corner: corner)
                .fill(.black)
                .shadow(color: .black.opacity(0.5 * max(e, min(1, a))), radius: 14, y: 6)
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX)
            if model.timer.isRunning || !model.timer.isIdle {
                ProgressTrace(rect: r, flare: flare, corner: corner, fraction: model.timer.progress(at: model.now))
                    .stroke(model.timer.phase == .focus ? Palette.accent : Palette.peach, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .opacity((model.timer.isRunning ? 1 : 0.5) * (model.showsWhileClosed ? 1 : e))
            }
            if let moment {
                Group {
                    if let fixed = fixedMomentTime {
                        MomentView(moment: moment, date: moment.startedAt.addingTimeInterval(fixed))
                    } else {
                        TimelineView(.animation) { MomentView(moment: moment, date: $0.date, calm: calm) }
                    }
                }
                .offset(x: layout.notchCenterX - MomentView.size.width / 2, y: layout.notch.height)
                .frame(width: layout.window.width, height: layout.window.height, alignment: .topLeading)
                .mask(alignment: .topLeading) {
                    NotchShape(flare: flare, corner: corner).frame(width: r.width, height: r.height).offset(x: r.minX)
                }
                .id(moment.id)          // one after another fades over instead of jumping
                .transition(.opacity)
            } else if e < 0.5, let peek = model.peek {
                Group {
                    if peek.key == "music" { musicWings(rect: r, wing: wing) } else { wings(peek, rect: r, wing: wing) }
                }
                .opacity(1 - e * 2)
            }
            if e > 0.5 {
                expanded
                    .frame(width: r.width - 2 * flare - 36, height: r.height - layout.notch.height - 14, alignment: .top)
                    .offset(x: r.minX + flare + 18, y: layout.notch.height + 4)
                    .opacity((e - 0.5) * 2)
            }
        }
        .frame(width: layout.window.width, height: layout.window.height, alignment: .topLeading)
        .animation(fixedExpansion == nil ? .spring(response: 0.38, dampingFraction: 0.78) : nil, value: model.isOpen)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: wingKey)
        .animation(calm ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.7), value: model.moment?.id)
        .modifier(FileDrop(model: model, enabled: fixedExpansion == nil))
        .environment(\.colorScheme, .dark)
    }

    private func wings(_ peek: Peek, rect r: CGRect, wing: CGFloat) -> some View {
        HStack(spacing: 0) {
            Image(systemName: peek.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(peekColor(peek))
                .frame(width: wing)
            Spacer(minLength: layout.notch.width)
            if let level = peek.level {
                SlimLevel(level: level).padding(.horizontal, 12).frame(width: wing)
            } else {
                Text(peek.text)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: wing)
            }
        }
        .frame(width: r.width - 2 * layout.flare(0), height: layout.notch.height)
        .offset(x: r.minX + layout.flare(0))
        .accessibilityElement(children: .combine)
    }

    /// While music plays: the cover on the left, a small level meter on the right.
    private func musicWings(rect r: CGRect, wing: CGFloat) -> some View {
        HStack(spacing: 0) {
            Group {
                if let art = model.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                } else {
                    model.artworkTint.overlay(Image(systemName: "music.note").font(.system(size: 9, weight: .bold)).foregroundStyle(.black.opacity(0.6)))
                }
            }
            .frame(width: 20, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .frame(width: wing)
            Spacer(minLength: layout.notch.width)
            LevelBars(playing: true, tint: model.artworkTint, animated: fixedExpansion == nil, height: 11, fps: 12)
                .frame(width: wing)
        }
        .frame(width: r.width - 2 * layout.flare(0), height: layout.notch.height)
        .offset(x: r.minX + layout.flare(0))
        .accessibilityElement()
        .accessibilityLabel(model.track.map { "Playing \($0.title) by \($0.artist)" } ?? "Playing")
    }

    private func peekColor(_ peek: Peek) -> Color {
        peek.priority == .alert ? Palette.accent : .white
    }

    // MARK: Open

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 2) {
                ForEach(model.tabs.shown, id: \.self) { tab in
                    Button { model.tab = tab } label: { Image(systemName: tab.symbol) }
                        .buttonStyle(IconTabStyle(selected: model.tab == tab))
                        .help(tab.rawValue)
                        .accessibilityLabel(tab.rawValue)
                }
                if model.tab != .player {
                    Text(model.tab.rawValue)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4))
                        .padding(.leading, 6)
                        .transition(.opacity)
                }
                Spacer()
                if let a = model.awake {
                    Image(systemName: "cup.and.saucer.fill").font(.caption).foregroundStyle(Palette.accent)
                        .help(a.label(at: model.now)).accessibilityLabel(a.label(at: model.now))
                }
                if let b = model.battery { BatteryBadge(reading: b) }
            }
            HStack(alignment: .top, spacing: 18) {
                Group { tabContent }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if model.tab != .player {
                    GlanceColumn(model: model).frame(width: 150)
                }
            }
        }
    }

    @ViewBuilder private var tabContent: some View {
            switch model.tab {
            case .player: PlayerPane(model: model, animated: fixedExpansion == nil)
            case .focus: FocusPane(model: model)
            case .shelf: ShelfPane(model: model, scrolls: fixedExpansion == nil)
            case .next: NextUpPane(model: model)
            case .notes: NotesPane(model: model, editable: fixedExpansion == nil)
            case .mirror: MirrorPane(model: model, live: fixedExpansion == nil)
            case .tools: ToolsPane(model: model)
            }
    }
}

/// Accepts files dropped anywhere on the notch. Left out of snapshots (ImageRenderer can't draw drop targets).
struct FileDrop: ViewModifier {
    @Bindable var model: BrimModel
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled, model.tabs.shows(.shelf) {
            content.onDrop(of: [.fileURL], isTargeted: $model.dropTargeted) { providers in
                // One drop is one message, however many files it holds, in the order they were dragged.
                let model = model, files = DroppedFiles(), group = DispatchGroup()
                for (i, p) in providers.enumerated() {
                    group.enter()
                    _ = p.loadObject(ofClass: URL.self) { url, _ in files.set(url, at: i); group.leave() }
                }
                group.notify(queue: .main) { MainActor.assumeIsolated { model.addToShelf(files.urls) } }
                return true
            }
        } else {
            content
        }
    }
}

/// Collects the files of one drop; each arrives on a queue of its own.
private final class DroppedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var found: [Int: URL] = [:]
    func set(_ url: URL?, at i: Int) { lock.withLock { found[i] = url } }
    var urls: [URL] { lock.withLock { found.sorted { $0.key < $1.key }.map(\.value) } }
}

/// The tab row: icons only, the selected one on a soft pill. Names show on hover and to VoiceOver.
struct IconTabStyle: ButtonStyle {
    var selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .frame(width: 30, height: 24)
            .background(selected ? .white.opacity(0.14) : .clear, in: .capsule)
            .foregroundStyle(selected ? .white : .white.opacity(0.45))
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.15), value: selected)
    }
}

struct TabStyle: ButtonStyle {
    var selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(selected ? .white.opacity(0.16) : .clear, in: .capsule)
            .foregroundStyle(selected ? .white : .white.opacity(0.55))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The timer's progress, drawn along the notch's lower edge from left to right.
struct ProgressTrace: Shape {
    var rect: CGRect, flare: CGFloat, corner: CGFloat, fraction: Double
    func path(in _: CGRect) -> Path {
        var p = Path()
        let inset = rect.insetBy(dx: 0, dy: 0)
        let pts = NotchOutline(rect: inset, flare: flare, corner: corner).trace(fraction)
        if pts.count > 1 { p.addLines(pts) }
        return p
    }
}

struct FocusPane: View {
    var model: BrimModel
    var body: some View {
        let t = model.timer, now = model.now
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                Circle().trim(from: 0, to: t.progress(at: now))
                    .stroke(t.phase == .focus ? Palette.accent : Palette.peach, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(FocusTimer.clock(t.remaining(at: now)))
                    .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
            }
            .frame(width: 100, height: 100)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(t.phase.title), \(FocusTimer.clock(t.remaining(at: now))) left")

            VStack(alignment: .leading, spacing: 10) {
                Text(t.phase.title).font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(i < t.completedFocus % 4 ? Palette.accent : .white.opacity(0.15)).frame(width: 8, height: 8)
                    }
                    Text(t.completedFocus == 1 ? "1 session done" : "\(t.completedFocus) sessions done").font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
                }
                HStack(spacing: 8) {
                    Button(t.isRunning ? "Pause" : (t.isIdle ? "Start" : "Resume"), systemImage: t.isRunning ? "pause.fill" : "play.fill") { model.toggleTimer() }
                        .buttonStyle(ProminentStyle())
                    Button("Skip", systemImage: "forward.end.fill") { model.skip() }.labelStyle(.iconOnly).help("Skip to the next phase")
                    Button("Reset", systemImage: "arrow.counterclockwise") { model.reset() }.labelStyle(.iconOnly).disabled(t.isIdle).help("Reset")
                }
                .controlSize(.regular)
            }
            Spacer(minLength: 0)
        }
    }
}

struct ShelfPane: View {
    var model: BrimModel
    var scrolls = true
    var body: some View {
        if model.shelf.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 30)).foregroundStyle(model.dropTargeted ? Palette.accent : .secondary)
                Text("Drop files on the notch to keep them here").font(.callout.weight(.medium))
                Text("Drag them out again into any app or folder.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.white.opacity(model.dropTargeted ? 0.5 : 0.18)))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                let tiles = HStack(spacing: 12) {
                    ForEach(scrolls ? model.shelf.items : Array(model.shelf.items.prefix(3))) { item in
                        ShelfTile(item: item, airDrop: { model.airDrop([item.path]) }, remove: { model.shelf.remove(item.path) })
                    }
                }
                if scrolls { ScrollView(.horizontal, showsIndicators: false) { tiles } } else { tiles.frame(maxWidth: .infinity, alignment: .leading).clipped() }
                HStack {
                    Text(model.shelf.summary).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { model.airDrop(model.shelf.items.map(\.path)) } label: {
                        Label("AirDrop", systemImage: "dot.radiowaves.up.forward")
                    }
                    .buttonStyle(.plain).font(.caption.weight(.semibold)).foregroundStyle(Palette.accent)
                    .help("Send everything on the shelf with AirDrop")
                    Button("Clear") { model.shelf.removeAll() }.buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.leading, 10)
                }
            }
        }
    }
}

struct ShelfTile: View {
    var item: Shelf.Item
    var airDrop: () -> Void
    var remove: () -> Void
    @State private var hovering = false
    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path)).resizable().frame(width: 52, height: 52)
            Text(item.name).font(.system(size: 10.5)).lineLimit(1).truncationMode(.middle).frame(width: 84)
        }
        .padding(6)
        .background(.white.opacity(hovering ? 0.1 : 0), in: .rect(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: remove) { Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.8)) }
                    .buttonStyle(.plain).accessibilityLabel("Remove \(item.name)")
            }
        }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: item.path)) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
            Button("AirDrop…", action: airDrop)
            Button("Copy Path") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.path, forType: .string) }
            Divider()
            Button("Remove from Shelf", action: remove)
        }
        .help(item.path)
    }
}


struct NextUpPane: View {
    var model: BrimModel
    var body: some View {
        switch model.calendarAccess {
        case .off:
            prompt("calendar", "See your next meetings here", "Brim reminds you 10, 5 and 1 minute before, with a Join button for video calls.") {
                Button("Turn On Calendar") { model.setCalendar(true) }.buttonStyle(ProminentStyle())
            }
        case .denied:
            prompt("calendar.badge.exclamationmark", "Brim can't read your calendar", "Allow it in System Settings → Privacy & Security → Calendars.") {
                Button("Open Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                }
            }
        case .granted:
            let list = model.upcoming
            if list.isEmpty {
                prompt("checkmark.seal", "Nothing else today", "Enjoy the quiet.") { EmptyView() }
            } else {
                VStack(spacing: 6) { ForEach(list) { EventRow(event: $0, now: model.now) } }
            }
        }
    }

    private func prompt(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 30)).foregroundStyle(.secondary).frame(width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                action().padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }
}

struct EventRow: View {
    var event: AgendaEvent
    var now: Date
    var body: some View {
        let live = event.start <= now
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: event.colorHex ?? "A196FF")).frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.callout.weight(.medium)).lineLimit(1)
                Text(event.start, format: .dateTime.hour().minute()).font(.caption).foregroundStyle(.secondary)
                + Text(" – ").font(.caption).foregroundStyle(.secondary)
                + Text(event.end, format: .dateTime.hour().minute()).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Agenda.relative(event, at: now)).font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(live ? Palette.accent : .secondary)
            if let url = event.joinURL {
                Button("Join") { NSWorkspace.shared.open(url) }
                    .buttonStyle(ProminentStyle(compact: true))
                    .accessibilityLabel("Join \(event.title)")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.white.opacity(live ? 0.09 : 0.04), in: .rect(cornerRadius: 10))
    }
}

struct NotesPane: View {
    @Bindable var model: BrimModel
    var editable = true
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if editable {
                    TextField("Jot something down…", text: $model.notes, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(5, reservesSpace: true)
                } else {
                    Text(model.notes).frame(maxWidth: .infinity, alignment: .leading).lineLimit(5)
                }
            }
            .font(.system(size: 13))
            .padding(10)
            .background(.white.opacity(0.07), in: .rect(cornerRadius: 10))
            HStack {
                Text("Saved as you type").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(model.notes, forType: .string) }
                    .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.secondary).disabled(model.notes.isEmpty)
                Button("Clear") { model.notes = "" }
                    .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.secondary).disabled(model.notes.isEmpty)
            }
        }
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0xA196FF
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

struct BatteryBadge: View {
    var reading: BatteryReading
    var body: some View {
        HStack(spacing: 5) {
            Text("\(reading.percent)%").monospacedDigit()
            Image(systemName: reading.symbol)
                .symbolRenderingMode(.palette)
                .foregroundStyle(reading.isLow ? .red : reading.pluggedIn ? Palette.accent : .white, .white.opacity(0.5))
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .help(reading.explanation)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(reading.percent) percent. \(reading.explanation)")
    }
}

/// A small mirror from the camera. The session only runs while this pane is on screen.
struct MirrorPane: View {
    var model: BrimModel
    var live = true
    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.06))
                switch (live, model.cameraAccess) {
                case (false, _):
                    LinearGradient(colors: [Color(red: 0.32, green: 0.36, blue: 0.48), Color(red: 0.62, green: 0.5, blue: 0.46)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "person.fill").font(.system(size: 64)).foregroundStyle(.white.opacity(0.35)).offset(y: 18)
                case (true, .granted):
                    CameraPreview(camera: model.camera).scaleEffect(x: -1, y: 1)
                case (true, .denied):
                    message("video.slash", "Camera access is off")
                case (true, .missing):
                    message("video.slash", "No camera found")
                case (true, .unknown):
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: 208, height: 117)
            .clipShape(.rect(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 6) {
                Text("Mirror").font(.title3.weight(.semibold))
                Text("Camera stops when the notch closes.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.cameraAccess == .denied {
                    Button("Open Camera Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                    }
                    .controlSize(.small).padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func message(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 6) { Image(systemName: symbol).font(.title2); Text(text).font(.caption) }.foregroundStyle(.secondary)
    }
}

/// Hosts the camera's one preview layer. Moving the layer between views never touches the session.
struct CameraPreview: NSViewRepresentable {
    let camera: Camera
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = camera.previewLayer
        layer.removeFromSuperlayer()
        layer.frame = view.bounds
        view.layer?.addSublayer(layer)
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        nsView.layer?.sublayers?.forEach { if $0 is AVCaptureVideoPreviewLayer { $0.removeFromSuperlayer() } }
    }
}

/// The right-hand column of the open notch: the date and week, what's playing, and how busy the Mac is.
struct GlanceColumn: View {
    var model: BrimModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WeekStrip(today: model.now)
            Group {
                // What belongs to a hidden tab isn't shown here either.
                let next = model.tab != .next && model.tabs.shows(.next) ? model.upcoming.first : nil
                if let track = model.track, model.tab != .player, model.tabs.shows(.player) {
                    VStack(alignment: .leading, spacing: 10) {
                        NowPlayingCard(model: model, track: track)
                        if let next {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: next.colorHex ?? "A196FF")).frame(width: 3, height: 22)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(next.title).font(.caption.weight(.medium)).lineLimit(1)
                                    Text(Agenda.relative(next, at: model.now)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(.rect)
                            .onTapGesture { model.go(to: .next) }
                        }
                    }
                } else if let next {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(next.title, systemImage: "calendar").font(.caption.weight(.medium)).lineLimit(1)
                        Text(Agenda.relative(next, at: model.now)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .onTapGesture { model.go(to: .next) }
                } else if model.tab == .player, model.tabs.shows(.next) {
                    Label("Nothing next", systemImage: "calendar").font(.caption).foregroundStyle(.tertiary)
                } else if model.tab != .player, model.tabs.shows(.player) {
                    Label("Nothing playing", systemImage: "music.note").font(.caption).foregroundStyle(.tertiary)
                        .onTapGesture { model.go(to: .player) }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

struct WeekStrip: View {
    var today: Date
    var body: some View {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        VStack(alignment: .leading, spacing: 4) {
        Text(today, format: .dateTime.month(.wide).year())
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = cal.isDate(day, inSameDayAs: today)
                VStack(spacing: 2) {
                    Text(day, format: .dateTime.weekday(.narrow)).font(.system(size: 9, weight: .medium)).foregroundStyle(.tertiary)
                    Text(day, format: .dateTime.day())
                        .font(.system(size: 11, weight: isToday ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(isToday ? .black : .secondary)
                        .frame(width: 20, height: 20)
                        .background(isToday ? Palette.accent : .clear, in: .circle)
                }
                .frame(maxWidth: .infinity)
            }
        }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(today, format: .dateTime.weekday(.wide).day().month(.wide)))
    }
}

/// One quiet line in the side column; the player tab has the controls.
struct NowPlayingCard: View {
    var model: BrimModel
    var track: Track
    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let art = model.artwork {
                    Image(nsImage: art).resizable().scaledToFill()
                } else {
                    model.artworkTint.overlay(Image(systemName: "music.note").font(.system(size: 10, weight: .bold)).foregroundStyle(.black.opacity(0.55)))
                }
            }
            .frame(width: 28, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(track.title).font(.caption.weight(.semibold)).lineLimit(1)
                Text(track.artist).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if track.isPlaying {
                LevelBars(playing: true, tint: model.artworkTint, animated: true, height: 10, fps: 12)
            }
        }
        .contentShape(.rect)
        .onTapGesture { model.go(to: .player) }
        .help("Open the player")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct LoadBar: View {
    var label: String
    var value: Double
    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary).fixedSize()
            GeometryReader { g in
                Capsule().fill(.white.opacity(0.1))
                Capsule().fill(value > 0.85 ? Palette.peach : Palette.accent.opacity(0.85)).frame(width: max(3, g.size.width * value))
            }
            .frame(height: 4)
            Text(value, format: .percent.precision(.fractionLength(0))).font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(Int(value * 100)) percent")
    }
}

struct ToolsPane: View {
    var model: BrimModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                awakeTile
                ToolTile(symbol: "eyedropper.halffull", title: "Pick Colour", detail: "Copies the hex") { model.pickColor() }
                ToolTile(symbol: "camera.viewfinder", title: "Screenshot", detail: "Area to clipboard") { model.screenshot() }
            }
            if model.swatches.swatches.isEmpty {
                Text("Picked colours appear here. Click one to copy its hex code.").font(.caption).foregroundStyle(.tertiary)
            } else {
                HStack(spacing: 8) {
                    ForEach(model.swatches.swatches, id: \.self) { sw in
                        Button { model.copy(sw.hex); model.post(Peek(key: "color", symbol: "doc.on.doc", text: "\(sw.hex) copied", duration: 2)) } label: {
                            Circle()
                                .fill(Color(red: Double(sw.r) / 255, green: Double(sw.g) / 255, blue: Double(sw.b) / 255))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(.white.opacity(0.15)))
                        }
                        .buttonStyle(.plain)
                        .help("\(sw.hex) · \(sw.rgb)")
                        .accessibilityLabel("Copy \(sw.hex)")
                        .contextMenu {
                            Button("Copy Hex") { model.copy(sw.hex) }
                            Button("Copy RGB") { model.copy(sw.rgb) }
                        }
                    }
                    Spacer()
                    Button("Clear") { model.swatches.clear() }.buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 18) {
                LoadBar(label: "CPU", value: model.cpu)
                LoadBar(label: "Memory", value: model.memory)
            }
            .padding(.bottom, 10)    // clear of the notch's rounded bottom edge
        }
    }

    private var awakeTile: some View {
        Menu {
            if model.awake != nil { Button("Allow Sleep") { model.stopAwake() }; Divider() }
            Button("30 Minutes") { model.startAwake(minutes: 30) }
            Button("1 Hour") { model.startAwake(minutes: 60) }
            Button("2 Hours") { model.startAwake(minutes: 120) }
            Button("Until I Turn It Off") { model.startAwake(minutes: nil) }
        } label: {
            ToolTileLabel(symbol: model.awake == nil ? "cup.and.saucer" : "cup.and.saucer.fill",
                          title: "Keep Awake", detail: model.awake?.label(at: model.now).replacingOccurrences(of: "Awake · ", with: "") ?? "Off",
                          active: model.awake != nil)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
    }
}

struct ToolTile: View {
    var symbol: String, title: String, detail: String
    var action: () -> Void
    var body: some View {
        Button(action: action) { ToolTileLabel(symbol: symbol, title: title, detail: detail, active: false) }.buttonStyle(.plain)
    }
}

struct ToolTileLabel: View {
    var symbol: String, title: String, detail: String, active: Bool
    @State private var hovering = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(active ? Palette.accent : .white)
                .frame(height: 22, alignment: .leading)    // same height for every icon, so the titles line up
            Text(title).font(.caption.weight(.semibold))
            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 104, height: 70, alignment: .topLeading)
        .padding(.leading, 10).padding(.top, 9)
        .frame(width: 112, height: 78, alignment: .topLeading)
        .background(.white.opacity(active ? 0.14 : hovering ? 0.11 : 0.07), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(active ? Palette.accent.opacity(0.6) : .clear))
        .onHover { hovering = $0 }
    }
}
