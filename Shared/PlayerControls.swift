import AppIntents
import Foundation

enum PlayerCommand: Equatable {
    case previous, toggle, next
    case play(videoId: String, listId: String)

    var name: String {
        switch self {
        case .previous: "上一首"
        case .toggle: "播放或暂停"
        case .next: "下一首"
        case .play: "选歌"
        }
    }
}

/// The app sets this. The intents below run inside the app, because they are audio playback intents.
/// Being Live Activity intents too, they may start the card again while the app is in the background.
@MainActor enum PlayerRemote {
    static var run: ((PlayerCommand) async -> Void)?
}

struct PreviousSongIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "上一首"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await PlayerRemote.run?(.previous); return .result() }
}

struct PlayPauseIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "播放或暂停"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await PlayerRemote.run?(.toggle); return .result() }
}

struct NextSongIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "下一首"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult { await PlayerRemote.run?(.next); return .result() }
}

struct PlayPickIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "放这首歌"
    static let isDiscoverable = false
    @Parameter(title: "歌曲") var videoId: String
    @Parameter(title: "歌单") var listId: String
    init() {}
    init(_ pick: Pick) { videoId = pick.videoId; listId = pick.listId }
    func perform() async throws -> some IntentResult {
        await PlayerRemote.run?(.play(videoId: videoId, listId: listId))
        return .result()
    }
}
