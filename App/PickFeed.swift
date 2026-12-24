import Foundation
import WidgetKit

/// Keeps the song picker widget filled: remembers what was played, and what the user pinned.
@MainActor final class PickFeed: ObservableObject {
    @Published private(set) var list = SharedStore.picks
    @Published private(set) var current: Pick?
    /// The playlist the current song plays from.
    @Published private(set) var currentList: Pick?

    func receive(_ s: PlayerSnapshot) {
        // A few seconds in, title and id belong to the same song, and skipped songs are left out.
        guard s.isPlaying, s.position > 8, !s.videoId.isEmpty, s.videoId != current?.videoId, !s.title.isEmpty else { return }
        let song = Pick(videoId: s.videoId, title: s.searchTitles[0], detail: s.artist)
        current = song
        // Once a playlist runs out, YouTube plays a mix made from it, whose id only adds this prefix.
        let listId = s.listId.hasPrefix("RDAMPL") ? String(s.listId.dropFirst(6)) : s.listId
        currentList = listId.isEmpty || s.listTitle.isEmpty ? nil : Pick(listId: listId, title: s.listTitle)
        change { $0.played(song) }
    }

    func pin(_ pick: Pick) { change { $0.pin(pick) } }
    func unpin(_ pick: Pick) { change { $0.unpin(pick) } }

    private func change(_ edit: (inout PickList) -> Void) {
        var new = list
        edit(&new)
        guard new != list else { return }
        list = new
        SharedStore.picks = new
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.picksKind)
    }
}
