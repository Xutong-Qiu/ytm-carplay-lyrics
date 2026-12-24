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
        }
    }
    var onEvent: (String) -> Void = { _ in }
    /// The music has been paused for long, or iOS is about to suspend the app. After that the app cannot
    /// remove its card any more, not even when it is closed.
    var onIdle: () -> Void = {}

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
        wanted = playing
        if playing {
            endExtraTime()
            start()
            return
        }
        if !running, extraTime == .invalid {
            extraTime = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.idle() }
            }
        }
        stopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(600))
            if !Task.isCancelled { self?.idle() }
        }
    }

    private func idle() {
        onIdle()
        stop()
        endExtraTime()
    }

    private func endExtraTime() {
        guard extraTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(extraTime)
        extraTime = .invalid
    }

    private func start() {
        guard enabled, wanted, !running else { return }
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
