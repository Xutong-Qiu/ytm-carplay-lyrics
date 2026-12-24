import CoreLocation
import UIKit

/// iOS drops most Live Activity updates from an app that is in the background only because it plays audio.
/// An app that also uses location is let through, so coarse location runs while a song plays.
/// The locations themselves are ignored: never stored, logged or sent.
@MainActor final class BackgroundKeeper: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var enabled = UserDefaults.standard.object(forKey: "smoothCard") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "smoothCard")
            if enabled { start() } else { stop() }
            if stopTask != nil, !running { askExtraTime() }
        }
    }
    var onEvent: (String) -> Void = { _ in }
    /// The music has been paused for long, or iOS is about to suspend the app. After that the app cannot
    /// remove its card any more, not even when it is closed.
    var onIdle: () async -> Void = {}

    private let manager = CLLocationManager()
    private var wanted = false
    private var running = false
    private var stopTask: Task<Void, Never>?
    private var extraTime = UIBackgroundTaskIdentifier.invalid

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
        manager.distanceFilter = 5000
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// Location can only be started with the app open, so a pause (a phone call, say) does not stop it for 10 minutes.
    func playing(_ playing: Bool) {
        stopTask?.cancel()
        stopTask = nil
        wanted = playing
        if playing {
            endExtraTime()
            start()
            return
        }
        if !running { askExtraTime() }
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(600))
            guard !Task.isCancelled, let self else { return }
            // This task goes on to take the card away, so idle() must not cancel it.
            self.stopTask = nil
            await self.idle()
        }
    }

    /// The app is open again, which is when location may start.
    func opened() { start() }

    private func idle() async {
        stopTask?.cancel()
        stopTask = nil
        // iOS may suspend the app as soon as location and the extra time are given up, so the card has to be gone first.
        await onIdle()
        guard !wanted else { return }
        stop()
        endExtraTime()
    }

    /// Without location iOS suspends a paused app within seconds. This gives about 30 more, enough to take the card away.
    private func askExtraTime() {
        guard extraTime == .invalid else { return }
        extraTime = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { _ = Task { await self?.idle() } }
        }
    }

    private func endExtraTime() {
        guard extraTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extraTime)
        extraTime = .invalid
    }

    private func start() {
        // In the background iOS would not send any location, and the app would wrongly count on it.
        guard enabled, wanted, !running, UIApplication.shared.applicationState != .background else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            running = true
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
            onEvent("流畅模式：开")
        default:
            onEvent("流畅模式：没有定位权限")
        }
    }

    private func stop() {
        guard running else { return }
        running = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        onEvent("流畅模式：关")
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.start() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
