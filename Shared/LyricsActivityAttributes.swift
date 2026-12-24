import ActivityKit
import Foundation

/// Shared by the app and the widget extension.
struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var line: String
        var next: String
        /// The line after `next`, for when iOS drops an update and the card has to move on by itself.
        var after: String
        var title: String
        var artist: String
        var playing: Bool
    }
}
