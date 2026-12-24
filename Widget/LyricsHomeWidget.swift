import SwiftUI
import WidgetKit

struct LyricsEntry: TimelineEntry {
    let date: Date
    var line = ""
    var next = ""
    var title = "跟唱"
    var artist = ""
}

struct LyricsProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricsEntry {
        LyricsEntry(date: .now, line: "正在唱的这一句", next: "下一句", title: "歌名", artist: "歌手")
    }

    func getSnapshot(in context: Context, completion: @escaping (LyricsEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries()[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricsEntry>) -> Void) {
        SharedStore.rebuilt()
        // The app asks for a rebuild at every line, because CarPlay did not step through entries seconds apart.
        // The few entries ahead keep the lines moving where iOS does step through them; a short list builds faster.
        let list = entries()
        completion(Timeline(entries: list, policy: list.count > 1 ? .atEnd : .never))
    }

    private func entries() -> [LyricsEntry] {
        guard let s = SharedStore.schedule else { return [LyricsEntry(date: .now, next: "在手机上打开跟唱，放一首歌")] }
        return s.entries(from: .now, limit: 12).map {
            LyricsEntry(date: $0.date, line: $0.line, next: $0.next, title: s.title, artist: s.artist)
        }
    }
}

/// The small size is the one CarPlay shows.
struct LyricsHomeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.widgetKind, provider: LyricsProvider()) {
            LyricsWidgetView(entry: $0).containerBackground(.ink, for: .widget)
        }
        .configurationDisplayName("歌词")
        .description("跟着歌曲显示当前和下一句歌词，可以放到 CarPlay。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LyricsWidgetView: View {
    let entry: LyricsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.artist.isEmpty ? entry.title : "\(entry.title) · \(entry.artist)")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            Text(entry.line.isEmpty ? "♪" : entry.line)
                .font(.title3.bold()).foregroundStyle(.amber).widgetAccentable().lineLimit(3).minimumScaleFactor(0.6)
            if !entry.next.isEmpty {
                Text(entry.next).font(.footnote).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
