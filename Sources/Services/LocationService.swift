import Foundation
import CoreLocation
import Combine

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var placeName: String = "定位中…"
    @Published var coordinate: GeoCoordinate?
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var isGeocoding = false
    private var pendingLocation: CLLocation?
    private var lastGeocodedLocation: CLLocation?
    private var lastGeocodeTime = Date.distantPast

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 25
        authorizationStatus = manager.authorizationStatus
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        case .denied, .restricted:
            placeName = "未授权定位"
            coordinate = nil
        @unknown default:
            break
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        switch manager.authorizationStatus {
        case .notDetermined:
            break
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        case .denied, .restricted:
            placeName = "未授权定位"
            coordinate = nil
        @unknown default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        coordinate = GeoCoordinate(location.coordinate)
        if let lastGeocodedLocation,
           location.distance(from: lastGeocodedLocation) < 25,
           Date().timeIntervalSince(lastGeocodeTime) < 60 {
            return
        }
        pendingLocation = location
        reverseGeocodeIfNeeded()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if placeName == "定位中…" {
            placeName = "定位失败"
        }
    }

    private func reverseGeocodeIfNeeded() {
        guard !isGeocoding, let location = pendingLocation else { return }
        pendingLocation = nil
        isGeocoding = true
        lastGeocodeTime = Date()

        geocoder.reverseGeocodeLocation(
            location,
            preferredLocale: Locale(identifier: "zh_CN")
        ) { [weak self] placemarks, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if let placemark = placemarks?.first {
                    self.placeName = Self.displayName(for: placemark)
                    self.lastGeocodedLocation = location
                    self.coordinate = GeoCoordinate(location.coordinate)
                } else if self.placeName == "定位中…" || self.placeName == "定位失败" {
                    self.placeName = String(
                        format: "%.4f, %.4f",
                        location.coordinate.latitude,
                        location.coordinate.longitude
                    )
                    self.coordinate = GeoCoordinate(location.coordinate)
                }
                self.isGeocoding = false
                if self.pendingLocation != nil {
                    self.reverseGeocodeIfNeeded()
                }
            }
        }
    }

    static func displayName(for placemark: CLPlacemark) -> String {
        if let name = placemark.name, !name.isEmpty {
            return name
        }
        let candidates = [
            placemark.administrativeArea,
            placemark.locality,
            placemark.subLocality,
            placemark.thoroughfare
        ]
        var parts: [String] = []
        for candidate in candidates {
            if let candidate, !candidate.isEmpty, !parts.contains(candidate) {
                parts.append(candidate)
            }
        }
        return parts.isEmpty ? "未知位置" : parts.joined(separator: " ")
    }
}
