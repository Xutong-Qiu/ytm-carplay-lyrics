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
            if let best = Self.best(records, titles: titles, artist: main, duration: duration), let lrc = best.syncedLyrics {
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

    /// Of the records with the right name the closest duration wins; more than 5 s off is most likely another version, so it is refused.
    static func best(_ records: [Record], titles: [String], artist: String, duration: Double) -> Record? {
        let wanted = titles.reduce(into: Set<String>()) { $0.formUnion(names($1, artist: artist)) }
        // The search also finds other songs of the same album, and those can be just as long.
        let synced = records.filter { !($0.syncedLyrics ?? "").isEmpty && !names($0.trackName ?? "", artist: artist).isDisjoint(with: wanted) }
        guard duration > 0 else { return synced.first }
        func gap(_ r: Record) -> Double { abs((r.duration ?? .infinity) - duration) }
        guard let pick = synced.min(by: { gap($0) < gap($1) }), gap(pick) <= 5 else { return nil }
        return pick
    }

    /// Every name a title may stand for, in one spelling: "Coldplay - 05 - Yellow (Live)" gives "yellow".
    static func names(_ title: String, artist: String) -> Set<String> {
        func plain(_ text: String) -> String {
            (text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text)
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                .replacingOccurrences(of: "&", with: "and")
                .filter { $0.isLetter || $0.isNumber }
        }
        let bracket = #"[\(\[（【][^\)\]）】]*[\)\]）】]"#
        func outside(_ text: String) -> String { text.replacingOccurrences(of: bracket, with: " ", options: .regularExpression) }
        func withoutGuests(_ text: String) -> String {
            text.replacingOccurrences(of: #"\s+(feat|ft|featuring)\b.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        }
        func inside(_ text: String) -> [String] {
            var found: [String] = [], from = text.startIndex
            while let r = text.range(of: bracket, options: .regularExpression, range: from..<text.endIndex) {
                found.append(String(text[r].dropFirst().dropLast()))
                from = r.upperBound
            }
            return found
        }
        // Says which version it is, not which song.
        func isNote(_ text: String) -> Bool {
            text.range(of: #"\b(live|remaster(ed)?|version|remix|mix|edit|demo|acoustic|instrumental|karaoke|cover|from|feat|ft|official|video|audio|lyrics?)\b|现场|現場|伴奏|翻唱|主题曲|主題曲|插曲"#,
                       options: [.regularExpression, .caseInsensitive]) != nil
        }
        // After a dash the whole text has to be such a note, or "Oasis - Live Forever" would lose its name.
        func isOnlyNote(_ text: String) -> Bool {
            let whole = [
                #"live\s+(at|from|in|on|sessions?|lounge|performance|recording)\b.*"#, #"(feat|ft|featuring|official)\b.*"#,
                #"from\s+(["“‘'「《].*|the\s+(vault|.*\b(film|movie|picture|soundtrack|series|musical|album|show|game))\b.*)"#,
                #".*\bremaster(ed)?\b.*"#, #".*\b(remix|cover)\s+by\b.*"#,
                #".*\b(live|version|remix|mix|edit|demo|acoustic|instrumental|karaoke|cover|official|video|audio|lyrics?)([\s,]+\d{1,4})?"#,
                "翻唱.*", ".*(现场|現場|伴奏|翻唱|主题曲|主題曲|插曲)版?"
            ].joined(separator: "|")
            return text.range(of: #"^\s*(\#(whole))\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil
        }
        var parts = title.replacingOccurrences(of: #"\s+[-–—|/]\s+"#, with: "\u{1F}", options: .regularExpression).components(separatedBy: "\u{1F}")
        // What stands before a track number is the artist and the album.
        if let i = parts.dropLast().lastIndex(where: { $0.range(of: #"^\s*\d{1,2}\s*$"#, options: .regularExpression) != nil }) { parts.removeSubrange(...i) }
        let singer = plain(artist)
        // In "Artist - Song" the song comes second, even if its name reads like a note.
        let second = parts.count > 1 && plain(parts[0]) == singer
        var out: Set<String> = []
        for (i, part) in parts.enumerated() {
            if i == 0 || (i == 1 && second) || !isOnlyNote(part) { out.insert(plain(withoutGuests(outside(part)))) }
            inside(part).filter { !isNote($0) }.forEach { out.insert(plain($0)) }
        }
        out.remove("")
        // A song can be named after its artist: "Iron Maiden - 2015 Remaster".
        if out.count > 1, !(second && isOnlyNote(parts[1])) { out.remove(singer) }
        return out.union([plain(title), plain(outside(title))].filter { !$0.isEmpty && $0 != singer })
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
