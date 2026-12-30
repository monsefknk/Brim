import AppKit
import BrimKit
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// The one surface everything in the notch rests on.
    func card(_ radius: CGFloat = 18, strength: Double = 0.07) -> some View {
        background(.white.opacity(strength), in: .rect(cornerRadius: radius, style: .continuous))
    }
}

/// The first tab: the few things worth a glance, and the apps you open most.
struct HomePane: View {
    var model: BrimModel
    /// Off in snapshots, where icons can't arrive later.
    var live = true

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                music
                DayCard(model: model).frame(width: 168)
                if let v = model.volume { VolumePillar(level: v) { model.setVolume($0) }.frame(width: 44) }
            }
            .frame(height: 100)
            apps
        }
    }

    private var music: some View {
        let track = model.track
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Group {
                    if let art = model.artwork, track != nil {
                        Image(nsImage: art).resizable().scaledToFill()
                    } else {
                        Color.white.opacity(0.08).overlay(Image(systemName: "music.note").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.4)))
                    }
                }
                .frame(width: 42, height: 42)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(track?.title ?? "Nothing playing").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(track?.artist ?? "Play something in \(model.playerSource == .automatic ? "Music or Spotify" : model.playerSource.label)")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .onTapGesture { model.go(to: .player) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            Spacer(minLength: 0)
            HStack(spacing: 22) {
                ControlButton(symbol: "backward.fill", size: 13, label: "Previous track") { model.control(.previous) }
                ControlButton(symbol: track?.isPlaying == true ? "pause.fill" : "play.fill", size: 17, label: track?.isPlaying == true ? "Pause" : "Play") { model.control(.playPause) }
                ControlButton(symbol: "forward.fill", size: 13, label: "Next track") { model.control(.next) }
            }
            .frame(maxWidth: .infinity)
            .opacity(track == nil ? 0.35 : 1)
            .disabled(track == nil)
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card()
    }

    private var apps: some View {
        HStack(spacing: 0) {
            ForEach(model.homeApps.paths, id: \.self) { path in
                AppIcon(path: path, live: live) { model.openApp(path) } menu: {
                    Button("Change…") { model.chooseApp(replacing: path) }
                    Button("Remove") { model.homeApps.remove(path) }
                    Divider()
                    Button("Edit Apps…") { SettingsWindow.shared.show(model: model, pane: .home) }
                }
                    .frame(maxWidth: .infinity)
            }
            if !model.homeApps.isFull {
                Button { model.chooseApp() } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                        .frame(width: 30, height: 30).card(9)
                }
                .buttonStyle(PressStyle())
                .frame(maxWidth: .infinity)
                .help("Add an app").accessibilityLabel("Add an app")
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 48)
        .card()
    }
}

private struct AppIcon<Menu: View>: View {
    var path: String
    var live: Bool
    var open: () -> Void
    @ViewBuilder var menu: () -> Menu
    @State private var picture: NSImage?
    @State private var hovering = false

    /// Safari in Applications is a link, and a link's icon has an arrow on it.
    private var file: String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
    private var name: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    var body: some View {
        Button(action: open) {
            Group {
                if let image = live ? picture ?? FilePictures.shared.known(file) : Snapshots.plain(NSWorkspace.shared.icon(forFile: file)) {
                    Image(nsImage: image).resizable().allowedDynamicRange(.standard).scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(width: 34, height: 34)
            .scaleEffect(hovering ? 1.12 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: hovering)
        .help(name).accessibilityLabel("Open \(name)")
        .contextMenu(menuItems: menu)
        .task(id: path) { if live { picture = await FilePictures.shared.picture(for: file) } }
    }
}

/// Today, and the next thing in it.
private struct DayCard: View {
    var model: BrimModel
    var body: some View {
        let next = model.tabs.shows(.next) ? model.upcoming.first : nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(model.now, format: .dateTime.day()).font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                VStack(alignment: .leading, spacing: 0) {
                    Text(model.now, format: .dateTime.weekday(.wide)).font(.system(size: 12, weight: .semibold))
                    Text(model.now, format: .dateTime.month(.wide)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
            }
            Spacer(minLength: 0)
            if let next {
                Text(next.title).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                Text(Agenda.relative(next, at: model.now)).font(.system(size: 10.5)).foregroundStyle(Palette.accent).lineLimit(1)
            } else if model.calendarAccess == .granted {
                Text("Nothing coming up").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card()
        .contentShape(.rect)
        .onTapGesture { model.go(to: .next) }
        .accessibilityElement(children: .combine)
    }
}

/// The Mac's volume. Drag up or down anywhere on it: it moves from where it is, so a stray click
/// can't send it to full.
struct VolumePillar: View {
    var level: Double
    var set: (Double) -> Void
    @State private var start: Double?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Rectangle().fill(.white.opacity(0.07))
                Rectangle().fill(Palette.accent).frame(height: g.size.height * level)
                Image(systemName: level < 0.005 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(level > 0.2 ? Palette.onAccent : .white.opacity(0.6))
                    .padding(.bottom, 9)
            }
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged {
                    let from = start ?? level
                    start = from
                    set(min(1, max(0, from - $0.translation.height / g.size.height)))
                }
                .onEnded { _ in start = nil })
        }
        .help("Volume")
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue("\(Int((level * 100).rounded())) percent")
        .accessibilityAdjustableAction { set(min(1, max(0, level + ($0 == .increment ? 0.0625 : -0.0625)))) }
    }
}

/// What was copied lately. Click to copy it again.
struct ClipboardPane: View {
    var model: BrimModel
    var live = true
    var body: some View {
        if !model.keepsClipboard {
            message("clipboard", "Keep what you copy?", "The last \(ClipHistory.capacity) texts, only until Brim quits. Passwords marked as private are left out.") {
                Button("Turn On") { model.keepsClipboard = true }.buttonStyle(TabStyle(selected: true)).padding(.top, 4)
            }
        } else if model.clips.texts.isEmpty {
            message("clipboard", "Nothing copied yet", model.clipboardBlocked ? "macOS isn't letting Brim read what you copy. Allow it in System Settings › Privacy & Security."
                    : "Copy some text and it shows up here.") {}
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Group {
                    if live {
                        ScrollView(.horizontal, showsIndicators: false) { LazyHStack(spacing: 10) { cards } }
                    } else {
                        HStack(spacing: 10) { cards }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 124)
                HStack {
                    Text("Click to copy again").foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    Button("Clear") { model.clips.clear() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .font(.system(size: 11, weight: .medium))
            }
        }
    }

    private var cards: some View {
        ForEach(model.clips.texts, id: \.self) { text in ClipCard(text: text, model: model) }
    }

    private func message(_ symbol: String, _ title: String, _ detail: String, @ViewBuilder _ more: () -> some View) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light)).foregroundStyle(.white.opacity(0.35))
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).multilineTextAlignment(.center)
            more()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ClipCard: View {
    var text: String
    var model: BrimModel
    @State private var hovering = false
    @State private var copied = false
    var body: some View {
        Button {
            model.copy(text)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
        } label: {
            Text(text.prefix(400).trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 11.5)).lineSpacing(1.5)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .opacity(copied ? 0.15 : 0.9)
                .overlay { if copied { Label("Copied", systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.accent) } }
                .padding(12)
                .frame(width: 131, height: 124)
                .card(16, strength: hovering ? 0.12 : 0.07)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.15), value: copied)
        .accessibilityLabel("Copy \(String(text.prefix(80)))")
        .contextMenu { Button("Remove") { model.clips.remove(text) } }
    }
}

/// Brim comes to the front for its windows. Once they're closed, the app that was there gets its place
/// back: otherwise the next ⌘Q, meant for that app, would quit Brim without anyone noticing.
@MainActor
enum Front {
    private static var before: NSRunningApplication?

    static func take() {
        if let app = NSWorkspace.shared.frontmostApplication, app != .current { before = app }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A window can take a moment to go, so this looks a few times. It waits for Brim's other windows.
    static func giveBack(tries: Int = 6) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard NSApp.isActive else { return }
            if NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) {
                if tries > 1 { giveBack(tries: tries - 1) }
                return
            }
            if let app = before, !app.isTerminated { app.activate() } else { NSApp.deactivate() }
            before = nil
        }
    }
}

extension BrimModel {
    /// The apps in the Dock, to start with something useful.
    static func dockApps() -> HomeApps {
        let list = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") ?? []
        return HomeApps(HomeApps.inDock(list).filter { FileManager.default.fileExists(atPath: $0) }.prefix(8).map { $0 })
    }

    func openApp(_ path: String) {
        guard defaults != nil else { return }
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
    }

    /// Asks for apps to add, or for one to take another's place.
    func chooseApp(replacing old: String? = nil) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = old == nil
        panel.prompt = old == nil ? "Add" : "Choose"
        Front.take()
        panel.begin { [weak self] answer in
            MainActor.assumeIsolated {
                Front.giveBack()
                guard answer == .OK else { return }
                if let old, let url = panel.url { self?.homeApps.replace(old, with: url.path) }
                else { panel.urls.forEach { self?.homeApps.add($0.path) } }
            }
        }
    }

    func setVolume(_ level: Double) {
        volume = level
        if defaults != nil { LevelWatcher.shared?.setVolume(level) }
    }

    /// Looks for something new on the clipboard. Only the count is read until it changes.
    func readClipboard(_ board: NSPasteboard) {
        guard board.changeCount != clipCount else { return }
        clipCount = board.changeCount
        guard ClipHistory.mayKeep(types: (board.types ?? []).map(\.rawValue)) else { return }
        if #available(macOS 15.4, *) {
            clipboardBlocked = board.accessBehavior == .alwaysDeny
            if clipboardBlocked { return }
        }
        if let text = board.string(forType: .string) { clips.add(text) }
    }
}
