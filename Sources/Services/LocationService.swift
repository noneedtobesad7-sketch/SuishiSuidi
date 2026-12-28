import Foundation
import CoreLocation
import MapKit
import Combine

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var placeName: String = "定位中…"
    @Published var coordinate: GeoCoordinate?
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var isReducedAccuracy = false
    @Published var horizontalAccuracy: CLLocationAccuracy = -1

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var isGeocoding = false
    private var pendingLocation: CLLocation?
    private var lastGeocodedLocation: CLLocation?
    private var lastAcceptedLocation: CLLocation?
    private var lastGeocodeTime = Date.distantPast
    private var hasFreshFix = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        authorizationStatus = manager.authorizationStatus
        refreshAccuracyAuthorization()
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            refreshAccuracyAuthorization()
            manager.startUpdatingLocation()
        case .denied, .restricted:
            placeName = "未授权定位"
            coordinate = nil
            isReducedAccuracy = false
        @unknown default:
            break
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        refreshAccuracyAuthorization()
        switch manager.authorizationStatus {
        case .notDetermined:
            break
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        case .denied, .restricted:
            placeName = "未授权定位"
            coordinate = nil
            isReducedAccuracy = false
        @unknown default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        refreshAccuracyAuthorization()
        guard let location = bestLocation(from: locations) else { return }
        if shouldIgnoreStale(location) {
            return
        }
        if shouldIgnoreCoarserFix(location) {
            return
        }

        hasFreshFix = true
        lastAcceptedLocation = location
        horizontalAccuracy = location.horizontalAccuracy
        coordinate = GeoCoordinate(location.coordinate)
        updateDistanceFilter(for: location)

        if shouldRegeocode(location) {
            pendingLocation = location
            reverseGeocodeIfNeeded()
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if placeName == "定位中…" {
            placeName = "定位失败"
        }
    }

    private func bestLocation(from locations: [CLLocation]) -> CLLocation? {
        locations
            .filter { $0.horizontalAccuracy >= 0 }
            .min { lhs, rhs in
                if lhs.horizontalAccuracy == rhs.horizontalAccuracy {
                    return lhs.timestamp > rhs.timestamp
                }
                return lhs.horizontalAccuracy < rhs.horizontalAccuracy
            }
    }

    private func shouldIgnoreStale(_ location: CLLocation) -> Bool {
        let age = abs(location.timestamp.timeIntervalSinceNow)
        guard age > 15 else { return false }
        return hasFreshFix || pendingLocation != nil || lastAcceptedLocation != nil
    }

    private func shouldIgnoreCoarserFix(_ location: CLLocation) -> Bool {
        guard let lastAcceptedLocation else { return false }
        let age = abs(location.timestamp.timeIntervalSinceNow)
        if age > 15 {
            return true
        }
        if lastAcceptedLocation.horizontalAccuracy > 0,
           location.horizontalAccuracy > lastAcceptedLocation.horizontalAccuracy * 2,
           location.horizontalAccuracy > 50,
           location.distance(from: lastAcceptedLocation) < 80 {
            return true
        }
        return false
    }

    private func shouldRegeocode(_ location: CLLocation) -> Bool {
        guard let lastGeocodedLocation else { return true }
        if accuracyImprovedSignificantly(from: lastGeocodedLocation, to: location) {
            return true
        }
        if location.distance(from: lastGeocodedLocation) >= 5 {
            return true
        }
        return Date().timeIntervalSince(lastGeocodeTime) >= 60
    }

    private func accuracyImprovedSignificantly(from previous: CLLocation, to current: CLLocation) -> Bool {
        guard previous.horizontalAccuracy > 0, current.horizontalAccuracy > 0 else {
            return current.horizontalAccuracy > 0 && current.horizontalAccuracy <= 30
        }
        if current.horizontalAccuracy <= 30 && previous.horizontalAccuracy > 30 {
            return true
        }
        return current.horizontalAccuracy < previous.horizontalAccuracy * 0.7
    }

    private func updateDistanceFilter(for location: CLLocation) {
        if location.horizontalAccuracy > 0 && location.horizontalAccuracy <= 30 {
            manager.distanceFilter = 5
        } else {
            manager.distanceFilter = kCLDistanceFilterNone
        }
    }

    private func refreshAccuracyAuthorization() {
        isReducedAccuracy = manager.accuracyAuthorization == .reducedAccuracy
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

    static func displayName(for placemark: CLPlacemark, specificName: String? = nil) -> String {
        let prefix = administrativePrefix(from: placemark)
        let detail = specificDetail(from: placemark, specificName: specificName)
        let combined = combine(prefix: prefix, detail: detail)
        return combined.isEmpty ? "未知位置" : combined
    }

    static func displayName(for mapItem: MKMapItem) async -> String {
        let coordinate = ChinaCoordinateConverter.storageCoordinate(
            fromMapKit: mapItem.placemark.coordinate
        )
        let specificName = trimmed(mapItem.name)
        var fields = AddressFields(placemark: mapItem.placemark)

        if fields.isMissingPrefixLevel || specificName == nil {
            if let reverse = await reversePlacemark(for: coordinate) {
                fields.mergeMissing(from: AddressFields(placemark: reverse))
                if specificName == nil {
                    return displayName(for: reverse, specificName: reverse.name)
                }
            }
        }

        let prefix = fields.administrativePrefix
        let detail = specificDetail(
            fields: fields,
            specificName: specificName
        )
        let combined = combine(prefix: prefix, detail: detail)
        if !combined.isEmpty {
            return combined
        }
        if let specificName {
            return specificName
        }
        return WatermarkFormatter.coordinateString(coordinate)
    }

    static func displayName(forCoordinate coordinate: GeoCoordinate) async -> String {
        if let placemark = await reversePlacemark(for: coordinate) {
            return displayName(for: placemark)
        }
        return WatermarkFormatter.coordinateString(coordinate)
    }

    static func geocodeAddress(
        _ address: String,
        near coordinate: GeoCoordinate?
    ) async -> GeoCoordinate? {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAddress.isEmpty else { return nil }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmedAddress
        if let coordinate {
            request.region = MKCoordinateRegion(
                center: ChinaCoordinateConverter.mapKitCoordinate(fromStorage: coordinate),
                span: MKCoordinateSpan(latitudeDelta: 0.8, longitudeDelta: 0.8)
            )
        }

        if let response = try? await MKLocalSearch(request: request).start(),
           let item = response.mapItems.first {
            let matched = ChinaCoordinateConverter.storageCoordinate(
                fromMapKit: item.placemark.coordinate
            )
            if matched.isValid {
                return matched
            }
        }

        let placemarks = await geocodeAddressString(trimmedAddress)
        if let location = placemarks?.first?.location {
            let matched = GeoCoordinate(location.coordinate)
            return matched.isValid ? matched : nil
        }
        return nil
    }

    private static func reversePlacemark(for coordinate: GeoCoordinate) async -> CLPlacemark? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let placemarks = await reverseGeocode(location)
        return placemarks?.first
    }

    private static func reverseGeocode(_ location: CLLocation) async -> [CLPlacemark]? {
        await withCheckedContinuation { continuation in
            let geocoder = CLGeocoder()
            geocoder.reverseGeocodeLocation(
                location,
                preferredLocale: Locale(identifier: "zh_CN")
            ) { placemarks, _ in
                continuation.resume(returning: placemarks)
                _ = geocoder
            }
        }
    }

    private static func geocodeAddressString(_ address: String) async -> [CLPlacemark]? {
        await withCheckedContinuation { continuation in
            let geocoder = CLGeocoder()
            geocoder.geocodeAddressString(
                address,
                in: nil,
                preferredLocale: Locale(identifier: "zh_CN")
            ) { placemarks, _ in
                continuation.resume(returning: placemarks)
                _ = geocoder
            }
        }
    }

    private static func administrativePrefix(from placemark: CLPlacemark) -> String {
        AddressFields(placemark: placemark).administrativePrefix
    }

    private static func specificDetail(from placemark: CLPlacemark, specificName: String?) -> String {
        specificDetail(fields: AddressFields(placemark: placemark), specificName: specificName)
    }

    private static func specificDetail(fields: AddressFields, specificName: String?) -> String {
        var detail = ""
        append(fields.thoroughfare, into: &detail)
        append(fields.subThoroughfare, into: &detail)
        if let areas = fields.areasOfInterest {
            for area in areas {
                append(area, into: &detail)
            }
        }
        append(fields.name, into: &detail)
        append(specificName, into: &detail)
        return detail
    }

    private static func combine(prefix: String, detail: String) -> String {
        if prefix.isEmpty { return detail }
        if detail.isEmpty { return prefix }
        if detail.contains(prefix) { return detail }
        if prefix.contains(detail) { return prefix }

        var result = prefix
        append(detail, into: &result)
        return result
    }

    private static func append(_ part: String?, into result: inout String) {
        guard let part = trimmed(part) else { return }
        if result.isEmpty {
            result = part
            return
        }
        if result.contains(part) {
            return
        }
        if part.contains(result) {
            result = part
            return
        }

        var remainder = part
        let overlapLimit = min(result.count, part.count)
        if overlapLimit > 1 {
            for length in stride(from: overlapLimit, through: 2, by: -1) {
                let suffix = String(result.suffix(length))
                if remainder.hasPrefix(suffix) {
                    remainder = String(remainder.dropFirst(length))
                    break
                }
            }
        }
        if remainder.isEmpty || result.contains(remainder) {
            return
        }
        result += remainder
    }

    private static func trimmed(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private struct AddressFields {
        var country: String?
        var administrativeArea: String?
        var subAdministrativeArea: String?
        var locality: String?
        var subLocality: String?
        var thoroughfare: String?
        var subThoroughfare: String?
        var name: String?
        var areasOfInterest: [String]?

        init(placemark: CLPlacemark) {
            country = LocationService.trimmed(placemark.country)
            administrativeArea = LocationService.trimmed(placemark.administrativeArea)
            subAdministrativeArea = LocationService.trimmed(placemark.subAdministrativeArea)
            locality = LocationService.trimmed(placemark.locality)
            subLocality = LocationService.trimmed(placemark.subLocality)
            thoroughfare = LocationService.trimmed(placemark.thoroughfare)
            subThoroughfare = LocationService.trimmed(placemark.subThoroughfare)
            name = LocationService.trimmed(placemark.name)
            areasOfInterest = placemark.areasOfInterest?
                .compactMap { LocationService.trimmed($0) }
        }

        var isMissingPrefixLevel: Bool {
            country == nil
                || administrativeArea == nil
                || locality == nil
                || subLocality == nil
        }

        var administrativePrefix: String {
            var result = ""
            LocationService.append(country, into: &result)
            LocationService.append(administrativeArea, into: &result)
            if locality == nil {
                LocationService.append(subAdministrativeArea, into: &result)
            }
            LocationService.append(locality, into: &result)
            LocationService.append(subLocality, into: &result)
            LocationService.append(thoroughfare, into: &result)
            LocationService.append(subThoroughfare, into: &result)
            return result
        }

        mutating func mergeMissing(from other: AddressFields) {
            if country == nil { country = other.country }
            if administrativeArea == nil { administrativeArea = other.administrativeArea }
            if subAdministrativeArea == nil { subAdministrativeArea = other.subAdministrativeArea }
            if locality == nil { locality = other.locality }
            if subLocality == nil { subLocality = other.subLocality }
            if thoroughfare == nil { thoroughfare = other.thoroughfare }
            if subThoroughfare == nil { subThoroughfare = other.subThoroughfare }
            if name == nil { name = other.name }
            if areasOfInterest == nil || areasOfInterest?.isEmpty == true {
                areasOfInterest = other.areasOfInterest
            }
        }
    }
}
