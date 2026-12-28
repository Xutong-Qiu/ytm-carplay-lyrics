import Foundation

struct LyricLine: Equatable {
    let time: Double
    let text: String
}

struct SyncedLyrics: Equatable {
    let lines: [LyricLine]
    /// Named in the log when it is not LRCLIB.
    var source = ""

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

/// LRCLIB is asked first. It lacks many Chinese songs, and those are looked up at Kugou Music next.
enum LyricFinder {
    static func lyrics(titles: [String], artist: String, duration: Double) async throws -> SyncedLyrics? {
        var failure: Error?
        do {
            if let found = try await LRCLibClient().lyrics(titles: titles, artist: artist, duration: duration) { return found }
        } catch { failure = error }
        do {
            if var found = try await KugouClient().lyrics(titles: titles, artist: artist, duration: duration) {
                found.source = "酷狗"
                return found
            }
        } catch { failure = failure ?? error }
        if let failure { throw failure }
        return nil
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
                // In a video named "Coldplay - The Scientist" the artist can be just the name of the channel.
                + (title.contains(" - ") ? [[URLQueryItem(name: "q", value: title)]] : [])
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

    private static let bracket = #"[\(\[（【][^\)\]）】]*[\)\]）】]"#
    /// The text without what stands in brackets.
    static func outside(_ text: String) -> String { text.replacingOccurrences(of: bracket, with: " ", options: .regularExpression) }

    /// One spelling for simplified and traditional, capitals, accents and punctuation.
    static func plain(_ text: String) -> String {
        (text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "&", with: "and")
            .filter { $0.isLetter || $0.isNumber }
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

/// Looks Chinese songs up at Kugou Music, at the addresses its own apps use; there is no public service. Only title and artist are sent.
struct KugouClient {
    struct Song: Decodable {
        let songname: String
        let singername: String
        let duration: Double
        let hash: String
    }
    private struct Songs: Decodable {
        struct Page: Decodable { let info: [Song] }
        let data: Page
    }
    private struct Versions: Decodable {
        struct Version: Decodable { let id: String, accesskey: String }
        let candidates: [Version]?
    }
    private struct File: Decodable { let content: String }

    func lyrics(titles: [String], artist: String, duration: Double) async throws -> SyncedLyrics? {
        // From abroad it finds nothing for names without Chinese characters.
        guard let title = titles.first(where: Self.isChinese) ?? (Self.isChinese(artist) ? titles.first : nil) else { return nil }
        let keyword = "\(LRCLibClient.cleanTitle(title)) \(LRCLibClient.primaryArtist(artist))"
        let songs = try await get(Songs.self, "https://mobileservice.kugou.com/api/v3/search/song",
                                  ["format": "json", "keyword": keyword, "page": "1", "pagesize": "20"])
        guard let song = Self.best(songs.data.info, title: title, artist: artist, duration: duration) else { return nil }
        let versions = try await get(Versions.self, "https://krcs.kugou.com/search", ["ver": "1", "man": "yes", "client": "mobi", "hash": song.hash])
        guard let version = versions.candidates?.first else { return nil }
        let file = try await get(File.self, "https://lyrics.kugou.com/download",
                                 ["ver": "1", "client": "pc", "id": version.id, "accesskey": version.accesskey, "fmt": "lrc", "charset": "utf8"])
        guard let data = Data(base64Encoded: file.content), let lrc = String(data: data, encoding: .utf8) else { return nil }
        let found = SyncedLyrics(lrc: Self.withoutCredits(lrc, song: song))
        return found.lines.contains { !$0.text.isEmpty } ? found : nil
    }

    private func get<T: Decodable>(_ type: T.Type, _ address: String, _ query: [String: String]) async throws -> T {
        var parts = URLComponents(string: address)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: parts.url!, timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(type, from: data)
    }

    static func isChinese(_ text: String) -> Bool { text.range(of: #"\p{Han}"#, options: .regularExpression) != nil }

    /// The song with the right name, singer and length. The search also returns other songs of the singer, covers and remixes.
    static func best(_ songs: [Song], title: String, artist: String, duration: Double) -> Song? {
        guard duration > 0 else { return nil }
        let wanted = LRCLibClient.names(title, artist: artist), whole = LRCLibClient.plain(title)
        let said = LRCLibClient.plain(artist + title), artists = people(artist)
        var pick: (song: Song, gap: Double)?
        // Without the brackets, or any "(合唱版)" of the singer would do for "怎叹 (合唱版)".
        for song in songs where !LRCLibClient.names(LRCLibClient.outside(song.songname), artist: song.singername).isDisjoint(with: wanted) {
            // Its lengths are cut to whole seconds.
            let gap = abs(song.duration + 0.5 - duration)
            let singers = people(song.singername)
            let same = singers.contains { singer in said.contains(singer) || artists.contains { singer.contains($0) } }
            // "JJ Lin" and "林俊杰" cannot be compared, so there the length has to be right.
            let translated = !isChinese(artist) && isChinese(song.singername) && gap <= 2
            guard gap <= 5, same || translated else { continue }
            // "探故知" and "探故知 (DJ版)" can be just as long.
            let penalty = LRCLibClient.plain(song.songname) == whole || wanted.contains(LRCLibClient.plain(song.songname)) ? 0.0 : 2
            if gap + penalty < pick?.gap ?? .infinity { pick = (song, gap + penalty) }
        }
        return pick?.song
    }

    /// The singers in "祥嘞嘞, 边靖婷, & 汐音社". A name of one letter says too little.
    private static func people(_ names: String) -> [String] {
        names.components(separatedBy: CharacterSet(charactersIn: ",&、/•，")).map(LRCLibClient.plain).filter { $0.count > 1 }
    }

    /// Its files start with the title and up to thirty rows like "编曲：某某", which would be shown as lyrics during the intro.
    static func withoutCredits(_ lrc: String, song: Song) -> String {
        let singers = people(song.singername)
        func words(_ row: String) -> String {
            row.replacingOccurrences(of: #"^(\[[^\]]*\])+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        }
        func isNotice(_ text: String) -> Bool {
            text.range(of: #"未经.*(许可|授权|同意).*(不得|勿|禁止)|著作权|歌词由.*生成|^仅供参考$|^\W+$|^\W*End\W*$|^【.*】$|^『.*』$"#, options: .regularExpression) != nil
        }
        func isCredit(_ text: String) -> Bool {
            guard let colon = text.firstIndex(where: { $0 == "：" || $0 == ":" }) else { return !text.contains { $0.isLetter } }
            let label = LRCLibClient.plain(String(text[..<colon]))
            // "女：" and "刘宇：" say who sings, "他说：" is a line of the song.
            let sung = label.range(of: #"^([男女合童众齐]声?|旁白|念白|独白|对白)$|[说道问喊]$"#, options: .regularExpression) != nil
            return !sung && label.contains { $0.isLetter } && !singers.contains { $0.contains(label) }
        }
        var rows = lrc.components(separatedBy: .newlines).filter { !$0.isEmpty }
        let tags = rows.prefix { $0.range(of: #"^\[\d"#, options: .regularExpression) == nil }
        rows = rows.dropFirst(tags.count).filter { !isNotice(words($0)) }
        // The title row: "桃花坞 - 刘宇", "浅影阿 - 放马川", or the title alone before the credits.
        if let first = rows.first.map({ LRCLibClient.plain(words($0)) }), LRCLibClient.names(song.songname, artist: "").contains(where: first.contains),
           singers.contains(where: first.contains) || (rows.count > 1 && isCredit(words(rows[1]))) { rows.removeFirst() }
        let sung = rows.drop { isCredit(words($0)) }
        let end = sung.lastIndex { !isCredit(words($0)) }
        return (tags + (end.map { sung[...$0] } ?? [])).joined(separator: "\n")
    }
}
