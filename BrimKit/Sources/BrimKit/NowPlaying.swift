import Foundation

/// What Music or Spotify is playing, as read over AppleScript (the public way to ask them).
public struct Track: Equatable, Sendable {
    public enum Player: String, Sendable { case music = "Music", spotify = "Spotify"
        public var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
    }
    public var player: Player
    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public var position: Double      // seconds
    public var duration: Double      // seconds

    public init(player: Player, title: String, artist: String, isPlaying: Bool, position: Double, duration: Double) {
        self.player = player; self.title = title; self.artist = artist; self.isPlaying = isPlaying; self.position = position; self.duration = duration
    }

    public var progress: Double { duration > 0 ? min(1, max(0, position / duration)) : 0 }
}

public enum NowPlayingParser {
    /// The script each player answers with one tab-separated line: title, artist, state, position, duration.
    public static func script(for p: Track.Player) -> String {
        """
        tell application "\(p.rawValue)"
            if player state is stopped then return ""
            set t to current track
            return (name of t) & tab & (artist of t) & tab & (player state as string) & tab & (player position as string) & tab & (duration of t as string)
        end tell
        """
    }

    /// Parses that line. Spotify reports duration in milliseconds, Music in seconds; numbers may use a
    /// decimal comma, because AppleScript formats them in the user's locale.
    public static func parse(_ line: String, player: Track.Player) -> Track? {
        let parts = line.components(separatedBy: "\t")
        guard parts.count == 5, !parts[0].isEmpty else { return nil }
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0 }
        var duration = number(parts[4])
        if player == .spotify { duration /= 1000 }
        return Track(player: player, title: parts[0], artist: parts[1], isPlaying: parts[2] == "playing",
                     position: number(parts[3]), duration: duration)
    }

    /// "1:05 / 3:42"
    public static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
