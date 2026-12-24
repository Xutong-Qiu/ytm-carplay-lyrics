import ActivityKit
import SwiftUI
import WidgetKit

@main struct LyricsWidgetBundle: WidgetBundle {
    var body: some Widget {
        LyricsHomeWidget()
        ControlsWidget()
        PicksWidget()
        LyricsLiveActivity()
    }
}

struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LyricsCard(state: context.state, overdue: context.isStale)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { LyricsCard(state: context.state, overdue: context.isStale) }
            } compactLeading: {
                Image(systemName: "music.note").foregroundStyle(.amber)
            } compactTrailing: {
                Text(context.state.line.isEmpty ? "♪" : context.state.line).lineLimit(1).frame(maxWidth: 80)
            } minimal: {
                Image(systemName: "music.note").foregroundStyle(.amber)
            }
        }
        // The small family is the one CarPlay Dashboard uses.
        .supplementalActivityFamilies([.small])
    }
}

struct LyricsCard: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsActivityAttributes.ContentState
    /// The next line is due but its update has not arrived, so move on without it.
    let overdue: Bool

    private var line: String { overdue && !state.next.isEmpty ? state.next : state.line }
    private var next: String { overdue ? state.after : state.next }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if family != .small {
                Text("\(state.title) · \(state.artist)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(line.isEmpty ? (state.playing ? "♪" : state.title) : line)
                .font(.headline).foregroundStyle(line.isEmpty ? AnyShapeStyle(.primary) : AnyShapeStyle(.amber)).lineLimit(2).minimumScaleFactor(0.7)
            if !next.isEmpty {
                Text(next).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(family == .small ? 8 : 16)
    }
}
