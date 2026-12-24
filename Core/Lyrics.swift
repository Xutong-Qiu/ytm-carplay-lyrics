import Foundation

struct LyricLine: Equatable {
    let time: Double
    let text: String
}

struct SyncedLyrics: Equatable {
    let lines: [LyricLine]

    /// Parses LRC text. One row may carry several timestamps; `[offset:]` is in milliseconds.
    init(lrc: String) {
        var out: [LyricLine] = []
        var offset = 0.0
        for raw in lrc.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let t = Self.seconds(tag) {
                    times.append(t)
                } else if tag.lowercased().hasPrefix("offset:") {
                    offset = (Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) ?? 0) / 1000
                } else if times.isEmpty == false {
                    break
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            out += times.map { LyricLine(time: $0, text: text) }
        }
        lines = out.map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }.sorted { $0.time < $1.time }
    }

    private static func seconds(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) else { return nil }
        return m * 60 + s
    }

    /// Index of the line being sung at `position`, or nil before the first line.
    func index(at position: Double) -> Int? {
        var lo = 0, hi = lines.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if lines[mid].time <= position { lo = mid + 1 } else { hi = mid }
        }
        return lo == 0 ? nil : lo - 1
    }

    /// The next line that has words.
    func nextIndex(after index: Int?) -> Int? {
        let start = (index ?? -1) + 1
        guard start < lines.count else { return nil }
        return lines[start...].firstIndex { !$0.text.isEmpty }
    }
}

/// Looks lyrics up on lrclib.net. Only the song title, artist and duration are sent.
struct LRCLibClient {
    struct Record: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let syncedLyrics: String?
    }

    func lyrics(titles: [String], artist: String, duration: Double) async throws -> SyncedLyrics? {
        let main = Self.primaryArtist(artist)
        let queries = titles.map(Self.cleanTitle).flatMap { title in
            [[URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: main)],
             [URLQueryItem(name: "q", value: "\(title) \(main)")]]
        }
        for items in queries {
            let records = try await search(items)
            if let best = Self.best(records, duration: duration), let lrc = best.syncedLyrics {
                let parsed = SyncedLyrics(lrc: lrc)
                if !parsed.lines.isEmpty { return parsed }
            }
        }
        return nil
    }

    private func search(_ items: [URLQueryItem]) async throws -> [Record] {
        var parts = URLComponents(string: "https://lrclib.net/api/search")!
        parts.queryItems = items
        var request = URLRequest(url: parts.url!, timeoutInterval: 15)
        request.setValue("LyricsProbe/0.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode([Record].self, from: data)
    }

    /// Closest duration wins; more than 5 s off is most likely another version, so it is refused.
    static func best(_ records: [Record], duration: Double) -> Record? {
        let synced = records.filter { !($0.syncedLyrics ?? "").isEmpty }
        guard duration > 0 else { return synced.first }
        func gap(_ r: Record) -> Double { abs((r.duration ?? .infinity) - duration) }
        guard let pick = synced.min(by: { gap($0) < gap($1) }), gap(pick) <= 5 else { return nil }
        return pick
    }

    static func primaryArtist(_ artist: String) -> String {
        for mark in [" & ", ", ", "、", " feat", " • "] {
            if let r = artist.range(of: mark, options: .caseInsensitive) { return String(artist[..<r.lowerBound]) }
        }
        return artist
    }

    /// Drops "(Official Video)"-style suffixes, but keeps "(Live)" and other real version names.
    static func cleanTitle(_ title: String) -> String {
        title.replacingOccurrences(
            of: #"\s*[\(\[（【][^\)\]）】]*(official|video|mv|audio|lyric|feat|ft\.|官方|歌詞|歌词)[^\)\]）】]*[\)\]）】]"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespaces)
    }
}
