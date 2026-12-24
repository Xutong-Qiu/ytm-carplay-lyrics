import SwiftUI

/// The YouTube Music page with the lyrics below it. A tap on the lyrics opens them over the whole screen.
struct ContentView: View {
    @ObservedObject var model: ProbeModel
    @ObservedObject var player: WebPlayer
    @ObservedObject var keeper: BackgroundKeeper
    @ObservedObject var picks: PickFeed
    @AppStorage("welcomed") private var welcomed = false
    @State private var showsLyrics = false
    @State private var showsSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The lyrics lie on top of the page, not in a cover of their own: a cover takes the page off the screen,
        // and YouTube stops the music once its page is hidden.
        ZStack {
            VStack(spacing: 0) {
                WebPlayerView(player: player)
                LyricBar(model: model, open: { show(true) }, settings: { showsSettings = true })
            }
            .accessibilityHidden(showsLyrics)
            if showsLyrics {
                LyricsScreen(model: model, run: { command in Task { await player.run(command) } }, close: { show(false) })
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
            }
        }
        .background(.black)
        .tint(Color("AccentColor"))
        .sheet(isPresented: $showsSettings) { SettingsView(model: model, player: player, keeper: keeper, picks: picks) }
        .sheet(isPresented: Binding(get: { !welcomed }, set: { if !$0 { welcomed = true } })) { WelcomeView() }
        #if DEBUG
        // Launched with `-showLyrics YES`, opens the lyrics after 12 seconds, so that can be tested over the cable.
        .task {
            guard UserDefaults.standard.bool(forKey: "showLyrics") else { return }
            try? await Task.sleep(for: .seconds(12))
            show(true)
        }
        #endif
    }

    private func show(_ on: Bool) {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.4, bounce: 0.1)) { showsLyrics = on }
    }
}

/// What to say when there is no line to show.
extension ProbeModel {
    var lyricMessage: String {
        switch lyricState {
        case .idle: "放一首歌，歌词会出现在这里"
        case .searching: "正在找歌词…"
        case .found: ""
        case .missing: "这首歌没有逐句歌词"
        case .failed: "网络不好，歌词还没加载出来"
        }
    }
}

struct LyricBar: View {
    @ObservedObject var model: ProbeModel
    let open: () -> Void
    let settings: () -> Void
    /// A fixed height, or the page above would change its size with every line.
    @ScaledMetric(relativeTo: .headline) private var height = 68

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        if model.lyricState == .found {
                            Text(model.frame.line.isEmpty ? "♪" : model.frame.line).font(.headline).foregroundStyle(.amber)
                            Text(model.frame.next.isEmpty ? " " : model.frame.next).font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Text(model.frame.title.isEmpty ? "还没有在放歌" : model.frame.title).font(.headline)
                            Text(model.lyricMessage).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                .frame(maxHeight: .infinity)
                .padding(.leading, 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("打开全屏歌词")
            Button(action: settings) {
                Image(systemName: "gearshape").font(.title3).foregroundStyle(.secondary)
                    .frame(width: 60).frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("设置")
        }
        .frame(height: height)
        .background(.ink)
    }
}
