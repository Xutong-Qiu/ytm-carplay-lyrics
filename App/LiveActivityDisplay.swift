import ActivityKit
import UIKit

/// Shows the current line in a Live Activity (Lock Screen, Dynamic Island and CarPlay Dashboard).
@MainActor final class LiveActivityDisplay: LyricDisplay {
    private typealias Content = ActivityContent<LyricsActivityAttributes.ContentState>
    private var activity: Activity<LyricsActivityAttributes>?
    private var waiting: Content?
    private var sending = false
    private var lastProblem = ""
    var onEvent: (String) -> Void = { _ in }

    // How many updates iOS accepted since the last report, and how late.
    private var sentAt: [LyricsActivityAttributes.ContentState: Date] = [:]
    private var sent = 0, confirmed = 0, slowest = 0.0

    /// Clears leftovers from an earlier launch.
    func removeOld() {
        for old in Activity<LyricsActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private var isShowing: Bool { activity?.activityState == .active || activity?.activityState == .stale }

    func show(_ frame: LyricFrame) {
        // No song any more. In the background the empty card stays, because iOS would not let a new one start there.
        if frame.title.isEmpty, UIApplication.shared.applicationState != .background {
            if isShowing { Task { await end() } }
            return
        }
        let content = Content(
            state: .init(line: frame.line, next: frame.next, after: frame.after,
                         title: frame.title.isEmpty ? "跟唱" : frame.title, artist: frame.title.isEmpty ? "还没有在放歌" : frame.artist, playing: frame.playing),
            staleDate: frame.nextAt)
        if let activity, isShowing {
            waiting = content
            send(to: activity)
        } else if frame.playing {
            start(content)
        }
    }

    /// Starts the card again after a long pause. In the background iOS allows that only while a widget button's intent runs.
    func bringBack(_ frame: () -> LyricFrame) async {
        for _ in 0..<8 {
            guard !isShowing, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let now = frame()
            if now.playing { show(now) }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// Takes the card away, for when the music has stopped for good. Returns once it is gone.
    func end() async {
        waiting = nil
        guard let old = activity else { return }
        activity = nil
        await old.end(nil, dismissalPolicy: .immediate)
    }

    /// Takes the card away while the app is being closed: iOS gives no more time once this returns.
    nonisolated static func endNow() {
        let done = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            for old in Activity<LyricsActivityAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
    }

    func report() {
        if sent > 0 { onEvent(String(format: "卡片：发出 %d 次，系统收下 %d 次，最慢 %.1f 秒", sent, confirmed, slowest)) }
        sentAt = [:]
        (sent, confirmed, slowest) = (0, 0, 0)
    }

    /// One update at a time, always the newest, so an older line can never land after a newer one.
    private func send(to activity: Activity<LyricsActivityAttributes>) {
        guard !sending else { return }
        sending = true
        Task {
            while let content = waiting {
                waiting = nil
                sent += 1
                sentAt[content.state] = .now
                await activity.update(content)
            }
            sending = false
        }
    }

    private func start(_ content: Content) {
        do {
            let new = try Activity.request(attributes: LyricsActivityAttributes(), content: content, pushType: nil)
            activity = new
            lastProblem = ""
            Task { [weak self] in
                for await content in new.contentUpdates { self?.confirm(content.state) }
            }
        } catch {
            let text = "实时活动启动失败：\(error.localizedDescription)"
            if text != lastProblem { onEvent(text) }
            lastProblem = text
        }
    }

    private func confirm(_ state: LyricsActivityAttributes.ContentState) {
        guard let at = sentAt.removeValue(forKey: state) else { return }
        confirmed += 1
        slowest = max(slowest, Date.now.timeIntervalSince(at))
    }
}
