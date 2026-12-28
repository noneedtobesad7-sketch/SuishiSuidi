import CoreLocation
import Foundation

enum ChinaCoordinateConverter {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323
    private static let pi = Double.pi

    static func mapKitCoordinate(fromStorage coordinate: GeoCoordinate) -> CLLocationCoordinate2D {
        wgs84ToGcj02IfNeeded(coordinate.clCoordinate)
    }

    static func storageCoordinate(fromMapKit coordinate: CLLocationCoordinate2D) -> GeoCoordinate {
        GeoCoordinate(gcj02ToWgs84IfNeeded(coordinate))
    }

    static func wgs84ToGcj02IfNeeded(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard needsGcj02(coordinate) else { return coordinate }
        return wgs84ToGcj02(coordinate)
    }

    static func gcj02ToWgs84IfNeeded(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard needsGcj02(coordinate) else { return coordinate }
        return gcj02ToWgs84(coordinate)
    }

    static func needsGcj02(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let latitude = coordinate.latitude
        let longitude = coordinate.longitude
        if longitude < 72.004 || longitude > 137.8347 || latitude < 0.8293 || latitude > 55.8271 {
            return false
        }
        if isHongKong(latitude: latitude, longitude: longitude)
            || isMacau(latitude: latitude, longitude: longitude)
            || isTaiwan(latitude: latitude, longitude: longitude) {
            return false
        }
        return true
    }

    private static func isHongKong(latitude: Double, longitude: Double) -> Bool {
        latitude >= 22.15 && latitude <= 22.58 && longitude >= 113.82 && longitude <= 114.45
    }

    private static func isMacau(latitude: Double, longitude: Double) -> Bool {
        latitude >= 22.10 && latitude <= 22.22 && longitude >= 113.52 && longitude <= 113.65
    }

    private static func isTaiwan(latitude: Double, longitude: Double) -> Bool {
        latitude >= 21.85 && latitude <= 25.35 && longitude >= 119.30 && longitude <= 122.05
    }

    private static func wgs84ToGcj02(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        var deltaLatitude = transformLatitude(
            x: coordinate.longitude - 105.0,
            y: coordinate.latitude - 35.0
        )
        var deltaLongitude = transformLongitude(
            x: coordinate.longitude - 105.0,
            y: coordinate.latitude - 35.0
        )
        let radLatitude = coordinate.latitude / 180.0 * pi
        var magic = sin(radLatitude)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        deltaLatitude = (deltaLatitude * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * pi)
        deltaLongitude = (deltaLongitude * 180.0) / (a / sqrtMagic * cos(radLatitude) * pi)
        return CLLocationCoordinate2D(
            latitude: coordinate.latitude + deltaLatitude,
            longitude: coordinate.longitude + deltaLongitude
        )
    }

    private static func gcj02ToWgs84(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let shifted = wgs84ToGcj02(coordinate)
        return CLLocationCoordinate2D(
            latitude: coordinate.latitude * 2 - shifted.latitude,
            longitude: coordinate.longitude * 2 - shifted.longitude
        )
    }

    private static func transformLatitude(x: Double, y: Double) -> Double {
        var result = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * pi) + 20.0 * sin(2.0 * x * pi)) * 2.0 / 3.0
        result += (20.0 * sin(y * pi) + 40.0 * sin(y / 3.0 * pi)) * 2.0 / 3.0
        result += (160.0 * sin(y / 12.0 * pi) + 320.0 * sin(y * pi / 30.0)) * 2.0 / 3.0
        return result
    }

    private static func transformLongitude(x: Double, y: Double) -> Double {
        var result = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        result += (20.0 * sin(6.0 * x * pi) + 20.0 * sin(2.0 * x * pi)) * 2.0 / 3.0
        result += (20.0 * sin(x * pi) + 40.0 * sin(x / 3.0 * pi)) * 2.0 / 3.0
        result += (150.0 * sin(x / 12.0 * pi) + 300.0 * sin(x / 30.0 * pi)) * 2.0 / 3.0
        return result
    }
}
