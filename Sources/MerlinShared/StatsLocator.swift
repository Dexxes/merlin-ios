#if canImport(CoreLocation)
import CoreLocation
import Foundation

/// Standort so genau wie möglich, für App und Teilen-Menü. Ob überhaupt erfasst wird, entscheidet
/// der Schalter in der Statistik; er liegt im gemeinsamen Keychain, damit ihn beide lesen.
@MainActor
public final class StatsLocator: NSObject {
    public static var isEnabled: Bool {
        get { SharedKeychain.current.read(.statsPlaces) == "1" }
        set { SharedKeychain.current.write(newValue ? "1" : "0", for: .statsPlaces) }
    }

    private let manager = CLLocationManager()
    private var best: CLLocation?

    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    public var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    /// Der Nutzer hat nur den ungefähren Standort freigegeben.
    public var isReduced: Bool { isAuthorized && manager.accuracyAuthorization == .reducedAccuracy }

    /// Fragt die Berechtigung an und wartet auf die Antwort.
    public func requestAuthorization() async -> Bool {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            for _ in 0..<600 where manager.authorizationStatus == .notDetermined {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        return isAuthorized
    }

    /// Höchstens zwei Minuten alter Stand des Systems, ohne zu warten.
    public var lastKnown: CLLocation? {
        guard Self.isEnabled, isAuthorized, let location = manager.location,
              -location.timestamp.timeIntervalSinceNow <= 120 else { return nil }
        return location
    }

    /// Misst, bis die Genauigkeit reicht oder `timeout` abläuft, und liefert den besten Wert.
    public func current(timeout: TimeInterval = 15) async -> CLLocation? {
        guard Self.isEnabled, isAuthorized else { return nil }
        best = nil
        manager.startUpdatingLocation()
        defer { manager.stopUpdatingLocation() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !Task.isCancelled {
            if let best, best.horizontalAccuracy <= 10 { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return best ?? lastKnown
    }

    private func take(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0, -location.timestamp.timeIntervalSinceNow < 60 else { return }
        if let best, best.horizontalAccuracy < location.horizontalAccuracy { return }
        best = location
    }
}

extension StatsLocator: @preconcurrency CLLocationManagerDelegate {
    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        locations.forEach(take)
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension StatsContext {
    public func with(_ location: CLLocation?) -> StatsContext {
        guard let location else { return self }
        var copy = self
        copy.lat = location.coordinate.latitude
        copy.lon = location.coordinate.longitude
        copy.accuracy = location.horizontalAccuracy
        return copy
    }
}
#endif
