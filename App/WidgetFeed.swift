import Foundation
import WidgetKit

/// Hands the song's schedule to the widget, and asks iOS to rebuild it at every line.
/// Apple does not count these rebuilds against the daily limit while the app is open, plays audio or uses location.
@MainActor final class WidgetFeed {
    var onEvent: (String) -> Void = { _ in }
    private var scheduleTask: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var lastReload = Date.distantPast
    private var requests = 0
    private var shownState = ""

    func update(_ schedule: LyricSchedule) {
        scheduleTask?.cancel()
        scheduleTask = Task {
            // Locking the screen pauses and resumes a video within a moment; wait for the dust to settle.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            SharedStore.schedule = schedule.title.isEmpty ? nil : schedule
            reload()
            let state = "\(schedule.title)\u{1F}\(schedule.playing)"
            if state != shownState { WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.controlsKind) }
            shownState = state
        }
    }

    func lineChanged(_ schedule: LyricSchedule) {
        SharedStore.schedule = schedule
        reload()
    }

    /// At most one rebuild a second; a line that comes sooner is picked up by the next one.
    private func reload() {
        guard reloadTask == nil else { return }
        reloadTask = Task {
            let wait = lastReload.addingTimeInterval(1).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            reloadTask = nil
            lastReload = .now
            requests += 1
            SharedStore.requestedAt = Date.now.timeIntervalSinceReferenceDate
            WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
        }
    }

    /// The app is quitting, or has just started: nothing plays, and the buttons do nothing until the page is there.
    nonisolated static func clear() {
        SharedStore.schedule = nil
        SharedStore.appOpen = false
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The page is there now, so the buttons work.
    static func opened() {
        SharedStore.appOpen = true
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.controlsKind)
        WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.picksKind)
    }

    func report() {
        if requests > 0 {
            onEvent(String(format: "组件：要求重排 %d 次，系统执行 %d 次，最慢 %.1f 秒", requests, SharedStore.rebuilds, SharedStore.slowest))
        }
        requests = 0
        SharedStore.rebuilds = 0
        SharedStore.slowest = 0
    }
}
