import ActivityKit
import Foundation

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

    func show(_ frame: LyricFrame) {
        let content = Content(
            state: .init(line: frame.line, next: frame.next, after: frame.after,
                         title: frame.title, artist: frame.artist, playing: frame.playing),
            staleDate: frame.nextAt)
        if let activity, activity.activityState == .active || activity.activityState == .stale {
            waiting = content
            send(to: activity)
        } else if frame.playing {
            start(content)
        }
    }

    /// Takes the card away, for when the music has stopped for good.
    func end() {
        waiting = nil
        guard let old = activity else { return }
        activity = nil
        Task { await old.end(nil, dismissalPolicy: .immediate) }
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
