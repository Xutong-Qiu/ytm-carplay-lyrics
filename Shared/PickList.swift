import Foundation

/// A song or playlist the user can start from the widget.
struct Pick: Codable, Hashable, Identifiable {
    var videoId = ""
    var listId = ""
    var title = ""
    var detail = ""
    var pinned = false
    /// A playlist counts as one pick, whichever of its songs was playing.
    var id: String { pinned && !listId.isEmpty ? listId : videoId }
}

/// What the song picker widget offers: pinned playlists and songs first, then what was played last.
struct PickList: Codable, Equatable {
    var pinned: [Pick] = []
    var recent: [Pick] = []

    var shown: [Pick] { pinned + recent.filter { song in !pinned.contains { $0.listId.isEmpty && $0.videoId == song.videoId } } }

    mutating func played(_ song: Pick) {
        guard !song.videoId.isEmpty, !song.title.isEmpty else { return }
        recent.removeAll { $0.videoId == song.videoId }
        recent.insert(song, at: 0)
        recent = Array(recent.prefix(12))
    }

    mutating func pin(_ pick: Pick) {
        var new = pick
        new.pinned = true
        guard !new.id.isEmpty, !new.title.isEmpty else { return }
        pinned.removeAll { $0.id == new.id }
        pinned.append(new)
    }

    mutating func unpin(_ pick: Pick) { pinned.removeAll { $0.id == pick.id } }
}
