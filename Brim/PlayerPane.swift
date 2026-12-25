import AppKit
import BrimKit
import SwiftUI

/// The notch's home screen: what's playing, with its cover as a spinning record or a still sleeve.
struct PlayerPane: View {
    var model: BrimModel
    /// Off in snapshots, where nothing may move.
    var animated = true

    var body: some View {
        if let track = model.track {
            player(track)
        } else {
            empty
        }
    }

    private func player(_ track: Track) -> some View {
        let tint = model.artworkTint
        return HStack(spacing: 24) {
            Group {
                switch model.artworkStyle {
                case .vinyl: VinylView(image: model.artwork, tint: tint, isPlaying: track.isPlaying, animated: animated)
                case .cover: CoverView(image: model.artwork, tint: tint, isPlaying: track.isPlaying)
                }
            }
            .frame(width: 124, height: 124)
            .contentShape(.rect)
            .onTapGesture { model.showPlayer() }
            .help(track.browser.map { "Playing in YouTube Music (\($0.name)). Click to open." } ?? "Playing in \(track.player.rawValue). Click to open.")

            VStack(alignment: .leading, spacing: 0) {
                Label(track.sourceLabel, systemImage: track.player.symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .textCase(.uppercase)
                    .kerning(0.6)
                    .foregroundStyle(tint).brightness(0.2)
                    .labelStyle(SourceLabelStyle())
                    .padding(.bottom, 5)
                Text(track.title)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Text(track.byline)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.top, 2)
                    .padding(.bottom, model.showLyrics && model.lyrics != nil ? 4 : 12)
                if model.showLyrics, let lyrics = model.lyrics {
                    LyricLine(lyrics: lyrics, model: model, tint: tint).padding(.bottom, 6)
                }
                Scrubber(position: model.trackPosition(at: model.now), duration: track.duration, tint: tint) { model.control(.seek($0)) }
                HStack(spacing: 26) {
                    ControlButton(symbol: "backward.fill", size: 15, label: "Previous track") { model.control(.previous) }
                    Button { model.control(.playPause) } label: {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.black)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 36, height: 36)
                            .background(.white, in: .circle)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(track.isPlaying ? "Pause" : "Play")
                    ControlButton(symbol: "forward.fill", size: 15, label: "Next track") { model.control(.next) }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.trailing, 6)
        .background(alignment: .leading) {
            // A faint wash of the cover's colour behind it.
            RadialGradient(colors: [tint.opacity(0.18), .clear], center: .center, startRadius: 10, endRadius: 110)
                .frame(width: 220, height: 220)
                .offset(x: -48)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.6), value: model.artworkTint)
    }

    private var empty: some View {
        let source = model.playerSource
        return VStack(spacing: 8) {
            Image(systemName: source == .youtubeMusic ? "play.rectangle" : "music.note.list")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text("Nothing playing").font(.system(size: 13, weight: .semibold))
            Text(model.playerHint ?? emptyHint(source))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(launchers(source), id: \.title) { l in
                    Button(l.title, action: l.open)
                        .buttonStyle(TabStyle(selected: true))
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func emptyHint(_ source: PlayerSource) -> String {
        switch source {
        case .automatic: "Play something in Music or Spotify. Pick another source in Settings."
        case .music: "Play something in Music."
        case .spotify: "Play something in Spotify."
        case .youtubeMusic: "Play something on music.youtube.com."
        }
    }

    private struct Launcher { var title: String; var open: () -> Void }

    private func launchers(_ source: PlayerSource) -> [Launcher] {
        func app(_ name: String, _ id: String) -> Launcher? {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return Launcher(title: "Open \(name)") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
        }
        let web = Launcher(title: "Open YouTube Music") { NSWorkspace.shared.open(URL(string: "https://music.youtube.com")!) }
        switch source {
        case .automatic: return [app("Music", "com.apple.Music"), app("Spotify", "com.spotify.client")].compactMap { $0 }
        case .music: return [app("Music", "com.apple.Music")].compactMap { $0 }
        case .spotify: return [app("Spotify", "com.spotify.client")].compactMap { $0 }
        case .youtubeMusic: return [web]
        }
    }
}

// MARK: Artwork

/// A record turning at 33⅓ rpm, the cover as its centre label, with a tonearm that lowers onto it
/// while music plays. The light on the vinyl stays put while the record turns, as it would.
struct VinylView: View {
    var image: NSImage?
    var tint: Color
    var isPlaying: Bool
    var animated: Bool
    @State private var spin = SpinClock()

    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            ZStack {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !(isPlaying && animated))) { ctx in
                    disc(d).rotationEffect(.degrees(spin.angle(at: ctx.date)))
                }
                // Reflections: fixed to the room, not the record.
                Circle()
                    .fill(AngularGradient(colors: [.clear, .white.opacity(0.13), .clear, .clear, .white.opacity(0.09), .clear, .clear],
                                          center: .center, angle: .degrees(20)))
                    .allowsHitTesting(false)
                tonearm(d)
            }
            .frame(width: d, height: d)
        }
        .onAppear { spin.set(playing: isPlaying, at: .now) }
        .onChange(of: isPlaying) { _, playing in spin.set(playing: playing, at: .now) }
        .accessibilityElement()
        .accessibilityLabel(isPlaying ? "Record spinning" : "Record stopped")
    }

    private func disc(_ d: CGFloat) -> some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(white: 0.13), Color(white: 0.04)], center: .center, startRadius: d * 0.2, endRadius: d * 0.5))
            // Grooves.
            ForEach(0..<10, id: \.self) { i in
                Circle()
                    .stroke(.white.opacity(i % 3 == 0 ? 0.07 : 0.035), lineWidth: 0.6)
                    .padding(d * 0.04 + CGFloat(i) * d * 0.027)
            }
            Circle().stroke(.black.opacity(0.6), lineWidth: 1)
            // The label: the cover, or the cover's colour.
            Group {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    ZStack {
                        tint
                        Image(systemName: "music.note").font(.system(size: d * 0.14, weight: .semibold)).foregroundStyle(.black.opacity(0.55))
                    }
                }
            }
            .frame(width: d * 0.44, height: d * 0.44)
            .clipShape(.circle)
            .overlay(Circle().stroke(.black.opacity(0.35), lineWidth: 1))
            // Spindle.
            Circle().fill(Color(white: 0.75)).frame(width: d * 0.045)
            Circle().fill(.black).frame(width: d * 0.02)
        }
        .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
    }

    private func tonearm(_ d: CGFloat) -> some View {
        // Pivot at the top-right corner; the arm swings in over the record while it plays.
        ZStack(alignment: .top) {
            Capsule().fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.55)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 3, height: d * 0.56)
            RoundedRectangle(cornerRadius: 1.5).fill(Color(white: 0.7))
                .frame(width: 7, height: 11)
                .offset(y: d * 0.56 - 4)
            Circle().fill(Color(white: 0.3)).overlay(Circle().stroke(Color(white: 0.7), lineWidth: 1))
                .frame(width: 11, height: 11)
                .offset(y: -5)
        }
        .rotationEffect(.degrees(isPlaying ? 28 : 6), anchor: .top)
        .animation(.spring(response: 0.7, dampingFraction: 0.75), value: isPlaying)
        .position(x: d * 0.95, y: d * 0.06 + d * 0.28)
        .frame(width: d, height: d)
        .allowsHitTesting(false)
    }
}

/// The plain sleeve: the cover, a little smaller while paused.
struct CoverView: View {
    var image: NSImage?
    var tint: Color
    var isPlaying: Bool

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [tint, tint.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note").font(.system(size: 34, weight: .semibold)).foregroundStyle(.black.opacity(0.5))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 0.5))
        .shadow(color: tint.opacity(isPlaying ? 0.55 : 0.2), radius: isPlaying ? 16 : 6)
        .scaleEffect(isPlaying ? 1 : 0.9)
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: isPlaying)
        .accessibilityLabel("Album cover")
    }
}

// MARK: Controls

/// A small level meter that dances while music plays (a decoration: it doesn't hear the audio).
struct LevelBars: View {
    var playing: Bool
    var tint: Color
    var animated: Bool
    var height: CGFloat = 13
    var fps: Double = 24

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !(playing && animated))) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<5, id: \.self) { i in
                    let wave = abs(sin(t * (2.3 + Double(i) * 0.9) + Double(i) * 1.7)) * 0.7 + abs(sin(t * 5.1 + Double(i))) * 0.3
                    Capsule().fill(tint)
                        .frame(width: 2.5, height: playing ? 3 + (height - 3) * wave : 3)
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// The progress line. Drag (or click) to jump; it thickens under the pointer.
struct Scrubber: View {
    var position: Double
    var duration: Double
    var tint: Color
    var seek: (Double) -> Void
    @State private var dragging: Double?
    @State private var hovering = false

    var body: some View {
        let shown = dragging ?? position
        let fraction = duration > 0 ? min(1, max(0, shown / duration)) : 0
        VStack(spacing: 3) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    Capsule().fill(LinearGradient(colors: [tint.opacity(0.8), .white], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, g.size.width * fraction))
                }
                .frame(height: hovering || dragging != nil ? 6 : 4)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        guard duration > 0 else { return }
                        dragging = min(1, max(0, v.location.x / g.size.width)) * duration
                    }
                    .onEnded { _ in
                        if let d = dragging { seek(d) }
                        dragging = nil
                    })
            }
            .frame(height: 12)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
            HStack {
                Text(NowPlayingParser.time(shown))
                Spacer()
                Text(duration > 0 ? "-" + NowPlayingParser.time(duration - shown) : "Live")
            }
            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.45))
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(NowPlayingParser.time(shown)) of \(NowPlayingParser.time(duration))")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 10.0 : -10.0
            seek(min(duration, max(0, position + step)))
        }
    }
}

struct ControlButton: View {
    var symbol: String
    var size: CGFloat
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 30, height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A small icon and label close together, for the "where it's playing" line.
struct SourceLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.font(.system(size: 8.5, weight: .bold)); configuration.title }
    }
}

/// The line being sung now, under the artist. Redraws twice a second only while the song plays.
struct LyricLine: View {
    var lyrics: Lyrics
    var model: BrimModel
    var tint: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let line = lyrics.line(at: model.trackPosition(at: model.track?.isPlaying == true ? ctx.date : model.now)) ?? "♪"
            Text(line)
                .font(.system(size: 12, weight: .medium))
                .italic()
                .foregroundStyle(tint).brightness(0.25)
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.25), value: line)
                .accessibilityLabel("Lyrics: \(line)")
        }
    }
}
