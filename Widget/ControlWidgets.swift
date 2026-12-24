import AppIntents
import SwiftUI
import WidgetKit

struct NowPlayingEntry: TimelineEntry {
    var date = Date.now
    var title = ""
    var artist = ""
    var playing = false
    var appOpen = true
    var picks: [Pick] = []
}

struct NowPlayingProvider: TimelineProvider {
    private static let example = NowPlayingEntry(
        title: "歌名", artist: "歌手", playing: true,
        picks: ["开车歌单", "最近听的歌", "另一首歌", "再一首歌"].enumerated().map { Pick(videoId: "\($0)", title: $1) })

    func placeholder(in context: Context) -> NowPlayingEntry { Self.example }
    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(context.isPreview ? Self.example : entry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        completion(Timeline(entries: [entry()], policy: .never))
    }
    private func entry() -> NowPlayingEntry {
        let s = SharedStore.schedule
        return NowPlayingEntry(title: s?.title ?? "", artist: s?.artist ?? "", playing: s?.playing ?? false,
                               appOpen: SharedStore.appOpen, picks: SharedStore.picks.shown)
    }
}

/// Song name with previous, play or pause, and next. The buttons work in cars with a touchscreen.
struct ControlsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.controlsKind, provider: NowPlayingProvider()) {
            ControlsView(entry: $0).containerBackground(.ink, for: .widget)
        }
        .configurationDisplayName("播放控制")
        .description("上一首、播放或暂停、下一首。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct ControlsView: View {
    let entry: NowPlayingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.title.isEmpty ? "没有在放歌" : entry.title).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
            Text(entry.title.isEmpty ? (entry.appOpen ? "放一首歌就会显示" : "先在手机上打开跟唱") : entry.artist)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                button(PreviousSongIntent(), "backward.fill", "上一首", .title3)
                button(PlayPauseIntent(), entry.playing ? "pause.fill" : "play.fill", entry.playing ? "暂停" : "播放", .largeTitle)
                    .foregroundStyle(.amber).widgetAccentable()
                button(NextSongIntent(), "forward.fill", "下一首", .title3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func button(_ intent: some AppIntent, _ icon: String, _ name: String, _ font: Font) -> some View {
        Button(intent: intent) {
            Image(systemName: icon).font(font).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

/// Pinned playlists and recent songs; a tap starts one.
struct PicksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedStore.picksKind, provider: NowPlayingProvider()) {
            PicksView(entry: $0).containerBackground(.ink, for: .widget)
        }
            .configurationDisplayName("选歌")
            .description("固定的歌单和最近听的歌，点一下就放。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PicksView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowPlayingEntry

    var body: some View {
        let columns = family == .systemSmall ? 1 : 2
        let picks = Array(entry.picks.prefix(3 * columns))
        Group {
            if picks.isEmpty || !entry.appOpen {
                Text(entry.appOpen ? "在手机上放几首歌，这里就会出现" : "先在手机上打开跟唱，再从这里选歌").font(.footnote).foregroundStyle(.secondary)
            } else {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(0..<3, id: \.self) { row in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { column in
                                let i = row * columns + column
                                if i < picks.count { button(picks[i]) } else { Color.clear }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func button(_ pick: Pick) -> some View {
        Button(intent: PlayPickIntent(pick)) {
            HStack(spacing: 6) {
                Image(systemName: pick.pinned ? "pin.fill" : "music.note").font(.caption2)
                    .foregroundStyle(pick.pinned ? AnyShapeStyle(.amber) : AnyShapeStyle(.secondary)).widgetAccentable(pick.pinned).frame(width: 14)
                Text(pick.title).font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
