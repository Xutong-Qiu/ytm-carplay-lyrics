import SwiftUI
import WebKit

/// Holds the one web view that plays YouTube Music. The sign-in stays in this app's own WebKit storage.
@MainActor final class WebPlayer: NSObject, ObservableObject {
    static let home = URL(string: "https://music.youtube.com/")!

    /// The desktop page is the default: the mobile one did not play songs in this app.
    @Published private(set) var desktopPage = UserDefaults.standard.object(forKey: "desktopPage") as? Bool ?? true
    private var view: WKWebView?
    var onSnapshot: (PlayerSnapshot) -> Void = { _ in }
    var onEvent: (String) -> Void = { _ in }
    var onOpen: () -> Void = {}
    /// Without a window there is no page, for example when a widget button started the app in the background.
    var isOpen: Bool { view != nil }

    /// Call only once a window is on screen. A web view made earlier (say in `App.init`) has gesture
    /// recognizers UIKit never registered, and the app aborts in `_delayTouchesForEvent:` on a tap.
    func attach(to host: UIView) {
        let isNew = view == nil
        let web = view ?? makeView()
        view = web
        if isNew { onOpen() }
        guard web.superview !== host else { return }
        web.frame = host.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(web)
    }

    private func makeView() -> WKWebView {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        for js in [Self.premium(), Self.bundled("controls"), Self.script()].compactMap({ $0 }) {
            c.userContentController.addUserScript(
                WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        // On iOS a tap first counts as pointing with a mouse, and is dropped when anything to tap appears on the page meanwhile.
        // WebKit has no public switch for this.
        if c.preferences.responds(to: NSSelectorFromString("_setContentChangeObserverEnabled:")) {
            c.preferences.setValue(false, forKey: "contentChangeObserverEnabled")
        }
        let view = WKWebView(frame: .zero, configuration: c)
        c.userContentController.add(self, name: "probe")
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.navigationDelegate = self
        view.uiDelegate = self
        view.load(URLRequest(url: Self.startPage()))
        return view
    }

    /// With `PREMIUM = YES` in Local.xcconfig the page script need not find out first whether the account is a Premium one.
    private static func premium() -> String? {
        Bundle.main.object(forInfoDictionaryKey: "Premium") as? String == "YES" ? "window.__lyricProbePremium = true;" : nil
    }

    /// Debug builds launched with `-devScript YES` use Documents/probe.js, so the script can be changed over the cable.
    private static func script() -> String? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "devScript"),
           let js = try? String(contentsOf: .documentsDirectory.appending(path: "probe.js"), encoding: .utf8) { return js }
        #endif
        return bundled("probe")
    }

    private static func bundled(_ name: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// Debug builds can open one song directly: launch with `-startURL https://music.youtube.com/watch?v=…`.
    private static func startPage() -> URL {
        #if DEBUG
        if let text = UserDefaults.standard.string(forKey: "startURL"), let url = URL(string: text),
           url.scheme == "https", url.host == "music.youtube.com" { return url }
        #endif
        return home
    }

    func reload() { view?.reload() }

    /// The car or the headphones are gone. Tells the page not to play on through the phone.
    func outputLost() {
        onEvent("声音输出断开了")
        view?.evaluateJavaScript("window.__lyricProbeOutputLost && window.__lyricProbeOutputLost()")
    }

    /// The page with the player is gone, and the next one says nothing until it has a player of its own.
    private func playerGone() {
        if let empty = PlayerSnapshot(message: ["source": "gone"]) { onSnapshot(empty) }
    }

    /// WebKit treats a script run from here as a tap, so it may start a song in the background.
    private func evaluate(_ script: String) async -> Any? {
        guard let view else { return nil }
        return await withCheckedContinuation { done in
            view.evaluateJavaScript(script) { result, _ in done.resume(returning: result) }
        }
    }

    private func send(_ command: String, _ arguments: [String] = []) async -> String? {
        guard let data = try? JSONEncoder().encode(arguments), let list = String(data: data, encoding: .utf8) else { return nil }
        return await evaluate("window.__lyricProbeCommand && window.__lyricProbeCommand('\(command)', \(list))") as? String
    }

    func run(_ command: PlayerCommand) async {
        let result: String?
        switch command {
        case .previous: result = await send("previous")
        case .toggle: result = await send("toggle")
        case .next: result = await send("next")
        case .play(let videoId, let listId): result = await send("play", [videoId, listId])
        }
        onEvent("按钮 \(command.name)：\(result ?? (view == nil ? "App 还没打开" : "没有回应"))")
        // The widget is rebuilt as soon as this returns; let the page report its new state first.
        try? await Task.sleep(for: .milliseconds(800))
    }

    func playlists() async -> [Pick] {
        (await evaluate("window.__lyricProbeControls && window.__lyricProbeControls.playlists()") as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["listId"] as? String, let title = d["title"] as? String, !id.isEmpty, !title.isEmpty else { return nil }
            return Pick(listId: id, title: title, pinned: true)
        }
    }
    func togglePage() {
        desktopPage.toggle()
        UserDefaults.standard.set(desktopPage, forKey: "desktopPage")
        onEvent(desktopPage ? "切到桌面版页面" : "切到手机版页面")
        view?.load(URLRequest(url: Self.home))
    }
}

extension WebPlayer: WKScriptMessageHandler {
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.securityOrigin.host == "music.youtube.com" else { return }
        if (message.body as? [String: Any])?["source"] as? String == "nudge" {
            // WebKit treats a script run from here as a tap, so it may start a song in the background.
            view?.evaluateJavaScript("window.__lyricProbeResume()") { [weak self] result, _ in
                self?.onEvent("没有自动放下一首，帮它点了一下：\(result as? String ?? "没成功")")
            }
            return
        }
        if let trace = PlayerSnapshot.trace(message.body) { onEvent("  · " + trace) }
        guard let snapshot = PlayerSnapshot(message: message.body) else { return }
        onSnapshot(snapshot)
    }
}

extension WebPlayer: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        // The sign-in page always uses the mobile layout.
        let isPlayer = action.request.url?.host == "music.youtube.com"
        preferences.preferredContentMode = desktopPage && isPlayer ? .desktop : .mobile
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { playerGone() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Host only: sign-in URLs can hold account details.
        onEvent("打开了 \(webView.url?.host ?? "?")")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onEvent("网页进程被系统结束，重新加载")
        playerGone()
        webView.reload()
    }

    /// Opens pop-up pages in the same view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        webView.load(action.request)
        return nil
    }
}

struct WebPlayerView: UIViewRepresentable {
    let player: WebPlayer
    func makeUIView(context: Context) -> HostView { HostView(player: player) }
    func updateUIView(_ view: HostView, context: Context) {}

    final class HostView: UIView {
        private let player: WebPlayer
        init(player: WebPlayer) {
            self.player = player
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { player.attach(to: self) }
        }
    }
}
