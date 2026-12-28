import Combine
import Foundation

struct LyricFrame: Equatable {
    var line = ""
    var next = ""
    var after = ""
    /// When `next` is due, if the song is playing.
    var nextAt: Date?
    var title = ""
    var artist = ""
    var playing = false
}

/// Where the current line is shown: a Live Activity on iPhone, a recorder in the Mac checks.
@MainActor protocol LyricDisplay: AnyObject {
    func show(_ frame: LyricFrame)
}

/// Follows the web player, picks the current line, and measures what happens in the background.
@MainActor final class ProbeModel: ObservableObject {
    enum Verdict: String { case waiting = "待测", pass = "通过", fail = "未通过" }

    @Published private(set) var login = Verdict.waiting
    @Published private(set) var background = Verdict.waiting
    @Published private(set) var updates = Verdict.waiting
    @Published private(set) var frame = LyricFrame()
    @Published private(set) var lyricStatus = "还没开始播放"
    enum LyricState { case idle, searching, found, missing, failed }
    @Published private(set) var lyricState = LyricState.idle
    @Published private(set) var lyrics: SyncedLyrics?
    @Published private(set) var lineIndex: Int?
    @Published private(set) var artwork: URL?
    @Published private(set) var lastRun = ""

    static let minimumBackgroundSeconds = 60.0
    /// Shows a line slightly early, which also hides small timing jitter.
    private let lead = 0.15

    weak var display: LyricDisplay?
    /// Called when the widget needs a new schedule: new song, play, pause or seek.
    var onSchedule: (LyricSchedule) -> Void = { _ in }
    /// Called on every line change, with the schedule set to this very moment.
    var onLineChange: (LyricSchedule) -> Void = { _ in }
    var fetch: ([String], String, Double) async throws -> SyncedLyrics? = {
        try await LyricFinder.lyrics(titles: $0, artist: $1, duration: $2)
    }
    /// Wall time, because `systemUptime` stops while the phone sleeps and would hide a suspended app.
    var clock: () -> Double = { Date().timeIntervalSinceReferenceDate }
    /// How long to wait before each new try when the lyrics request fails, say in a tunnel.
    var retryWaits: [Double] = [5, 10, 20, 30, 60, 60, 60]
    let logURL: URL?

    private var trackKey = ""
    /// The audio and the video version of a song have the same title but different times.
    private var videoId = ""
    private var titles: [String] = []
    private var lookup = 0
    private var lineTask: Task<Void, Never>?
    private var run: BackgroundRun?
    private var lastSnapshot: PlayerSnapshot?
    private var lastSnapshotAt = 0.0
    private var schedule: LyricSchedule?

    private struct BackgroundRun {
        let start: Double
        let wasPlaying: Bool
        var lastTick: Double
        var lastPosition: Double?
        var ticks = 0
        var longestGap = 0.0
        var played = 0.0
        var lineChanges = 0
        var pausedAt: Double?
        var eventsLogged = 0
    }

    init(logURL: URL? = nil) { self.logURL = logURL }

    func receive(_ s: PlayerSnapshot) {
        lastSnapshot = s
        lastSnapshotAt = clock()
        if s.source == "gone" { return forgetSong() }
        if let loggedIn = s.loggedIn, loggedIn, login != .pass {
            login = .pass
            log("登录：通过")
        }
        measureBackground(s)
        // An ad plays, and the metadata holds the ad's own title. Or the page has no player, after a reload say.
        guard !s.ad, s.position >= 0 else { return hold(playing: s.ad && !s.paused) }
        if !s.trackKey.isEmpty, s.duration > 0 {
            let otherVersion = !videoId.isEmpty && !s.videoId.isEmpty && s.videoId != videoId
            // The page fills in the original-script title a moment later; look again once it is there.
            if s.trackKey != trackKey || otherVersion || s.searchTitles.count > titles.count {
                startTrack(s)
            } else if videoId.isEmpty {
                videoId = s.videoId
            }
        }
        if s.artwork != artwork { artwork = s.artwork }
        refreshLine(at: s.position + lead)
        let held = schedule?.rate == 0
        setPlaying(s.isPlaying)
        if held || s.source == "seeked", s.isPlaying { retime() }
        scheduleNextLine(s)
        updateSchedule(s)
    }

    func enteredBackground() {
        guard run == nil else { return }
        let now = clock()
        run = BackgroundRun(start: now, wasPlaying: frame.playing, lastTick: now, lastPosition: lastSnapshot?.position)
        log("进入后台，播放中=\(frame.playing)")
    }

    func returnedToForeground() {
        guard var r = run else { return }
        run = nil
        let now = clock()
        r.longestGap = max(r.longestGap, now - r.lastTick)
        let elapsed = now - r.start
        lastRun = String(format: "后台 %.0f 秒，播放了 %.0f 秒，换歌词 %d 次，最长 %.1f 秒没收到进度",
                         elapsed, r.played, r.lineChanges, r.longestGap)
        if let at = r.pausedAt { lastRun += String(format: "，第 %.0f 秒时被暂停", at) }
        log(lastRun)
        guard elapsed >= Self.minimumBackgroundSeconds else {
            lastRun += "。不足 60 秒，不计结果"
            return
        }
        guard r.wasPlaying else {
            lastRun += "。进后台时没在播放，不计结果"
            return
        }
        background = r.played >= elapsed * 0.8 ? .pass : .fail
        if lyrics == nil, r.lineChanges == 0 {
            lastRun += "。这首歌没有歌词，请换一首测歌词"
        } else {
            updates = r.lineChanges >= 3 && r.longestGap <= 5 ? .pass : .fail
        }
        log("后台播放：\(background.rawValue)；后台换歌词：\(updates.rawValue)")
    }

    func note(_ text: String) { log(text) }

    /// The page has the sound output: a song plays, or the silent track that bridges the gap to the next one.
    var pageHasSound: Bool { frame.playing || lastSnapshot?.silence == true }

    /// Where the song is right now, and how long it is.
    var progress: (position: Double, duration: Double) {
        guard let s = lastSnapshot, s.duration > 0, s.position >= 0, !s.ad else { return (0, 0) }
        return (min(s.position + (s.isPlaying ? (clock() - lastSnapshotAt) * s.rate : 0), s.duration), s.duration)
    }

    // MARK: - Lyrics

    /// The page with the song is gone, after a reload say, and the next one starts without a song.
    private func forgetSong() {
        guard !trackKey.isEmpty else { return }
        (trackKey, videoId, titles) = ("", "", [])
        lookup += 1
        (lyrics, lineIndex, schedule, artwork) = (nil, nil, nil, nil)
        lineTask?.cancel()
        frame = LyricFrame()
        lyricStatus = "还没开始播放"
        lyricState = .idle
        display?.show(frame)
        onSchedule(LyricSchedule())
    }

    private func startTrack(_ s: PlayerSnapshot) {
        trackKey = s.trackKey
        videoId = s.videoId
        titles = s.searchTitles
        lookup += 1
        lyrics = nil
        lineIndex = nil
        schedule = nil
        lineTask?.cancel()
        frame = LyricFrame(line: "", next: "", title: s.searchTitles[0], artist: s.artist, playing: s.isPlaying)
        display?.show(frame)
        lyricStatus = "正在找歌词…"
        lyricState = .searching
        let ticket = lookup
        Task { [weak self, fetch] in
            var found: SyncedLyrics?
            var status = ""
            var state = LyricState.missing
            var tries = 0
            while true {
                do {
                    found = try await fetch(s.searchTitles, s.artist, s.duration)
                    (status, state) = ("没找到带时间轴的歌词", .missing)
                    break
                } catch {
                    guard let self, self.lookup == ticket else { return }
                    status = "歌词请求失败：\(error.localizedDescription)"
                    state = .failed
                    self.lyricState = state
                    guard tries < self.retryWaits.count else { break }
                    self.lyricStatus = status + "，等一会儿再试"
                    self.log("\(s.searchTitles[0])：\(self.lyricStatus)")
                    try? await Task.sleep(for: .seconds(self.retryWaits[tries]))
                    tries += 1
                    guard self.lookup == ticket else { return }
                }
            }
            guard let self, self.lookup == ticket else { return }
            self.lyrics = found
            if let found {
                status = "找到 \(found.lines.count) 句歌词" + (found.source.isEmpty ? "" : "（\(found.source)）")
                state = .found
                // Before the first line is sung, say what is coming.
                let first = found.nextIndex(after: nil)
                self.frame.next = first.map { found.lines[$0].text } ?? ""
                self.frame.after = first.flatMap { found.nextIndex(after: $0) }.map { found.lines[$0].text } ?? ""
                self.retime()
            }
            self.lyricStatus = status
            self.lyricState = state
            self.log("\(s.searchTitles[0]) - \(s.artist)：\(status)")
            if var last = self.lastSnapshot, !last.ad, last.trackKey == self.trackKey {
                if last.isPlaying { last.position += (self.clock() - self.lastSnapshotAt) * last.rate }
                last.source = "lyrics"
                self.receive(last)
            }
        }
    }

    private func refreshLine(at position: Double) {
        guard let lyrics else { return }
        let index = lyrics.index(at: position)
        guard index != lineIndex else { return }
        // A line shown on schedule can be slightly ahead of the page's position; do not flip back.
        if let shown = lineIndex, (index ?? -1) == shown - 1, lyrics.lines[shown].time - position < 0.7 { return }
        lineIndex = index
        frame.line = index.map { lyrics.lines[$0].text } ?? ""
        let nextIndex = lyrics.nextIndex(after: index)
        frame.next = nextIndex.map { lyrics.lines[$0].text } ?? ""
        frame.after = nextIndex.flatMap { lyrics.nextIndex(after: $0) }.map { lyrics.lines[$0].text } ?? ""
        frame.nextAt = dueDate(from: position)
        run?.lineChanges += 1
        display?.show(frame)
        if var now = schedule, now.playing, !now.lines.isEmpty {
            now.anchorDate = Date(timeIntervalSinceReferenceDate: clock())
            now.anchorPosition = position
            onLineChange(now)
        }
    }

    private func setPlaying(_ playing: Bool) {
        guard frame.playing != playing else { return }
        frame.playing = playing
        retime()
    }

    /// Stops the words where they are, on the card and in the widget.
    private func hold(playing: Bool) {
        guard !trackKey.isEmpty else { return }
        lineTask?.cancel()
        if frame.playing != playing || frame.nextAt != nil {
            frame.playing = playing
            frame.nextAt = nil
            display?.show(frame)
        }
        guard var now = schedule, now.playing != playing || (playing && now.rate != 0) else { return }
        let date = Date(timeIntervalSinceReferenceDate: clock())
        now.anchorPosition = now.position(at: date)
        now.anchorDate = date
        now.playing = playing
        now.rate = 0
        schedule = now
        onSchedule(now)
    }

    private func updateSchedule(_ s: PlayerSnapshot) {
        guard !titles.isEmpty else { return }
        let new = LyricSchedule(
            title: titles[0], artist: s.artist,
            lines: lyrics?.lines.map { .init(time: $0.time, text: $0.text) } ?? [],
            anchorDate: Date(timeIntervalSinceReferenceDate: clock()), anchorPosition: s.position + lead,
            rate: s.rate, playing: s.isPlaying)
        if let schedule, schedule.stillHolds(for: new) { return }
        schedule = new
        onSchedule(new)
    }

    private func retime() {
        frame.nextAt = lastSnapshot.flatMap { dueDate(from: $0.position + lead) }
        display?.show(frame)
    }

    private func dueDate(from position: Double) -> Date? {
        guard frame.playing, let lyrics, let i = lyrics.nextIndex(after: lineIndex) else { return nil }
        let wait = max(0, lyrics.lines[i].time - position) / max(lastSnapshot?.rate ?? 1, 0.25)
        return Date(timeIntervalSinceReferenceDate: clock() + wait)
    }

    /// Changes the line on time even if the page reports its position only rarely.
    private func scheduleNextLine(_ s: PlayerSnapshot) {
        lineTask?.cancel()
        guard s.isPlaying, let lyrics else { return }
        let from = (lineIndex ?? -1) + 1
        guard from < lyrics.lines.count else { return }
        let delay = (lyrics.lines[from].time - lead - s.position) / max(s.rate, 0.25)
        guard delay < 10 else { return }
        lineTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(delay, 0)))
            guard !Task.isCancelled else { return }
            self?.refreshLine(at: lyrics.lines[from].time)
        }
    }

    // MARK: - Measurement

    private func measureBackground(_ s: PlayerSnapshot) {
        guard var r = run else { return }
        let now = clock()
        r.longestGap = max(r.longestGap, now - r.lastTick)
        if let last = r.lastPosition {
            let step = s.position - last
            // Negative or large jumps are track changes or seeks, not playback.
            if step > 0, step <= (now - r.lastTick) * max(s.rate, 1) + 2 { r.played += step }
        }
        if s.paused, r.pausedAt == nil, frame.playing { r.pausedAt = now - r.start }
        if ["play", "playing", "pause", "playrefused"].contains(s.source), r.eventsLogged < 30 {
            r.eventsLogged += 1
            let who = s.source == "pause" ? (s.pausedByPage ? "（网页自己停的）" : "（系统停的）") : ""
            log(String(format: "  后台第 %.1f 秒：%@%@ 进度 %.1f %@", now - r.start, s.source, who, s.position, s.playError))
        }
        r.lastTick = now
        r.lastPosition = s.position
        r.ticks += 1
        run = r
    }

    private func log(_ text: String) {
        guard let logURL else { return }
        let row = "\(Date().formatted(date: .omitted, time: .standard))  \(text)\n"
        if let h = try? FileHandle(forWritingTo: logURL) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: Data(row.utf8))
        } else {
            try? Data(row.utf8).write(to: logURL)
        }
    }
}
