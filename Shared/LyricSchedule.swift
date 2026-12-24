import Foundation

/// The whole song's lines with their times, handed from the app to the widget.
/// The widget then changes lines by itself, without an update per line.
struct LyricSchedule: Codable, Equatable {
    struct Line: Codable, Equatable {
        let time: Double
        let text: String
    }
    struct Entry: Equatable {
        let date: Date
        let line: String
        let next: String
    }

    var title = ""
    var artist = ""
    var lines: [Line] = []
    /// The song was at `anchorPosition` at `anchorDate`.
    var anchorDate = Date.distantPast
    var anchorPosition = 0.0
    /// 0 while an ad plays: the music goes on, but the words wait.
    var rate = 1.0
    var playing = false

    func position(at date: Date) -> Double {
        playing ? anchorPosition + date.timeIntervalSince(anchorDate) * rate : anchorPosition
    }

    /// True if the widget is already showing the right thing at the right time.
    func stillHolds(for new: LyricSchedule) -> Bool {
        title == new.title && artist == new.artist && playing == new.playing && rate == new.rate && lines == new.lines
            && abs(position(at: new.anchorDate) - new.anchorPosition) < 0.6
    }

    func entries(from now: Date, limit: Int = .max) -> [Entry] {
        let position = position(at: now)
        // A line due within a moment counts as current, or a rebuild made just too early would keep the old line.
        let current = lines.lastIndex { $0.time <= position + 0.3 }
        func entry(_ i: Int?, _ date: Date) -> Entry {
            let rest = lines[((i ?? -1) + 1)...]
            return Entry(date: date, line: i.map { lines[$0].text } ?? "", next: rest.first { !$0.text.isEmpty }?.text ?? "")
        }
        var out = [entry(current, now)]
        guard playing, rate > 0 else { return out }
        for i in lines.indices.dropFirst((current ?? -1) + 1).prefix(limit - 1) {
            out.append(entry(i, now.addingTimeInterval((lines[i].time - position) / max(rate, 0.25))))
        }
        return out
    }
}

/// Storage both the app and the widget can read.
enum SharedStore {
    static let widgetKind = "LyricsWidget"
    static let controlsKind = "ControlsWidget"
    static let picksKind = "PicksWidget"
    private static let defaults = UserDefaults(suiteName: Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String)

    static var schedule: LyricSchedule? {
        get { defaults?.data(forKey: "schedule").flatMap { try? JSONDecoder().decode(LyricSchedule.self, from: $0) } }
        set { defaults?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "schedule") }
    }
    static var picks: PickList {
        get { defaults?.data(forKey: "picks").flatMap { try? JSONDecoder().decode(PickList.self, from: $0) } ?? PickList() }
        set { defaults?.set(try? JSONEncoder().encode(newValue), forKey: "picks") }
    }
    /// Whether the app runs with its page, without which the buttons cannot do anything.
    static var appOpen: Bool {
        get { defaults?.bool(forKey: "appOpen") ?? false }
        set { defaults?.set(newValue, forKey: "appOpen") }
    }
    /// How often iOS really let the widget rebuild, and how long after the request. The app reports and resets them.
    static var rebuilds: Int {
        get { defaults?.integer(forKey: "rebuilds") ?? 0 }
        set { defaults?.set(newValue, forKey: "rebuilds") }
    }
    static var slowest: Double {
        get { defaults?.double(forKey: "slowest") ?? 0 }
        set { defaults?.set(newValue, forKey: "slowest") }
    }
    /// When the app last asked for a rebuild; 0 once the widget has answered.
    static var requestedAt: Double {
        get { defaults?.double(forKey: "requestedAt") ?? 0 }
        set { defaults?.set(newValue, forKey: "requestedAt") }
    }
    static func rebuilt() {
        rebuilds += 1
        if requestedAt > 0 { slowest = max(slowest, Date.now.timeIntervalSinceReferenceDate - requestedAt) }
        requestedAt = 0
    }
}
