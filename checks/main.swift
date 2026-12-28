// Logic checks that need neither Xcode nor a phone.
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok   " : "FAIL ", name); if !ok { failures += 1 } }
func snap(_ title: String, _ pos: Double, paused: Bool = false, ad: Bool = false, dur: Double = 200, login: Bool = false) -> PlayerSnapshot {
    PlayerSnapshot(message: ["source": "t", "title": title, "artist": "A", "position": pos, "duration": dur, "paused": paused, "ad": ad, "loggedIn": login] as [String: Any])!
}
@MainActor final class Recorder: LyricDisplay { var frames: [LyricFrame] = []; func show(_ f: LyricFrame) { frames.append(f) } }

let l = SyncedLyrics(lrc: "[ti:x]\n[00:10.00][00:30.5]again\n[00:20.00]two\n[00:25.00]")
check(l.lines.map(\.time) == [10, 20, 25, 30.5], "timestamps sorted, repeated lines expanded")
check(l.index(at: 9.9) == nil && l.index(at: 10) == 0 && l.index(at: 99) == 3, "line index at the edges")
check(l.nextIndex(after: 1) == 3, "next line skips blanks")
check(SyncedLyrics(lrc: "[offset:500]\n[00:10.00]a").lines[0].time == 9.5, "offset tag")
func record(_ name: String, _ duration: Double) -> LRCLibClient.Record { .init(trackName: name, artistName: "", duration: duration, syncedLyrics: "[00:01.00]x") }
func pick(_ records: [LRCLibClient.Record], _ title: String, _ artist: String, _ duration: Double) -> String? {
    LRCLibClient.best(records, titles: [title], artist: artist, duration: duration)?.trackName
}
check(pick([record("a", 100), record("A!", 203), record("a", 240)], "a", "", 200) == "A!" && pick([record("a", 100), record("a", 203)], "a", "", 150) == nil, "picks the closest version, refuses far ones")
for (name, title, artist) in [
    ("Coldplay - 07 - Parachutes", "Parachutes", "Coldplay"), ("Parachutes [Parachutes, 2000]", "Parachutes", "Coldplay"), ("Bohemian Rhapsody - Queen", "Bohemian Rhapsody", "Queen"),
    ("Yellow - Remastered 2011", "Yellow", "Coldplay"), ("告白气球", "告白氣球", "周杰倫"), ("晴天 (Sunny Day)", "Sunny Day", "Jay Chou"), ("Black Sabbath", "Black Sabbath", "Black Sabbath"),
    ("Anti‐Hero", "Anti-Hero", "Taylor Swift"), ("Beyoncé - Halo", "Halo", "Beyoncé"), ("(Nice Dream)", "(Nice Dream)", "Radiohead"), ("Live Forever", "Live Forever", "Oasis"), ("Taylor Swift - 22", "22", "Taylor Swift"),
    ("Black Sabbath", "Black Sabbath (2014 Remaster)", "Black Sabbath"), ("Iron Maiden", "Iron Maiden - 2015 Remaster", "Iron Maiden"), ("Oasis - Live Forever", "Live Forever", "Oasis"),
    ("Beatles - From Me to You", "From Me to You", "The Beatles"), ("Taylor Swift - Long Live", "Long Live", "Taylor Swift"), ("Me and You", "Me & You", "Cassie"), ("Stay feat. Justin Bieber", "Stay", "The Kid LAROI"),
    ("Umbrella", "Umbrella ft. JAY-Z - Live at Wembley", "Rihanna")
] { check(pick([record(name, 200)], title, artist, 200) == name, "finds \(title) as \(name)") }
for (name, title, artist) in [
    ("Coldplay - [Parachutes] - 09 - We Never Change", "Parachutes", "Coldplay"), ("Coldplay - Parachutes - 10 - Everythings Not Lost", "Parachutes", "Coldplay"),
    ("Fix You - Remastered 2011", "Yellow - Remastered 2011", "Coldplay"), ("Hello Goodbye", "Hello", "The Beatles"), ("Coldplay", "Yellow", "Coldplay"),
    ("Fix You - Live at Glastonbury", "Yellow - Live at Glastonbury", "Coldplay"), ("Let It Go - From \"Frozen\"", "For the First Time - From \"Frozen\"", "Idina Menzel"),
    ("Mr. Perfectly Fine (From The Vault)", "Nothing New (From The Vault)", "Taylor Swift"), ("Coldplay - Yellow - Live", "Fix You - Live", "Coldplay")
] { check(pick([record(name, 200)], title, artist, 200) == nil, "does not take \(name) for \(title)") }
check(LRCLibClient.cleanTitle("晴天 (Official Video)") == "晴天" && LRCLibClient.cleanTitle("晴天 (Live)") == "晴天 (Live)", "title cleanup keeps Live")

func kugou(_ songs: [(String, String, Double)], _ title: String, _ artist: String, _ duration: Double) -> String? {
    KugouClient.best(songs.map { .init(songname: $0.0, singername: $0.1, duration: $0.2, hash: "") }, title: title, artist: artist, duration: duration).map { "\($0.songname)/\($0.singername)" }
}
check(kugou([("有灵", "郁可唯", 232)], "有靈", "郁可唯", 233) == "有灵/郁可唯" && kugou([("天仙诉", "祥嘞嘞、边靖婷、汐音社", 192)], "天仙诉 (树上的鸟儿成双对)", "祥嘞嘞, 边靖婷, & 汐音社", 193) != nil, "Kugou: traditional spelling, several singers")
check(kugou([("怎叹 (降调版)", "郑鱼", 238), ("怎叹 (合唱版)", "郑鱼", 239), ("怎叹", "郑鱼", 246)], "怎叹 (合唱版)", "郑鱼", 239.4) == "怎叹 (合唱版)/郑鱼"
    && kugou([("探故知 (DJ版)", "浅影阿", 202), ("探故知", "浅影阿、汐音社", 201)], "探故知 (想你的时候我们不说想你了)", "浅影阿", 202) == "探故知/浅影阿、汐音社", "Kugou: the right version")
check(kugou([("半壶纱 (合唱版)", "郑鱼", 239)], "怎叹 (合唱版)", "郑鱼", 239) == nil && kugou([("半壶纱", "刘珂矣", 221)], "半壶纱", "陈晓竹", 219) == nil, "Kugou: not another song, not another singer")
check(kugou([("修炼爱情", "林俊杰", 287)], "修炼爱情", "JJ Lin", 287) != nil && kugou([("修炼爱情", "林俊杰", 283)], "修炼爱情", "JJ Lin", 287) == nil, "Kugou: a translated name needs the right length")
func sung(_ rows: String..., song: String = "同簪", singer: String = "小时姑娘、HITA") -> [String] {
    SyncedLyrics(lrc: KugouClient.withoutCredits((["[ti:x]", "[offset:0]"] + rows.enumerated().map { "[00:\(10 + $0).00]\($1)" }).joined(separator: "\r\n"), song: .init(songname: song, singername: singer, duration: 0, hash: ""))).lines.map(\.text)
}
check(sung("同簪 - 小时姑娘", "词：驿书", "美工:见木生芽", "混音Mixing Engineer: 某", "未经许可,不得翻唱或使用", "HITA：", "暖江曲水", "他说：好", "-", "落幕", "制作人：某", "-End-") == ["HITA：", "暖江曲水", "他说：好", "落幕"], "Kugou: credits are dropped, singers' names stay")
check(sung("小时姑娘 - 同簪", "女：你好", "同簪") == ["女：你好", "同簪"] && sung("同簪", "暖江曲水") == ["同簪", "暖江曲水"], "Kugou: a first line that is sung stays")

func titles(_ page: String, _ t: String) -> [String] { PlayerSnapshot(message: ["title": t, "pageTitle": page])!.searchTitles }
check(titles("晴天 - Sunny Day", "Sunny Day") == ["晴天", "Sunny Day"], "original-script title is tried first")
check(titles("Yellow", "Yellow") == ["Yellow"] && titles("晴天 - Sunny Day", "Yellow") == ["Yellow"], "stale or same page title is ignored")

var list = PickList()
func song(_ id: String) -> Pick { Pick(videoId: id, listId: "L", title: "t" + id) }
for i in 0..<15 { list.played(song("\(i)")) }
list.played(song("9"))
check(list.recent.count == 12 && list.recent[0].videoId == "9" && list.recent.filter { $0.videoId == "9" }.count == 1, "recent songs: newest first, no doubles, 12 at most")
list.pin(Pick(listId: "L", title: "drive")); list.pin(Pick(videoId: "5", title: "t5")); list.pin(Pick(listId: "L", title: "drive 2"))
check(list.shown.prefix(2).map(\.title) == ["t5", "drive 2"] && list.shown.filter { $0.videoId == "5" }.count == 1 && list.shown.contains { $0.videoId == "9" }, "pinned come first, once each; a pinned playlist does not hide its songs")
list.unpin(list.pinned[0]); list.pin(Pick(title: "no id"))
check(list.pinned.map(\.title) == ["drive 2"], "unpin removes one, a pick without an id is refused")

@MainActor func modelChecks() async {
    let lrc = SyncedLyrics(lrc: (0..<40).map { String(format: "[%02d:%02d.00]line %d", $0 * 5 / 60, $0 * 5 % 60, $0) }.joined(separator: "\n"))
    func make(_ found: SyncedLyrics?) -> (ProbeModel, Recorder, (Double) -> Void) {
        let m = ProbeModel(), r = Recorder(); var now = 0.0
        m.fetch = { _, _, _ in found }; m.clock = { now }; m.display = r
        return (m, r, { now += $0 })
    }
    func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

    var (m, r, tick) = make(lrc)
    m.receive(snap("AdTitle", 1, ad: true)); await settle()
    check(r.frames.isEmpty, "an ad does not start a song")
    m.receive(snap("S", 1, login: true)); await settle()
    check(m.login == .pass && m.frame.line == "line 0", "login seen, first line shown")
    m.enteredBackground()
    for i in 1...70 { tick(1); m.receive(snap("S", 1 + Double(i))) }
    m.returnedToForeground()
    check(m.background == .pass && m.updates == .pass, "70 s of background playback passes")

    (m, r, tick) = make(lrc); m.receive(snap("S", 1)); await settle(); m.enteredBackground()
    for i in 1...5 { tick(1); m.receive(snap("S", 1 + Double(i))) }
    m.receive(snap("S", 6, paused: true)); tick(70); m.returnedToForeground()
    check(m.background == .fail && m.updates == .fail, "paused in the background fails")

    (m, r, tick) = make(lrc); m.receive(snap("S", 1)); await settle(); m.enteredBackground()
    tick(20); m.returnedToForeground()
    check(m.background == .waiting, "a short run is not counted")

    (m, r, tick) = make(lrc); var asked: [[String]] = []
    m.fetch = { t, _, _ in asked.append(t); return lrc }
    for page in ["", "晴天 - Sunny Day", "晴天 - Sunny Day"] {
        m.receive(PlayerSnapshot(message: ["title": "Sunny Day", "pageTitle": page, "artist": "A", "position": 1.0, "duration": 200.0, "paused": false] as [String: Any])!); await settle()
    }
    check(asked == [["Sunny Day"], ["晴天", "Sunny Day"]] && m.frame.title == "晴天", "looks again once when the original title appears")

    (m, r, tick) = make(nil); m.receive(snap("S", 1)); await settle(); m.enteredBackground()
    for i in 1...70 { tick(1); m.receive(snap("S", 1 + Double(i))) }
    m.returnedToForeground()
    check(m.background == .pass && m.updates == .waiting, "a song without lyrics does not fail the lyric test")

    (m, r, tick) = make(lrc); m.receive(snap("S", 1)); await settle()
    let due = m.frame.nextAt?.timeIntervalSinceReferenceDate ?? -1
    check(m.frame.next == "line 1" && m.frame.after == "line 2" && abs(due - 3.85) < 0.01, "the card knows the next two lines and when the next is due")
    m.receive(snap("S", 1.5, paused: true))
    check(m.frame.nextAt == nil, "a paused card does not move on by itself")

    var plans: [LyricSchedule] = []
    (m, r, tick) = make(lrc); m.onSchedule = { plans.append($0) }
    m.receive(snap("S", 1)); await settle()
    for i in 1...20 { tick(1); m.receive(snap("S", 1 + Double(i) + (i % 2 == 0 ? 0.2 : 0))) }
    check(plans.count == 2 && plans[1].lines.count == 40, "steady playback does not rebuild the widget")
    m.receive(snap("S", 90)); m.receive(snap("S", 90, paused: true))
    check(plans.count == 4 && plans[3].playing == false, "seek and pause rebuild it")
    let zero = Date(timeIntervalSinceReferenceDate: 0)
    let e = plans[1].entries(from: zero.addingTimeInterval(8.85))
    check(e[0].line == "line 2" && e[1].line == "line 3" && abs(e[1].date.timeIntervalSince(zero) - 13.85) < 0.01 && e.count == 38, "widget lines carry the right times")
    check(plans[3].entries(from: .now).map(\.line) == ["line 18"], "a paused song stays on its line")

    var perLine: [LyricSchedule] = []
    (m, r, tick) = make(lrc); m.onLineChange = { perLine.append($0) }
    m.receive(snap("S", 1)); await settle()
    for i in 1...20 { tick(1); m.receive(snap("S", 1 + Double(i))) }
    let first = perLine.map { $0.entries(from: $0.anchorDate, limit: 12) }
    check(perLine.count == 4 && first.map { $0[0].line } == ["line 1", "line 2", "line 3", "line 4"] && first[0].count == 12,
          "every line change gives the widget that line first, and a short list")
    check(plans[1].entries(from: zero.addingTimeInterval(8.65))[0].line == "line 2", "a rebuild 0.2 s early already shows the new line")
    let beforeSong2 = perLine.count
    m.receive(snap("T", 0.1)); await settle(); m.receive(snap("T", 5.2))
    check(perLine.count == beforeSong2 + 1 && perLine.last?.title == "T", "after a song change the widget gets the new song only")

    func version(_ id: String, _ pos: Double, _ dur: Double) -> PlayerSnapshot { var s = snap("S", pos, dur: dur); s.videoId = id; return s }
    var lengths: [Double] = []
    (m, r, tick) = make(lrc); m.fetch = { _, _, d in lengths.append(d); return lrc }
    for s in [version("", 1, 200), version("audio", 2, 200), version("", 3, 200), version("video", 4, 260), version("video", 5, 260)] { m.receive(s); await settle() }
    check(lengths == [200, 260], "the video version of the same song gets its own lyrics, a late id does not count as one")

    (m, r, tick) = make(SyncedLyrics(lrc: "[00:10.00]first\n[00:20.00]second"))
    m.receive(snap("S", 1)); await settle()
    check(m.frame.line.isEmpty && m.frame.next == "first" && m.frame.after == "second" && m.frame.nextAt != nil && r.frames.last == m.frame,
          "the first line is announced during the intro")

    var calls = 0
    (m, r, tick) = make(lrc); m.retryWaits = [0.02, 0.02]
    m.fetch = { _, _, _ in calls += 1; if calls < 3 { throw URLError(.timedOut) }; return lrc }
    m.receive(snap("S", 1)); await settle(); await settle()
    check(calls == 3 && m.frame.line == "line 0", "a failed lyrics request is tried again")
    calls = 0; m.fetch = { t, _, _ in calls += 1; if t == ["U"] { throw URLError(.timedOut) }; return nil }
    m.receive(snap("U", 1)); m.receive(snap("V", 1)); await settle(); await settle()
    check(calls == 2 && m.lyricStatus.contains("没找到"), "no new try once another song plays")

    var held: [LyricSchedule] = []
    (m, r, tick) = make(lrc); m.onSchedule = { held.append($0) }
    m.receive(snap("S", 1)); await settle(); tick(5); m.receive(snap("S", 6))
    m.receive(snap("Ad", 1, ad: true)); tick(3)
    check(m.frame.playing && m.frame.nextAt == nil && held.last.map { $0.entries(from: zero.addingTimeInterval(8)).map(\.line) } == ["line 1"], "the words wait while an ad plays")
    m.receive(snap("Ad", 4, paused: true, ad: true))
    check(!m.frame.playing && held.last?.playing == false, "a paused ad counts as paused")
    m.receive(snap("S", 6))
    check(m.frame.playing && m.frame.nextAt != nil && held.last?.rate == 1 && held.last?.playing == true, "the words go on after the ad")
    m.receive(PlayerSnapshot(message: ["source": "timer"])!)
    check(!m.frame.playing && held.last?.playing == false && held.last?.title == "S", "a page without a player stops the widget")

    var gap = snap("S", 0, paused: true); gap.silence = true
    m.receive(gap); let bridged = m.pageHasSound
    m.receive(snap("S", 0, paused: true))
    check(bridged && !m.pageHasSound, "the page keeps the sound output between two songs, and not after a pause")
    m.receive(snap("S", 6)); m.receive(PlayerSnapshot(message: ["source": "gone"])!)
    check(m.frame == LyricFrame() && r.frames.last == LyricFrame() && m.lyrics == nil && m.lyricState == .idle && held.last?.title == "", "a reload forgets the song")
    m.receive(snap("S", 1)); await settle()
    check(m.frame.title == "S" && m.frame.line == "line 0" && held.last?.title == "S", "the same song starts again after a reload")

    (m, r, tick) = make(lrc); m.receive(snap("S", 4.6)); await settle()
    let shownBefore = r.frames.filter { !$0.line.isEmpty }.map(\.line)
    for _ in 0..<5 {
        m.receive(snap("S", 4.6)); try? await Task.sleep(for: .milliseconds(300)); m.receive(snap("S", 4.6, paused: true))
    }
    let changes = zip(r.frames, r.frames.dropFirst()).filter { $0.line != $1.line && !$0.line.isEmpty }.count
    check(shownBefore.last == "line 0" && changes <= 1, "lines do not flip back and forth when play keeps failing")

    (m, r, tick) = make(lrc); m.receive(snap("S", 4.3)); await settle()
    let lineBefore = m.frame.line; try? await Task.sleep(for: .seconds(1))
    check(lineBefore == "line 0" && m.frame.line == "line 1", "the line changes on time without a new position report")
}
await modelChecks()
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)
