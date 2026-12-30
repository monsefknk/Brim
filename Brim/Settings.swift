import AppKit
import BrimKit
import SwiftUI

/// Brim's colours: the accent (chosen in Settings) for focus and anything you can act on, peach for
/// breaks and warnings.
@MainActor
enum Palette {
    static var accent: Color { Theme.shared.accent }
    /// Text on top of the accent.
    static var onAccent: Color { Theme.shared.swatch.prefersDarkText ? Color(white: 0.08) : .white }
    static let peach = Color(red: 1.0, green: 0.702, blue: 0.541)      // #FFB38A
}

/// The accent in use. Views read it through `Palette`, so they redraw when it changes.
@MainActor @Observable
final class Theme {
    static let shared = Theme()
    /// Lavender until a choice is loaded, which is also what the README's pictures use.
    private(set) var swatch = Accent.presets[0].swatch
    @ObservationIgnored private var choice: Accent?
    var accent: Color { Color(swatch) }

    private init() {
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if let choice = Theme.shared.choice { Theme.shared.use(choice) } }
        }
    }

    func use(_ accent: Accent) {
        choice = accent
        let wanted: Swatch = switch accent {
        case .system: Self.macOS
        case .custom(let s): s
        }
        if swatch != wanted.visibleOnBlack { swatch = wanted.visibleOnBlack }
    }

    /// The accent colour set in System Settings › Appearance.
    static var macOS: Swatch { Swatch(.controlAccentColor) ?? Accent.presets[0].swatch }
}

extension Swatch {
    init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
    }
}

extension Color {
    init(_ s: Swatch) { self.init(red: Double(s.r) / 255, green: Double(s.g) / 255, blue: Double(s.b) / 255) }
}

/// The menu bar glyph: the logo as an outline, drawn as a template so it follows the menu bar's colour.
enum MenuGlyph {
    static let image: NSImage = {
        let img = NSImage(size: NSSize(width: 20, height: 15), flipped: false) { _ in
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: 17, height: 12), xRadius: 3.5, yRadius: 3.5)
            screen.lineWidth = 1.5
            NSColor.black.setStroke(); screen.stroke()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 9.5, width: 7, height: 4), xRadius: 1.6, yRadius: 1.6).fill()
            NSRect(x: 6.5, y: 12, width: 7, height: 1.5).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Brim"
        return img
    }()
}

/// A plain window for settings, opened from the menu bar. Brim has no Dock icon, so it brings
/// itself forward when the window opens.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(model: BrimModel, pane: SettingsView.Pane? = nil) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Brim Settings"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(model: model))
            w.center()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { Front.giveBack() }
            }
            window = w
        }
        if let pane { window?.contentViewController = NSHostingController(rootView: SettingsView(model: model, pane: pane)) }
        Front.take()
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    enum Pane: String, CaseIterable {
        case general = "General", home = "Home", tabs = "Tabs", animations = "Animations", music = "Music", focus = "Focus", about = "About"
        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .home: "house"
            case .tabs: "rectangle.grid.1x2"
            case .animations: "sparkles"
            case .music: "music.note"
            case .focus: "timer"
            case .about: "info.circle"
            }
        }
        var subtitle: String {
            switch self {
            case .general: "Starting up, colour, calendar and shortcuts"
            case .home: "The apps on it, and when it opens"
            case .tabs: "What the open notch has in it"
            case .animations: "What drops out of the notch, and when"
            case .music: "Your player, its artwork and lyrics"
            case .focus: "Sessions and breaks"
            case .about: "This version, and updates"
            }
        }
    }
    @Bindable var model: BrimModel
    @State var pane: Pane = .general
    @State private var askingForDock = false

    var body: some View {
        VStack(spacing: 0) {
            parts
            Divider()
            title(pane)
            content(pane).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .tint(Palette.accent)
    }

    static let size = CGSize(width: 560, height: 580)

    /// Drawn here because macOS folds a TabView's tabs into a menu when it finds the window too narrow.
    private var parts: some View {
        HStack(spacing: 4) {
            ForEach(Pane.allCases, id: \.self) { p in
                Button { pane = p } label: {
                    VStack(spacing: 4) {
                        Image(systemName: p.symbol).font(.system(size: 17)).frame(height: 20)
                        Text(p.rawValue).font(.system(size: 11, weight: pane == p ? .semibold : .regular))
                    }
                    .foregroundStyle(pane == p ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.secondary))
                    .frame(width: 74, height: 50)
                    .background(.primary.opacity(pane == p ? 0.08 : 0), in: .rect(cornerRadius: 9, style: .continuous))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(pane == p ? .isSelected : [])
            }
        }
        .padding(.top, 6).padding(.bottom, 8)
    }

    /// Stays at the top while what's below it scrolls.
    private func title(_ p: Pane) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.onAccent)
                .frame(width: 36, height: 36)
                .background(Palette.accent.gradient, in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(p.rawValue).font(.system(size: 20, weight: .bold))
                Text(p.subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func content(_ p: Pane) -> some View {
        switch p {
        case .general: general
        case .home: home
        case .tabs: tabs
        case .animations: animations
        case .music: music
        case .focus: focus
        case .about: about
        }
    }

    // MARK: Home

    private var home: some View {
        Form {
            Section {
                Toggle("Always open on Home", isOn: $model.openToHome)
            } footer: {
                if !model.tabs.shows(.home) { Text("Home is hidden: switch it on under Tabs.").foregroundStyle(.secondary) }
            }
            .disabled(!model.tabs.shows(.home))
            Section {
                ForEach(model.homeApps.paths, id: \.self) { HomeAppRow(path: $0, model: model) }
                HStack {
                    Button("Add App…") { model.chooseApp() }.disabled(model.homeApps.isFull)
                    Spacer()
                    Button("Use the Dock's Apps") { askingForDock = true }
                        .confirmationDialog("Replace these apps with the first ones in your Dock?", isPresented: $askingForDock) {
                            Button("Replace") { model.homeApps = BrimModel.dockApps() }
                        }
                }
            } header: {
                Text("Apps")
            } footer: {
                Text("Up to \(HomeApps.capacity), from left to right. You can also right-click an app in the notch.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Tabs

    private var tabs: some View {
        Form {
            Section {
                ForEach(model.tabs.all, id: \.self) { tab in
                    Toggle(isOn: Binding(get: { model.tabs.shows(tab) }, set: { model.setTab(tab, shown: $0) })) {
                        HStack(spacing: 12) {
                            Image(systemName: tab.symbol).font(.system(size: 15)).frame(width: 22)
                                .foregroundStyle(model.tabs.shows(tab) ? Palette.accent : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tab.rawValue)
                                Text(tab.purpose).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!model.tabs.canHide(tab))
                }
            } footer: {
                Text(model.tabs.shown.count == 1 ? "The last tab stays: the notch needs one."
                     : model.tabs.shows(.shelf) ? "Switched off, a tab leaves the notch. What's in it is kept."
                     : "Without the Shelf, the notch doesn't take files you drag to it. What was on it is kept.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: General

    private var general: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $model.opensAtLogin)
                Toggle("Trackpad feedback when the notch opens", isOn: $model.haptics)
            }
            Section {
                Toggle("Keep a clipboard history", isOn: $model.keepsClipboard)
            } footer: {
                Text("The last \(ClipHistory.capacity) texts you copy, kept until Brim quits. macOS may ask whether Brim can read them.").foregroundStyle(.secondary)
            }
            Section {
                AccentRow(accent: $model.accent)
            } footer: {
                Text("For the timer, today's date, buttons and the animations.").foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show things beside the closed notch", isOn: $model.showsWhileClosed.animation())
                if model.showsWhileClosed {
                    Toggle("What's playing", isOn: $model.musicInNotch)
                    Toggle("Slim bar for volume and brightness", isOn: $model.levelBars)
                }
            } footer: {
                Text(model.showsWhileClosed ? "Also the running timer, meeting reminders and short messages."
                     : "The notch stays empty until you move the pointer to it. Only the animations drop it open by themselves.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show my calendar", isOn: Binding(get: { model.calendarAccess == .granted }, set: { model.setCalendar($0) }))
            } header: {
                Text("Calendar")
            } footer: {
                Text("Next up and meeting reminders. macOS asks for access the first time.")
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Open or close the notch") { Text("⌃ ⌥ B").monospaced().foregroundStyle(.secondary) }
                LabeledContent("Once it's open") { Text("← → tabs, Space plays, Esc closes").foregroundStyle(.secondary) }
                LabeledContent("Close it") { Text("Swipe up with two fingers").foregroundStyle(.secondary) }
            } header: {
                Text("Shortcuts")
            }
            Section {
                LabeledContent("Files on the shelf") {
                    HStack {
                        Text("\(model.shelf.items.count)").foregroundStyle(.secondary)
                        Button("Clear") { model.shelf.removeAll() }.disabled(model.shelf.items.isEmpty)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Animations

    private var animations: some View {
        Form {
            Section {
                ForEach(MomentKind.allCases, id: \.self) { kind in
                    AnimationRow(title: kind.title, note: note(for: kind),
                                 isOn: Binding(get: { model.animates(kind) }, set: { model.setAnimates(kind, $0) })) { model.preview(kind) }
                }
            } footer: {
                Text("The notch drops open for a few seconds, then it's empty again.").foregroundStyle(.secondary)
            }
            if model.downloadsBlocked {
                Section {
                    LabeledContent("macOS isn't letting Brim see Downloads") {
                        Button("Open Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                        }
                    }
                } footer: {
                    Text("Allow Brim under Files and Folders, then switch the animation off and on.").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func note(for kind: MomentKind) -> String? {
        switch kind {
        case .meeting where model.calendarAccess != .granted: "Needs your calendar: turn it on in General"
        case .airDrop, .download:
            if !model.animates(kind) { "Needs your Downloads folder: macOS asks the first time" }
            else if kind == .airDrop { "Files you receive, and ones you send from the notch" }
            else { nil }
        default: nil
        }
    }

    // MARK: Music

    private var music: some View {
        Form {
            Section {
                Picker("Source", selection: $model.playerSource) {
                    ForEach(PlayerSource.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } footer: {
                if model.playerSource == .youtubeMusic {
                    Text("Play music on music.youtube.com in Chrome, Safari, Arc, Brave or Edge. Turn on “Allow JavaScript from Apple Events” once: in Chrome under View › Developer, in Safari under Develop.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Brim only talks to a player that's already open, and never starts one.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Artwork") {
                HStack(spacing: 14) {
                    ForEach(ArtworkStyle.allCases, id: \.self) { style in
                        ArtworkChoice(style: style, selected: model.artworkStyle == style) { model.artworkStyle = style }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            Section {
                Toggle("Show lyrics", isOn: $model.showLyrics)
            } footer: {
                Text("Timed lyrics from lrclib.net, a free lyrics database. Brim sends it the song's title, artist, album and length.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Look up missing covers", isOn: $model.coverLookup)
            } footer: {
                Text("When a player has no cover to give (Apple Music streams), Brim sends the song's title and artist to Apple's iTunes catalogue.")
                    .foregroundStyle(.secondary)
            }
            Section {
            } footer: {
                Text(model.tabs.shows(.player) ? "Turn off to reopen on the last tab you used." : "The Music tab is switched off under Tabs.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Focus

    private var focus: some View {
        Form {
            Section {
                Picker("Session length", selection: $model.focusMinutes) {
                    ForEach([15, 25, 45, 50], id: \.self) { Text("\($0) minutes").tag($0) }
                }
                LabeledContent("Breaks") { Text("5 minutes, 15 after every fourth session").foregroundStyle(.secondary) }
                Toggle("Start breaks by themselves", isOn: $model.startsBreaks)
            } footer: {
                Text("While a session runs, a thin line traces the notch's edge.").foregroundStyle(.secondary)
            }
            Section {
                Button(model.timer.isRunning ? "Pause Focus" : "Start Focus") { model.toggleTimer() }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: About

    private var about: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("Brim").font(.title2.weight(.semibold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                .foregroundStyle(.secondary)
            Text("Your MacBook's notch, put to work.").foregroundStyle(.secondary)
            Group {
                if let update = model.update {
                    Button(update.zipURL == nil ? "Get \(update.version.description) on GitHub" : "Update to \(update.version.description)") { model.installUpdate() }.buttonStyle(ProminentStyle())
                    Link("What's new", destination: update.pageURL).font(.callout)
                } else {
                    Button("Check for Updates") { model.checkForUpdates(manual: true) }
                }
                if let status = model.updateStatus { Text(status).font(.callout).foregroundStyle(.secondary) }
            }
            .padding(.top, 8)
            Toggle("Check for updates once a day", isOn: $model.checksForUpdates).toggleStyle(.checkbox)
            HStack(spacing: 16) {
                Link("Source", destination: URL(string: "https://github.com/monsefknk/Brim")!)
                Link("Privacy", destination: URL(string: "https://github.com/monsefknk/Brim/blob/main/PRIVACY.md")!)
                Link("Licence", destination: URL(string: "https://github.com/monsefknk/Brim/blob/main/LICENSE")!)
                Link("Notices", destination: URL(string: "https://github.com/monsefknk/Brim/blob/main/NOTICE.md")!)
                Button("Show Welcome") { WelcomeWindow.shared.show(model: model) }.buttonStyle(.link)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension MomentKind {
    var title: String {
        switch self {
        case .headphones: "AirPods and headphones connecting"
        case .charger: "Charger plugged in or out"
        case .lowBattery: "Battery low"
        case .fullBattery: "Battery charged"
        case .timer: "Timer finished"
        case .meeting: "Meeting about to start"
        case .drive: "Drive or card plugged in"
        case .airDrop: "AirDrop"
        case .download: "Download finished"
        case .unlock: "Unlocking your Mac"
        }
    }
}

/// A switch for one animation, with a button to see it.
private struct AnimationRow: View {
    var title: String
    var note: String?
    @Binding var isOn: Bool
    var play: () -> Void
    var body: some View {
        LabeledContent {
            HStack(spacing: 12) {
                Button("Play", action: play).controlSize(.small).accessibilityLabel("Play: \(title)")
                Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
            }
        } label: {
            Text(title)
            if let note { Text(note) }
        }
    }
}

/// The colour choice: macOS's own, a few that look good on black, or any other.
private struct AccentRow: View {
    @Binding var accent: Accent

    var body: some View {
        LabeledContent {
            HStack(spacing: 9) {
                dot(.system, Color(Theme.macOS), symbol: "laptopcomputer")
                Divider().frame(height: 18)
                ForEach(Accent.presets) { p in dot(.custom(p.swatch), Color(p.swatch)) }
                ColorPicker("Any other colour", selection: Binding(
                    get: { Palette.accent },
                    set: { if let s = Swatch(NSColor($0)) { accent = .custom(s) } }
                ), supportsOpacity: false)
                .labelsHidden()
                .help("Any other colour")
            }
        } label: {
            Text("Colour")
            Text(accent.name)
        }
    }

    private func dot(_ choice: Accent, _ color: Color, symbol: String? = nil) -> some View {
        let selected = accent == choice
        return Button { accent = choice } label: {
            Circle().fill(color)
                .overlay { if let symbol { Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(.white) } }
                .frame(width: 19, height: 19)
                .overlay(Circle().strokeBorder(.primary.opacity(0.15)))
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .help(choice.name)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A preview card for each artwork style.
private struct ArtworkChoice: View {
    var style: ArtworkStyle
    var selected: Bool
    var choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                Group {
                    switch style {
                    case .vinyl: VinylView(image: Snapshots.demoCover(), tint: Palette.peach, isPlaying: true, animated: false)
                    case .cover: CoverView(image: Snapshots.demoCover(), tint: Palette.peach, isPlaying: true)
                    }
                }
                .frame(width: 74, height: 74)
                .padding(10)
                .frame(width: 150, height: 104)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Palette.accent : .clear, lineWidth: 2.5))
                Text(style.label).font(.callout.weight(selected ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The one filled button style: the accent, with dark or white text, whichever reads better on it.
struct ProminentStyle: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 4 : 7)
            .background(Palette.accent.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// One app of the row on Home: move it, put another in its place, or take it out.
private struct HomeAppRow: View {
    var path: String
    var model: BrimModel

    var body: some View {
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path))
                .resizable().allowedDynamicRange(.standard).frame(width: 26, height: 26)
            Text(name).lineLimit(1)
            Spacer(minLength: 0)
            step("chevron.up", -1, "Move \(name) left")
            step("chevron.down", 1, "Move \(name) right")
            Button("Change…") { model.chooseApp(replacing: path) }.accessibilityLabel("Change \(name)")
            Button { model.homeApps.remove(path) } label: { Image(systemName: "minus.circle").frame(width: 18, height: 18).contentShape(.rect) }
                .buttonStyle(.borderless).help("Remove \(name)").accessibilityLabel("Remove \(name)")
        }
    }

    private func step(_ symbol: String, _ by: Int, _ label: String) -> some View {
        Button { withAnimation { model.homeApps.move(path, by: by) } } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 18, height: 18).contentShape(.rect)
        }
        .buttonStyle(.borderless).disabled(!model.homeApps.canMove(path, by: by)).help(label).accessibilityLabel(label)
    }
}
