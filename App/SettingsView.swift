import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: ProbeModel
    @ObservedObject var player: WebPlayer
    @ObservedObject var keeper: BackgroundKeeper
    let picks: PickFeed
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { CarGuide() } label: { Label("把歌词放到车上", systemImage: "car") }
                    NavigationLink { PickChooser(picks: picks, player: player) } label: { Label("选歌组件里的歌", systemImage: "music.note.list") }
                    Toggle(isOn: $keeper.enabled) { Label("歌词准时换行", systemImage: "location") }
                } header: { Text("车上和锁屏") } footer: {
                    Text("放歌时用大致位置，iOS 才会及时更新锁屏和车上的歌词。位置不保存，也不发送。")
                }
                Section {
                    Picker(selection: Binding(get: { player.desktopPage }, set: { if $0 != player.desktopPage { player.togglePage() } })) {
                        Text("桌面版").tag(true)
                        Text("手机版").tag(false)
                    } label: { Label("页面版本", systemImage: "macwindow") }
                    Button { player.reload(); dismiss() } label: { Label("重新加载页面", systemImage: "arrow.clockwise") }
                } header: { Text("YouTube Music 页面") } footer: { Text("手机版在这个 App 里可能放不出歌。换版本或重新加载会停下正在放的歌。") }
                Section {
                    if let url = model.logURL {
                        ShareLink(item: url) { Label("发送诊断记录", systemImage: "square.and.arrow.up") }
                    }
                    Link(destination: URL(string: "https://lrclib.net")!) { Label("歌词来自 LRCLIB，缺的中文歌查酷狗音乐", systemImage: "text.quote") }
                    LabeledContent {
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    } label: { Label("版本", systemImage: "info.circle") }
                } header: { Text("关于") } footer: {
                    Text("诊断记录里有歌名和打开过的网站域名，没有账号信息。\n跟唱是个人项目，与 YouTube、LRCLIB 和酷狗无关。")
                }
            }
            .navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
        .tint(Color("AccentColor"))
    }
}

struct PickChooser: View {
    @ObservedObject var picks: PickFeed
    let player: WebPlayer
    @State private var mine: [Pick]?

    var body: some View {
        List {
            Section {
                if picks.list.pinned.isEmpty { Text("还没有固定的，组件先显示最近听的歌").foregroundStyle(.secondary) }
                ForEach(picks.list.pinned) { Label($0.title, systemImage: "pin.fill") }
                    .onDelete { rows in rows.map { picks.list.pinned[$0] }.forEach(picks.unpin) }
            } header: { Text("已固定") } footer: { Text("小号组件显示前 3 个。左滑可以移除。") }
            Section("正在放") {
                if let list = picks.currentList { add("歌单「\(list.title)」", list) }
                if let song = picks.current { add("这首「\(song.title)」", song) } else {
                    Text("先放一首歌").foregroundStyle(.secondary)
                }
            }
            Section("我的歌单") {
                if let mine {
                    if mine.isEmpty { Text("没读到歌单。可以先放歌单里的歌，再从上面固定。").foregroundStyle(.secondary) }
                    ForEach(mine) { add($0.title, $0) }
                } else { ProgressView() }
            }
        }
        .navigationTitle("选歌组件里的歌").navigationBarTitleDisplayMode(.inline)
        .task { mine = await player.playlists() }
    }

    private func add(_ title: String, _ pick: Pick) -> some View {
        var pinned = pick
        pinned.pinned = true
        let done = picks.list.pinned.contains { $0.id == pinned.id }
        return Button { picks.pin(pick) } label: {
            HStack {
                Text(title).foregroundStyle(.white)
                Spacer()
                Image(systemName: done ? "checkmark" : "pin").foregroundStyle(.amber)
            }
        }
        .disabled(done)
        .accessibilityLabel(done ? "\(title)，已固定" : "固定\(title)")
    }
}

struct CarGuide: View {
    var body: some View {
        List {
            Section {
                step(1, "手机连上车，等 CarPlay 出现")
                step(2, "打开手机的「设置」→「通用」→「CarPlay 车载」，点你的车")
                step(3, "点「小组件」，把「跟唱」的组件加进去")
                step(4, "回到这个 App 放歌，车上就会跟着换歌词")
            } footer: { Text("车上能放几个组件，要看车型。") }
            Section {
                part("text.quote", "歌词", "正在唱的一句和下一句")
                part("playpause.fill", "播放控制", "上一首、播放或暂停、下一首")
                part("music.note.list", "选歌", "固定的歌单和最近听的歌，点一下就放")
            } header: { Text("三个组件") } footer: { Text("按钮要触屏的车机才能点。上车前先在手机上打开一次这个 App，按钮才有用。") }
        }
        .navigationTitle("把歌词放到车上").navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Label { Text(text) } icon: { Text("\(number)").font(.headline.monospacedDigit()).foregroundStyle(.amber) }
    }

    private func part(_ icon: String, _ name: String, _ what: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(what).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: icon) }
    }
}

/// Shown once. It also says why iOS will ask for the location, before iOS does.
struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    LyricMark(size: 72).padding(.top, 48)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("跟唱").font(.largeTitle.bold())
                        Text("放 YouTube Music，歌词同步到锁屏和车上。").font(.title3).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 22) {
                        row("person.crop.circle", "先登录", "在页面右上角登录你的 YouTube Music 账号。锁屏后继续放歌，需要 Premium 会员。")
                        row("car", "放到车上", "在「设置」里看怎么把歌词、播放控制和选歌加到 CarPlay。")
                        row("location", "允许使用位置", "放第一首歌时 iOS 会问一次。有了它，锁屏和车上的歌词才会准时换行。位置不保存，也不发送。")
                    }
                }
                .padding(.horizontal, 32)
            }
            Button { dismiss() } label: {
                Text("开始听歌").font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 52)
                    .background(.amber, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 32).padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ink)
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon).font(.title2).foregroundStyle(.amber).frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
