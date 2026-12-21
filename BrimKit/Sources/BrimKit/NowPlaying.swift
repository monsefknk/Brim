import Foundation

/// What's playing, as read over AppleScript: the public way to ask Music and Spotify, and the way to
/// run a line of JavaScript in a browser tab playing YouTube Music.
public struct Track: Equatable, Sendable {
    public enum Player: String, Sendable, CaseIterable {
        case music = "Music", spotify = "Spotify", youtubeMusic = "YouTube Music"
        /// The app to ask. YouTube Music lives in a browser, so it has none of its own.
        public var bundleID: String? {
            switch self {
            case .music: "com.apple.Music"
            case .spotify: "com.spotify.client"
            case .youtubeMusic: nil
            }
        }
        public var symbol: String {
            switch self {
            case .music: "music.note"
            case .spotify: "dot.radiowaves.left.and.right"
            case .youtubeMusic: "play.rectangle.fill"
            }
        }
    }
    public var player: Player
    /// Where it's playing, for a small label: "Apple Music", "Spotify", "YouTube Music · Chrome".
    public var sourceLabel: String {
        switch player {
        case .music: "Apple Music"
        case .spotify: "Spotify"
        case .youtubeMusic: browser.map { "YouTube Music · \($0.name)" } ?? "YouTube Music"
        }
    }
    /// The artist, and the album when there is one.
    public var byline: String {
        let album = album.trimmingCharacters(in: .whitespaces)
        return album.isEmpty || album == title ? artist : "\(artist) — \(album)"
    }
    public var title: String
    public var artist: String
    public var album: String
    public var isPlaying: Bool
    public var position: Double      // seconds
    public var duration: Double      // seconds
    /// A web address for the cover (Spotify, YouTube Music). Music hands over the image itself instead.
    public var artworkURL: String?
    /// The browser holding the YouTube Music tab, so controls go back to the same one.
    public var browser: Browser?

    public init(player: Player, title: String, artist: String, album: String = "", isPlaying: Bool,
                position: Double, duration: Double, artworkURL: String? = nil, browser: Browser? = nil) {
        self.player = player; self.title = title; self.artist = artist; self.album = album
        self.isPlaying = isPlaying; self.position = position; self.duration = duration
        self.artworkURL = artworkURL; self.browser = browser
    }

    public var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
    /// Identifies the song (not its position), so the cover is fetched once per song.
    public var songKey: String { "\(player.rawValue)|\(title)|\(artist)|\(album)" }
}

/// Where the player in the notch takes its music from.
public enum PlayerSource: String, CaseIterable, Sendable {
    case automatic, music, spotify, youtubeMusic

    public var label: String {
        switch self {
        case .automatic: "Automatic (Music or Spotify)"
        case .music: "Apple Music"
        case .spotify: "Spotify"
        case .youtubeMusic: "YouTube Music (in a browser)"
        }
    }

    /// The players to ask, best first. Automatic leaves browsers out: asking one to run
    /// JavaScript makes macOS show a permission prompt the person didn't ask for.
    public var players: [Track.Player] {
        switch self {
        case .automatic: [.spotify, .music]
        case .music: [.music]
        case .spotify: [.spotify]
        case .youtubeMusic: [.youtubeMusic]
        }
    }
}

/// How the cover is shown in the player.
public enum ArtworkStyle: String, CaseIterable, Sendable {
    case vinyl, cover
    public var label: String { self == .vinyl ? "Spinning Vinyl" : "Album Cover" }
}

/// Browsers that can run JavaScript sent over AppleScript (after the person allows it once in the
/// browser's Developer settings).
public struct Browser: Equatable, Sendable {
    public enum Dialect: Sendable { case chromium, safari }
    public let name: String
    public let bundleID: String
    public let dialect: Dialect

    public static let all: [Browser] = [
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome", dialect: .chromium),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser", dialect: .chromium),
        Browser(name: "Brave Browser", bundleID: "com.brave.Browser", dialect: .chromium),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac", dialect: .chromium),
        Browser(name: "Safari", bundleID: "com.apple.Safari", dialect: .safari),
    ]
}

public enum NowPlayingParser {
    /// The script Music or Spotify answers with one tab-separated line:
    /// title, artist, state, position, duration, album, artwork address.
    public static func script(for p: Track.Player) -> String {
        let art = p == .spotify ? "(artwork url of t)" : "\"\""
        return """
        tell application "\(p.rawValue)"
            if player state is stopped then return ""
            set t to current track
            return (name of t) & tab & (artist of t) & tab & (player state as string) & tab & (player position as string) & tab & (duration of t as string) & tab & (album of t) & tab & \(art)
        end tell
        """
    }

    /// Music hands over the cover as image data, not an address.
    public static let musicArtworkScript = """
    tell application "Music"
        if player state is stopped then return ""
        if (count of artworks of current track) is 0 then return ""
        return raw data of artwork 1 of current track
    end tell
    """

    /// Reads the YouTube Music page: the browser's Media Session (what the page tells macOS is playing)
    /// and the <video> element for the clock. Same line format as the players.
    public static let youtubeMusicJS = """
    (()=>{const m=navigator.mediaSession&&navigator.mediaSession.metadata;const v=document.querySelector('video');\
    if(!m||!m.title)return '';const a=m.artwork&&m.artwork.length?m.artwork[m.artwork.length-1].src:'';\
    const c=s=>String(s||'').replace(/[\\t\\n]/g,' ');\
    return [c(m.title),c(m.artist),v&&!v.paused?'playing':'paused',v?v.currentTime:0,v&&isFinite(v.duration)?v.duration:0,c(m.album),a].join('\\t')})()
    """

    /// The page's own buttons, so YouTube Music's queue and history behave as if clicked.
    public static func youtubeMusicJS(command: PlayerCommand) -> String {
        switch command {
        case .playPause: "(()=>{const v=document.querySelector('video');if(v){v.paused?v.play():v.pause()}})()"
        case .next: "document.querySelector('.next-button')?.click()"
        case .previous: "document.querySelector('.previous-button')?.click()"
        case .seek(let s): "(()=>{const v=document.querySelector('video');if(v)v.currentTime=\(s)})()"
        }
    }

    /// Wraps a line of JavaScript in AppleScript that runs it in the first YouTube Music tab.
    public static func browserScript(_ browser: Browser, javaScript js: String) -> String {
        let escaped = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let run = browser.dialect == .safari ? "do JavaScript \"\(escaped)\" in t" : "execute t javascript \"\(escaped)\""
        return """
        tell application "\(browser.name)"
            repeat with w in windows
                repeat with t in tabs of w
                    if (URL of t) contains "music.youtube.com" then return \(run)
                end repeat
            end repeat
        end tell
        return ""
        """
    }

    /// AppleScript for a command to Music or Spotify.
    public static func appleScript(_ command: PlayerCommand, player: Track.Player) -> String {
        let verb: String
        switch command {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        case .seek(let s): verb = "set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), s))"
        }
        return "tell application \"\(player.rawValue)\" to \(verb)"
    }

    /// Parses that line. Spotify reports duration in milliseconds, the others in seconds; numbers may use
    /// a decimal comma, because AppleScript formats them in the user's locale. The album and artwork
    /// fields are optional, so older five-field lines still parse.
    public static func parse(_ line: String, player: Track.Player, browser: Browser? = nil) -> Track? {
        let parts = line.components(separatedBy: "\t")
        guard (5...7).contains(parts.count), !parts[0].isEmpty else { return nil }
        func number(_ s: String) -> Double {
            let n = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
            return n.isFinite ? n : 0
        }
        var duration = number(parts[4])
        if player == .spotify { duration /= 1000 }
        let album = parts.count > 5 ? parts[5] : ""
        let art = parts.count > 6 && !parts[6].isEmpty && parts[6] != "missing value" ? parts[6] : nil
        return Track(player: player, title: parts[0], artist: parts[1], album: album, isPlaying: parts[2] == "playing",
                     position: number(parts[3]), duration: duration, artworkURL: art, browser: browser)
    }

    /// "1:05 / 3:42"
    public static func time(_ seconds: Double) -> String {
        let s = Int(max(0, seconds).rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

public enum PlayerCommand: Equatable, Sendable {
    case playPause, next, previous, seek(Double)
}

/// The vinyl's angle. It turns at 33⅓ rpm while music plays and holds still, without jumping, when it
/// pauses: the angle reached so far is banked whenever the record stops.
public struct SpinClock: Equatable, Sendable {
    public static let degreesPerSecond = 360.0 * (100.0 / 3.0) / 60.0   // 33⅓ rpm = 200°/s
    public private(set) var banked = 0.0
    public private(set) var since: Date?

    public init() {}

    public mutating func set(playing: Bool, at date: Date) {
        if playing, since == nil { since = date }
        if !playing, let s = since {
            banked = (banked + date.timeIntervalSince(s) * Self.degreesPerSecond).truncatingRemainder(dividingBy: 360)
            since = nil
        }
    }

    public func angle(at date: Date) -> Double {
        guard let s = since else { return banked }
        return (banked + date.timeIntervalSince(s) * Self.degreesPerSecond).truncatingRemainder(dividingBy: 360)
    }
}

/// Covers for songs the player can't hand over (Apple Music streams have no artwork over AppleScript):
/// a lookup in Apple's public iTunes Search catalogue by artist and title.
public enum CatalogArtwork {
    public static func searchURL(for track: Track) -> URL? {
        let term = [track.artist, track.title].filter { !$0.isEmpty }.joined(separator: " ")
        guard !term.isEmpty else { return nil }
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        return c.url
    }

    /// Picks the best match from the search answer and asks for a 600-pixel cover instead of 100.
    public static func artworkURL(fromSearchResponse data: Data, for track: Track) -> URL? {
        struct Response: Decodable { let results: [Item] }
        struct Item: Decodable { let trackName: String?; let artistName: String?; let artworkUrl100: String? }
        guard let items = try? JSONDecoder().decode(Response.self, from: data).results, !items.isEmpty else { return nil }
        func norm(_ s: String?) -> String { (s ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let exact = items.first { norm($0.trackName) == norm(track.title) && norm($0.artistName) == norm(track.artist) }
        let sameTitle = items.first { norm($0.trackName) == norm(track.title) }
        guard let art = (exact ?? sameTitle ?? items[0]).artworkUrl100 else { return nil }
        return URL(string: art.replacingOccurrences(of: "100x100bb", with: "600x600bb"))
    }
}

public enum TrackContinuity {
    /// What to show when a player that's still open reports nothing (Music can call a paused stream
    /// "stopped"): the last song, paused where it was. Once the player quits, nothing.
    public static func resolve(found: Track?, previous: Track?, playerStillOpen: Bool, positionNow: Double) -> Track? {
        if let found { return found }
        guard var last = previous, playerStillOpen else { return nil }
        last.isPlaying = false
        last.position = positionNow
        return last
    }
}
