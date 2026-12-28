import Foundation

/// One reading of the web player, as posted by probe.js.
struct PlayerSnapshot: Equatable {
    var source = ""
    var title = ""
    /// Title in the page's player bar, which can hold the original name too: "晴天 - Sunny Day".
    var pageTitle = ""
    var artist = ""
    var album = ""
    var artwork: URL?
    var position: Double = -1
    var duration: Double = -1
    var paused = true
    var rate: Double = 1
    var ad = false
    var hidden = false
    var pausedByPage = false
    var playError = ""
    /// The page plays its silent track, to keep the sound output until the next song.
    var silence = false
    var loggedIn: Bool?
    var videoId = ""
    var listId = ""
    var listTitle = ""

    init?(message: Any) {
        guard let d = message as? [String: Any], d["source"] as? String != "trace" else { return nil }
        func number(_ key: String, _ fallback: Double) -> Double { (d[key] as? NSNumber)?.doubleValue ?? fallback }
        func flag(_ key: String, _ fallback: Bool) -> Bool { (d[key] as? NSNumber)?.boolValue ?? fallback }
        source = d["source"] as? String ?? ""
        title = d["title"] as? String ?? ""
        pageTitle = d["pageTitle"] as? String ?? ""
        artist = d["artist"] as? String ?? ""
        album = d["album"] as? String ?? ""
        artwork = (d["artwork"] as? String).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        position = number("position", -1)
        duration = number("duration", -1)
        paused = flag("paused", true)
        rate = number("rate", 1)
        ad = flag("ad", false)
        hidden = flag("hidden", false)
        pausedByPage = flag("pausedByPage", false)
        playError = d["playError"] as? String ?? ""
        silence = flag("silence", false)
        videoId = d["videoId"] as? String ?? ""
        listId = d["listId"] as? String ?? ""
        listTitle = d["listTitle"] as? String ?? ""
        loggedIn = (d["loggedIn"] as? NSNumber)?.boolValue
    }

    /// Text of a trace message from probe.js, if this is one.
    static func trace(_ message: Any) -> String? {
        guard let d = message as? [String: Any], d["source"] as? String == "trace" else { return nil }
        return d["text"] as? String
    }

    var isPlaying: Bool { !paused && !ad && position >= 0 }
    /// Titles to look lyrics up with, original-script name first.
    var searchTitles: [String] {
        // Right after a song change the bar can still show the previous song.
        guard pageTitle != title, pageTitle.contains(title) else { return [title] }
        let original = pageTitle.components(separatedBy: " - ").filter { part in
            part.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x2FF }
        }
        return original.filter { $0 != title } + [title]
    }
    var trackKey: String { title.isEmpty ? "" : "\(title)\u{1F}\(artist)" }
}
