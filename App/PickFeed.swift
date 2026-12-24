import SwiftUI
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

struct PickChooser: View {
    @ObservedObject var picks: PickFeed
    let player: WebPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var mine: [Pick]?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if picks.list.pinned.isEmpty { Text("还没有固定的，先显示最近听的歌").foregroundStyle(.secondary) }
                    ForEach(picks.list.pinned) { Label($0.title, systemImage: "pin.fill") }
                        .onDelete { rows in rows.map { picks.list.pinned[$0] }.forEach(picks.unpin) }
                } header: { Text("已固定") } footer: { Text("小号组件显示前 3 个，左滑可以移除。") }
                Section("正在放") {
                    if let list = picks.currentList { Button("固定歌单「\(list.title)」") { picks.pin(list) } }
                    if let song = picks.current { Button("固定这首「\(song.title)」") { picks.pin(song) } } else {
                        Text("先放一首歌").foregroundStyle(.secondary)
                    }
                }
                Section("我的歌单") {
                    if let mine {
                        if mine.isEmpty { Text("没读到歌单。可以先放歌单里的歌，再从上面固定。").foregroundStyle(.secondary) }
                        ForEach(mine) { list in Button(list.title) { picks.pin(list) } }
                    } else { ProgressView() }
                }
            }
            .navigationTitle("选歌组件").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .task { mine = await player.playlists() }
        }
    }
}
