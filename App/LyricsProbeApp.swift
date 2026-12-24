import AVFoundation
import SwiftUI

@main struct LyricsProbeApp: App {
    @StateObject private var model: ProbeModel
    @StateObject private var player: WebPlayer
    @Environment(\.scenePhase) private var phase
    @StateObject private var keeper: BackgroundKeeper
    private let display: LiveActivityDisplay
    private let widget: WidgetFeed
    @StateObject private var picks: PickFeed

    init() {
        let model = ProbeModel(logURL: URL.documentsDirectory.appending(path: "test-log.txt"))
        let player = WebPlayer()
        let display = LiveActivityDisplay()
        display.removeOld()
        display.onEvent = { model.note($0) }
        let widget = WidgetFeed()
        widget.onEvent = { model.note($0) }
        model.onSchedule = { widget.update($0) }
        model.onLineChange = { widget.lineChanged($0) }
        let keeper = BackgroundKeeper()
        keeper.onEvent = { model.note($0) }
        keeper.onIdle = { display.end() }
        // Sent when the app is swiped away while it is running.
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            WidgetFeed.clear()
            LiveActivityDisplay.endNow()
        }
        model.display = display
        let picks = PickFeed()
        player.onSnapshot = { model.receive($0); picks.receive($0) }
        PlayerRemote.run = { command in
            // An audio intent is the one moment iOS lets a background app take the sound output.
            Self.activateAudio(model)
            await player.run(command)
        }
        player.onEvent = { model.note($0) }
        _model = StateObject(wrappedValue: model)
        _player = StateObject(wrappedValue: player)
        _keeper = StateObject(wrappedValue: keeper)
        _picks = StateObject(wrappedValue: picks)
        self.display = display
        self.widget = widget
    }

    /// iOS refuses this while the app is still launching, so it runs once the app is active and when a song starts.
    private static func activateAudio(_ model: ProbeModel) {
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playback)
            try audio.setActive(true)
        } catch {
            model.note("音频设置失败：\(error.localizedDescription) (\((error as NSError).code))")
        }
    }

    var body: some Scene {
        WindowGroup { ContentView(model: model, player: player, keeper: keeper, picks: picks) }
            // Keeps the phone awake in the car, so the page can stay open while CarPlay shows the lyrics.
            .onChange(of: model.frame.playing) { _, playing in
                UIApplication.shared.isIdleTimerDisabled = playing
                keeper.playing(playing)
                // In the background iOS refuses this, and WebKit already holds the audio.
                if playing, phase == .active { Self.activateAudio(model) }
            }
            .onChange(of: phase) { _, new in
                if new == .background {
                    display.report()
                    widget.report()
                    model.enteredBackground()
                }
                if new == .active {
                    Self.activateAudio(model)
                    model.returnedToForeground()
                    display.report()
                    widget.report()
                }
            }
    }
}

struct ContentView: View {
    @ObservedObject var model: ProbeModel
    @ObservedObject var player: WebPlayer
    @ObservedObject var keeper: BackgroundKeeper
    @ObservedObject var picks: PickFeed
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                result("登录", model.login)
                result("后台播放", model.background)
                result("后台歌词", model.updates)
                Spacer()
                Menu {
                    Button(player.desktopPage ? "换成手机版页面" : "换成桌面版页面") { player.togglePage() }
                    Toggle("锁屏歌词流畅模式（用定位）", isOn: $keeper.enabled)
                    Button("选歌组件里放什么") { choosing = true }
                    Button("返回上一页") { player.goBack() }
                    Button("重新加载") { player.reload() }
                    if let url = model.logURL { ShareLink("发送测试记录", item: url) }
                } label: { Image(systemName: "ellipsis.circle").font(.title2) }
            }
            .padding(.horizontal).padding(.vertical, 8)
            WebPlayerView(player: player)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.frame.line.isEmpty ? "♪" : model.frame.line).font(.headline)
                Text(model.lyricStatus).font(.caption).foregroundStyle(.secondary)
                if !model.lastRun.isEmpty { Text(model.lastRun).font(.caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .sheet(isPresented: $choosing) { PickChooser(picks: picks, player: player) }
    }

    private func result(_ name: String, _ verdict: ProbeModel.Verdict) -> some View {
        VStack(alignment: .leading) {
            Text(name).font(.caption2).foregroundStyle(.secondary)
            Text(verdict.rawValue).font(.caption.bold())
                .foregroundStyle(verdict == .pass ? .green : verdict == .fail ? .red : .primary)
        }
    }
}
