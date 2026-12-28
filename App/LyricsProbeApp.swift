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
        // Leftovers of a run that iOS ended without a word.
        display.removeOld()
        WidgetFeed.clear()
        display.onEvent = { model.note($0) }
        let widget = WidgetFeed()
        widget.onEvent = { model.note($0) }
        model.onSchedule = { widget.update($0) }
        model.onLineChange = { widget.lineChanged($0) }
        let keeper = BackgroundKeeper()
        keeper.onEvent = { model.note($0) }
        keeper.onIdle = { await display.end() }
        // Sent when the app is swiped away while it is running.
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: nil) { _ in
            WidgetFeed.clear()
            LiveActivityDisplay.endNow()
        }
        // The car or the headphones are gone, and iOS has paused the music.
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { player.outputLost() }
        }
        model.display = display
        let picks = PickFeed()
        player.onOpen = { WidgetFeed.opened() }
        player.onSnapshot = { model.receive($0); picks.receive($0) }
        PlayerRemote.run = { command in
            let starts = player.isOpen && !(command == .toggle && model.frame.playing)
            // An audio intent is the one moment iOS lets a background app take the sound output.
            // Not between two songs: the page still has it then, and iOS would pause the page.
            let silent = UIApplication.shared.applicationState == .background && !model.pageHasSound
            if starts { Self.prepareAudio(model, take: silent) }
            await player.run(command)
            if starts { await display.bringBack { model.frame } }
        }
        player.onEvent = { model.note($0) }
        _model = StateObject(wrappedValue: model)
        _player = StateObject(wrappedValue: player)
        _keeper = StateObject(wrappedValue: keeper)
        _picks = StateObject(wrappedValue: picks)
        self.display = display
        self.widget = widget
    }

    /// WebKit takes the sound output by itself when a song starts. If the app takes it as well while a song plays,
    /// iOS pauses that song about a second later, also the next one that has just started.
    private static func prepareAudio(_ model: ProbeModel, take: Bool = false) {
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playback)
            if take { try audio.setActive(true) }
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
            }
            .onChange(of: phase) { _, new in
                if new == .background {
                    display.report()
                    widget.report()
                    model.enteredBackground()
                }
                if new == .active {
                    Self.prepareAudio(model)
                    keeper.opened()
                    model.returnedToForeground()
                    display.report()
                    widget.report()
                }
            }
    }
}
