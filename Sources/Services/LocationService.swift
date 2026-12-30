import Foundation
import CoreLocation
import MapKit
import Combine

final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let temporaryPrecisePurposeKey = "PreciseWatermarkLocation"

    @Published var placeName: String = "定位中…"
    @Published var coordinate: GeoCoordinate?
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var isReducedAccuracy = false
    @Published var isPreciseLocation = false
    @Published var horizontalAccuracy: CLLocationAccuracy = -1

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var isGeocoding = false
    private var pendingLocation: CLLocation?
    private var lastGeocodedLocation: CLLocation?
    private var lastAcceptedLocation: CLLocation?
    private var lastGeocodeTime = Date.distantPast
    private var hasFreshFix = false
    private var lastGeocodedAdministrativeOnly = false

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
            isPreciseLocation = false
        @unknown default:
            break
        }
    }

    func prepareUISnapshot() {
        placeName = "北京市东城区"
        coordinate = GeoCoordinate(latitude: 39.9042, longitude: 116.4074)
        authorizationStatus = .authorizedWhenInUse
        isReducedAccuracy = false
        isPreciseLocation = true
        horizontalAccuracy = 8
    }

    var displayedCoordinate: GeoCoordinate? {
        guard let coordinate else { return nil }
        return isReducedAccuracy ? coordinate.roundedApproximate() : coordinate
    }

    var coordinatesAreApproximate: Bool {
        isReducedAccuracy && coordinate != nil
    }

    func requestTemporaryPreciseLocation() {
        manager.requestTemporaryFullAccuracyAuthorization(
            withPurposeKey: Self.temporaryPrecisePurposeKey
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.refreshAccuracyAuthorization()
            }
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
            isPreciseLocation = false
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
        if isReducedAccuracy { return false }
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
        if lastGeocodedAdministrativeOnly != isReducedAccuracy {
            return true
        }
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
        let previousReduced = isReducedAccuracy
        let previousPrecise = isPreciseLocation
        let authorized = manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways
        isReducedAccuracy = authorized && manager.accuracyAuthorization == .reducedAccuracy
        isPreciseLocation = authorized && manager.accuracyAuthorization == .fullAccuracy

        if previousReduced != isReducedAccuracy || previousPrecise != isPreciseLocation {
            regeocodeCurrentLocation()
        }
    }

    private func regeocodeCurrentLocation() {
        guard let location = lastAcceptedLocation ?? lastGeocodedLocation else { return }
        lastGeocodedLocation = nil
        pendingLocation = location
        reverseGeocodeIfNeeded()
    }

    private func reverseGeocodeIfNeeded() {
        guard !isGeocoding, let location = pendingLocation else { return }
        pendingLocation = nil
        isGeocoding = true
        lastGeocodeTime = Date()

        let administrativeOnly = isReducedAccuracy
        geocoder.reverseGeocodeLocation(
            location,
            preferredLocale: Locale(identifier: "zh_CN")
        ) { [weak self] placemarks, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if administrativeOnly != self.isReducedAccuracy {
                    self.isGeocoding = false
                    self.pendingLocation = location
                    self.reverseGeocodeIfNeeded()
                    return
                }
                if let placemark = placemarks?.first {
                    self.placeName = Self.displayName(
                        for: placemark,
                        administrativeOnly: administrativeOnly
                    )
                    self.lastGeocodedLocation = location
                    self.coordinate = GeoCoordinate(location.coordinate)
                } else if self.placeName == "定位中…" || self.placeName == "定位失败" {
                    let fallback = GeoCoordinate(location.coordinate)
                    self.placeName = WatermarkFormatter.coordinateString(
                        administrativeOnly ? fallback.roundedApproximate() : fallback,
                        approximate: administrativeOnly
                    )
                    self.coordinate = fallback
                    self.lastGeocodedLocation = location
                }
                self.lastGeocodedAdministrativeOnly = administrativeOnly
                self.isGeocoding = false
                if self.pendingLocation != nil {
                    self.reverseGeocodeIfNeeded()
                } else if self.lastGeocodedAdministrativeOnly != self.isReducedAccuracy {
                    self.regeocodeCurrentLocation()
                }
            }
        }
    }

    static func displayName(
        for placemark: CLPlacemark,
        specificName: String? = nil,
        administrativeOnly: Bool = false
    ) -> String {
        assembleAddress(
            fields: AddressFields(placemark: placemark),
            specificName: specificName,
            administrativeOnly: administrativeOnly
        )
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
                    return assembleAddress(
                        fields: fields,
                        specificName: reverse.name
                    )
                }
            }
        }

        let combined = assembleAddress(fields: fields, specificName: specificName)
        if combined != "未知位置" {
            return combined
        }
        if let specificName {
            return specificName
        }
        return WatermarkFormatter.coordinateString(coordinate)
    }

    static func displayName(
        forCoordinate coordinate: GeoCoordinate,
        administrativeOnly: Bool = false
    ) async -> String {
        if let placemark = await reversePlacemark(for: coordinate) {
            return displayName(for: placemark, administrativeOnly: administrativeOnly)
        }
        return WatermarkFormatter.coordinateString(
            administrativeOnly ? coordinate.roundedApproximate() : coordinate,
            approximate: administrativeOnly
        )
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

    private static func assembleAddress(
        fields: AddressFields,
        specificName: String?,
        administrativeOnly: Bool = false
    ) -> String {
        var result = ""
        var knownSegments: [String] = []

        func appendKnown(_ part: String?) {
            deduplicatedAppend(part, into: &result, knownSegments: knownSegments)
            if let value = trimmed(part) {
                knownSegments.append(value)
            }
        }

        appendKnown(fields.country)
        appendKnown(fields.administrativeArea)

        let city = fields.locality ?? fields.subAdministrativeArea
        if let city, let administrativeArea = fields.administrativeArea,
           equivalentPlace(city, administrativeArea) {
            knownSegments.append(city)
        } else {
            appendKnown(city)
        }

        appendKnown(fields.subLocality)

        if administrativeOnly {
            return result.isEmpty ? "未知位置" : result
        }

        appendKnown(fields.thoroughfare)
        appendKnown(fields.subThoroughfare)

        if let leaf = bestSpecificName(
            fields: fields,
            specificName: specificName,
            currentResult: result,
            knownSegments: knownSegments
        ) {
            appendKnown(leaf)
        }

        return result.isEmpty ? "未知位置" : result
    }

    private static func bestSpecificName(
        fields: AddressFields,
        specificName: String?,
        currentResult: String,
        knownSegments: [String]
    ) -> String? {
        if let specificName = trimmed(specificName) {
            return specificName
        }

        let candidates = [fields.name, fields.areasOfInterest?.first].compactMap { trimmed($0) }
        var best: String?
        var bestRemainderCount = -1
        for candidate in candidates {
            var probe = currentResult
            deduplicatedAppend(candidate, into: &probe, knownSegments: knownSegments)
            let added = probe.count - currentResult.count
            if added > bestRemainderCount {
                bestRemainderCount = added
                best = candidate
            }
        }
        return bestRemainderCount > 0 ? best : candidates.first
    }

    static func deduplicatedAppend(
        _ rawPart: String?,
        into result: inout String,
        knownSegments: [String]
    ) {
        guard var remainder = trimmed(rawPart) else { return }
        remainder = remainder.replacingOccurrences(of: " ", with: "")
        guard !remainder.isEmpty else { return }

        if result.isEmpty {
            result = remainder
            return
        }

        if result.contains(remainder) {
            return
        }

        remainder = strippedRemainder(remainder, result: result, knownSegments: knownSegments)
        remainder = stripKnownDuplicates(remainder, knownSegments: knownSegments + [result])
        remainder = remainder.trimmingCharacters(in: CharacterSet(charactersIn: " ,，、-/"))

        if remainder.isEmpty || result.contains(remainder) {
            return
        }
        if remainder.contains(result) {
            result = remainder
            return
        }
        result += remainder
    }

    private static func strippedRemainder(
        _ rawPart: String,
        result: String,
        knownSegments: [String]
    ) -> String {
        var remainder = rawPart

        if remainder.hasPrefix(result) {
            remainder = String(remainder.dropFirst(result.count))
        }

        var aliases = Set<String>()
        for segment in knownSegments {
            aliases.formUnion(placeAliases(segment))
        }
        let orderedAliases = aliases
            .filter { $0.count >= 2 }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count { return lhs < rhs }
                return lhs.count > rhs.count
            }

        var didStrip = true
        while didStrip, !remainder.isEmpty {
            didStrip = false

            if remainder.hasPrefix(result), result.count >= 2 {
                remainder = String(remainder.dropFirst(result.count))
                didStrip = true
                continue
            }

            for alias in orderedAliases where shouldStripLeading(
                alias,
                from: remainder,
                result: result,
                knownAliases: orderedAliases
            ) {
                remainder = String(remainder.dropFirst(alias.count))
                didStrip = true
                break
            }
            if didStrip { continue }

            let overlapLimit = min(result.count, remainder.count)
            if overlapLimit >= 2 {
                for length in stride(from: overlapLimit, through: 2, by: -1) {
                    let suffix = String(result.suffix(length))
                    let suffixIsKnown = orderedAliases.contains(suffix) || length >= 3
                    if suffixIsKnown, remainder.hasPrefix(suffix) {
                        remainder = String(remainder.dropFirst(length))
                        didStrip = true
                        break
                    }
                }
            }
        }

        return remainder
    }

    private static func shouldStripLeading(
        _ alias: String,
        from remainder: String,
        result: String,
        knownAliases: [String]
    ) -> Bool {
        guard remainder.hasPrefix(alias) else { return false }
        let rest = String(remainder.dropFirst(alias.count))
        if rest.isEmpty { return true }

        if knownAliases.contains(where: { $0 != alias && rest.hasPrefix($0) && $0.count >= 2 }) {
            return true
        }

        if let first = rest.first, first.isNumber {
            return true
        }

        let continuations = ["号", "路", "街", "巷", "弄", "村", "镇", "乡", "道", "段"]
        if continuations.contains(where: { rest.hasPrefix($0) }) {
            return true
        }

        // Full official names already present in the assembled address can be
        // stripped from a longer POI/address, but short stems like「中国」must
        // not eat names such as「中国银行」.
        if alias.count >= 3, result.contains(alias) || result.hasSuffix(alias) {
            return true
        }
        return false
    }

    private static func stripKnownDuplicates(_ rawPart: String, knownSegments: [String]) -> String {
        var remainder = rawPart
        let aliases = knownSegments
            .flatMap { placeAliases($0) }
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }

        for alias in aliases {
            if remainder == alias {
                return ""
            }
            if remainder.hasSuffix(alias), remainder.count > alias.count, alias.count >= 3 {
                remainder = String(remainder.dropLast(alias.count))
            }
        }
        return remainder
    }

    private static func placeAliases(_ segment: String) -> [String] {
        guard let value = trimmed(segment) else { return [] }
        var aliases = [value]
        let suffixes = [
            "特别行政区", "维吾尔自治区", "壮族自治区", "回族自治区", "自治区",
            "自治州", "地区", "省", "市", "区", "县", "盟", "旗", "镇", "乡", "街道"
        ]
        for suffix in suffixes where value.hasSuffix(suffix) {
            let stem = String(value.dropLast(suffix.count))
            if stem.count >= 2 {
                aliases.append(stem)
            }
        }
        if value == "中国" || value == "中华人民共和国" {
            aliases.append(contentsOf: ["中国", "中华人民共和国"])
        }
        return Array(Set(aliases))
    }

    private static func equivalentPlace(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs { return true }
        let left = Set(placeAliases(lhs))
        let right = Set(placeAliases(rhs))
        return !left.isDisjoint(with: right)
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
