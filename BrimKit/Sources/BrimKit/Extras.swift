import Foundation

/// Timed lyrics in the common LRC form: "[01:02.50] a line". Only lines with a time are kept.
public struct Lyrics: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public var time: Double; public var text: String
        public init(time: Double, text: String) { self.time = time; self.text = text }
    }
    public var lines: [Line]

    public init(lines: [Line]) { self.lines = lines }

    public init?(lrc: String) {
        var out: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [Double] = []
            // A line may carry several stamps: "[00:10.00][01:20.00] chorus".
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let stamp = rest[rest.index(after: rest.startIndex)..<close]
                let parts = stamp.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { times.append(m * 60 + s) }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for t in times { out.append(Line(time: t, text: text)) }
        }
        guard !out.isEmpty else { return nil }
        lines = out.sorted { $0.time < $1.time }
    }

    /// The line being sung at `position` seconds; nil before the first line and in empty gaps.
    public func line(at position: Double) -> String? {
        var lo = 0, hi = lines.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        guard found >= 0 else { return nil }
        let text = lines[found].text
        return text.isEmpty ? nil : text
    }
}

/// Where to ask LRCLIB (a free, open lyrics database) for a song's timed lyrics.
public enum LyricsSource {
    public static func requestURL(for track: Track) -> URL? {
        guard !track.title.isEmpty, !track.artist.isEmpty else { return nil }
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        var q = [URLQueryItem(name: "track_name", value: track.title), URLQueryItem(name: "artist_name", value: track.artist)]
        if !track.album.isEmpty { q.append(URLQueryItem(name: "album_name", value: track.album)) }
        if track.duration > 0 { q.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))) }
        c.queryItems = q
        return c.url
    }

    public static func lyrics(fromResponse data: Data) -> Lyrics? {
        struct Answer: Decodable { let syncedLyrics: String?; let instrumental: Bool? }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), a.instrumental != true,
              let lrc = a.syncedLyrics else { return nil }
        return Lyrics(lrc: lrc)
    }
}

/// "1.2.3" style versions, as GitHub release tags ("v1.2") and the app's own version give them.
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public var parts: [Int]
    public init?(_ text: String) {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("v") || t.hasPrefix("V") { t.removeFirst() }
        let parts = t.split(separator: ".").map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        self.parts = parts.compactMap { $0 }
    }
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
    public var description: String { parts.map(String.init).joined(separator: ".") }
}

/// The newest release on GitHub, from the API's "latest release" answer.
public struct Release: Equatable, Sendable {
    public var version: AppVersion
    public var zipURL: URL
    public var pageURL: URL
    public var notes: String

    public static func == (a: Release, b: Release) -> Bool { a.version == b.version && a.zipURL == b.zipURL }

    public static func latest(fromResponse data: Data) -> Release? {
        struct Asset: Decodable { let name: String; let browser_download_url: String }
        struct Answer: Decodable { let tag_name: String; let html_url: String; let body: String?; let draft: Bool?; let prerelease: Bool?; let assets: [Asset] }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), a.draft != true, a.prerelease != true,
              let v = AppVersion(a.tag_name), let page = URL(string: a.html_url),
              let zip = a.assets.first(where: { $0.name.hasSuffix(".zip") }).flatMap({ URL(string: $0.browser_download_url) }),
              zip.scheme == "https", zip.host?.hasSuffix("github.com") == true || zip.host?.hasSuffix("githubusercontent.com") == true
        else { return nil }
        return Release(version: v, zipURL: zip, pageURL: page, notes: a.body ?? "")
    }
}

/// Battery levels from `system_profiler -json SPBluetoothDataType`, for headphones like AirPods.
public enum HeadphoneBattery {
    /// "L 100% · R 90% · Case 75%", or the single level, or nil when the device reports none.
    public static func summary(named name: String, inProfilerJSON data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bt = (root["SPBluetoothDataType"] as? [[String: Any]])?.first else { return nil }
        for group in ["device_connected", "device_not_connected"] {
            for entry in bt[group] as? [[String: Any]] ?? [] {
                for (devName, value) in entry where devName == name || name.contains(devName) || devName.contains(name) {
                    guard let info = value as? [String: Any] else { continue }
                    let l = info["device_batteryLevelLeft"] as? String, r = info["device_batteryLevelRight"] as? String
                    let c = info["device_batteryLevelCase"] as? String, main = info["device_batteryLevelMain"] as? String
                    var bits: [String] = []
                    if let l, let r, l == r { bits.append(l) } else {
                        if let l { bits.append("L \(l)") }
                        if let r { bits.append("R \(r)") }
                    }
                    if bits.isEmpty, let main { bits.append(main) }
                    if let c { bits.append("Case \(c)") }
                    return bits.isEmpty ? nil : bits.joined(separator: " · ")
                }
            }
        }
        return nil
    }
}
