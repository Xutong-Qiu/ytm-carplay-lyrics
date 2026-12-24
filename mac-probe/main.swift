// Mac test harness: loads the real YouTube Music page in WebKit and prints what probe.js reads.
import AppKit
import WebKit

let args = CommandLine.arguments
let root = URL(fileURLWithPath: args[1]), target = URL(string: args[2])!, seconds = Double(args[3])!, shot = args[4]
let desktop = args.count > 5 && args[5] == "desktop"
let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

@MainActor final class Harness: NSObject, WKScriptMessageHandler, WKNavigationDelegate, LyricDisplay {
    var web: WKWebView!, window: NSWindow!
    let model = ProbeModel()
    var status = "", position = 0.0, lastPrint = 0.0, count = 0
    func start() {
        model.display = self
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.mediaTypesRequiringUserActionForPlayback = []
        let js = try! String(contentsOf: root.appendingPathComponent("Core/probe.js"), encoding: .utf8)
        c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.userContentController.add(self, name: "probe")
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: desktop ? 1100 : 402, height: 780), configuration: c)
        web.customUserAgent = desktop ? desktopUA : mobileUA
        web.navigationDelegate = self
        window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "YT Music probe"; window.contentView = web; window.orderFront(nil)
        web.load(URLRequest(url: target))
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            self.web.evaluateJavaScript("document.querySelectorAll('video').forEach(v=>v.muted=true)")
        }
        for t in [8.0, 13, 18] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { self.pressPlay(t) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds - 6) { print("hiding the window"); self.window.orderOut(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { self.finish() }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { print("loaded:", w.url?.host ?? "", w.url?.path ?? "", "|", w.title ?? "") }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { print("fail:", e.localizedDescription) }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        if let t = PlayerSnapshot.trace(m.body) { print("  ·", t) }
        guard let s = PlayerSnapshot(message: m.body) else { return }
        count += 1
        let now = Date().timeIntervalSince1970
        if now - lastPrint > 4 {
            lastPrint = now
            print(String(format: "[%@] '%@' / '%@' pos=%.1f dur=%.1f paused=%d ad=%d login=%@", s.source, s.title, s.artist, s.position, s.duration, s.paused ? 1 : 0, s.ad ? 1 : 0, "\(s.loggedIn as Any)"))
        }
        position = s.position
        model.receive(s)
        if model.lyricStatus != status { status = model.lyricStatus; print("status:", model.frame.title, "|", status) }
    }
    func show(_ f: LyricFrame) {
        print(String(format: "   shown at %.1fs: line of %d chars, playing=%d", position, f.line.count, f.playing ? 1 : 0))
    }
    /// Stands in for the user's tap on the play button.
    func pressPlay(_ t: Double) {
        web.evaluateJavaScript("""
        (function(){var v=document.querySelector('video'), p=document.querySelector('#movie_player');
        var before='paused='+(v&&v.paused)+' ready='+(v&&v.readyState)+' err='+(v&&v.error&&v.error.code)+' vis='+document.visibilityState+' state='+(p&&p.getPlayerState&&p.getPlayerState())+' HL='+(window.ytcfg&&ytcfg.get('HL'))+' bar='+((document.querySelector('ytmusic-player-bar .title')||{}).textContent);
        if(v&&v.paused){ if(p&&p.playVideo) p.playVideo(); else v.play(); } var d=v&&v.duration; if(p&&p.seekTo&&!document.querySelector('.ad-showing')&&d>60&&v.currentTime<28&&!window.__sought){window.__sought=1;p.seekTo(30,true);} return before;})()
        """) { r, e in print("play@\(Int(t))s:", r ?? "nil", e?.localizedDescription ?? "") }
    }
    func finish() {
        web.takeSnapshot(with: nil) { img, _ in
            if let t = img?.tiffRepresentation, let p = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) {
                try? p.write(to: URL(fileURLWithPath: shot))
            }
            print("messages:", self.count, "final url host:", self.web.url?.host ?? ""); exit(0)
        }
    }
}
setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let h = MainActor.assumeIsolated { let h = Harness(); h.start(); return h }
app.run()
