import AppKit
import BrimKit
import SwiftUI

/// Brim's colours: lavender for focus and anything you can act on, peach for breaks and warnings.
enum Palette {
    static let lavender = Color(red: 0.631, green: 0.588, blue: 1.0)   // #A196FF
    static let peach = Color(red: 1.0, green: 0.702, blue: 0.541)      // #FFB38A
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

    func show(model: BrimModel) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Brim Settings"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(model: model))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    enum Pane: Hashable { case general, music, focus, about }
    @Bindable var model: BrimModel
    @State var pane: Pane = .general

    var body: some View {
        TabView(selection: $pane) {
            general.tabItem { Label("General", systemImage: "gearshape") }.tag(Pane.general)
            music.tabItem { Label("Music", systemImage: "music.note") }.tag(Pane.music)
            focus.tabItem { Label("Focus", systemImage: "timer") }.tag(Pane.focus)
            about.tabItem { Label("About", systemImage: "info.circle") }.tag(Pane.about)
        }
        .frame(width: 520, height: 440)
        .tint(Palette.lavender)
    }

    // MARK: General

    private var general: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: $model.opensAtLogin)
                Toggle("Trackpad feedback when the notch opens", isOn: $model.haptics)
            }
            Section("Beside the closed notch") {
                Toggle("Battery percentage", isOn: $model.batteryInNotch)
                Toggle("What's playing", isOn: $model.musicInNotch)
                Toggle("Slim bar for volume and brightness", isOn: $model.levelBars)
                Toggle("Headphones connecting, with AirPods battery", isOn: $model.headphonePopups)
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
                    Text("Brim only talks to a player that's already open, and never starts one. When a player has no cover to give (Apple Music streams), Brim looks the song up in Apple's iTunes catalogue.")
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
                Text("Timed lyrics from lrclib.net, a free lyrics database. Brim sends it the song's title, artist and length.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Open the notch on the player", isOn: $model.openToPlayer)
            } footer: {
                Text("Turn off to reopen on the last tab you used.").foregroundStyle(.secondary)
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
            HStack(spacing: 16) {
                Link("Source on GitHub", destination: URL(string: "https://github.com/monsefknk/Brim")!)
                Button("Show Welcome") { WelcomeWindow.shared.show(model: model) }.buttonStyle(.link)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    .strokeBorder(selected ? Palette.lavender : .clear, lineWidth: 2.5))
                Text(style.label).font(.callout.weight(selected ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The one filled button style: lavender with dark text, which reads better than white on a light accent.
struct ProminentStyle: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(Color(white: 0.08))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 4 : 7)
            .background(Palette.lavender.opacity(configuration.isPressed ? 0.75 : 1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}
