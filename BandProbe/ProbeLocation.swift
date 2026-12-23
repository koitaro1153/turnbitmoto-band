@preconcurrency import CoreLocation

@MainActor
final class ProbeLocation: NSObject, CLLocationManagerDelegate {
    var onUnavailable: (() -> Void)?
    private lazy var manager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        return manager
    }()
    private var requested = false

    func setRunning(_ running: Bool) {
        guard running != requested else { return }
        requested = running
        if running { updateAuthorization() }
        else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
        }
    }

    private func updateAuthorization() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
        case .restricted, .denied: onUnavailable?()
        @unknown default: onUnavailable?()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if requested { updateAuthorization() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { onUnavailable?() }
}
