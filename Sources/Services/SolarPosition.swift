import Foundation

enum SolarPosition {
    struct Result: Equatable {
        /// Degrees clockwise from true north.
        var azimuth: Double
        /// Degrees above the horizon. Negative means the sun is below the horizon.
        var elevation: Double
    }

    /// NOAA-style solar azimuth and elevation. Longitude is east-positive.
    static func position(
        date: Date,
        latitude: Double,
        longitude: Double
    ) -> Result {
        let julian = julianDay(date)
        let t = (julian - 2451545.0) / 36525.0

        let geomMeanLong = wrapDegrees(280.46646 + t * (36000.76983 + t * 0.0003032))
        let geomMeanAnomaly = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)

        let anomalyRad = radians(geomMeanAnomaly)
        let sunEqCenter =
            sin(anomalyRad) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sin(2 * anomalyRad) * (0.019993 - 0.000101 * t)
            + sin(3 * anomalyRad) * 0.000289

        let sunTrueLong = geomMeanLong + sunEqCenter
        let omega = 125.04 - 1934.136 * t
        let sunAppLong = sunTrueLong - 0.00569 - 0.00478 * sin(radians(omega))

        let meanObliquity =
            23.0
            + (26.0 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60.0) / 60.0
        let obliquityCorr = meanObliquity + 0.00256 * cos(radians(omega))

        let declination = degrees(
            asin(sin(radians(obliquityCorr)) * sin(radians(sunAppLong)))
        )

        let y = tan(radians(obliquityCorr / 2))
        let y2 = y * y
        let eqTime =
            4
            * degrees(
                y2 * sin(2 * radians(geomMeanLong))
                    - 2 * eccentricity * sin(anomalyRad)
                    + 4 * eccentricity * y2 * sin(anomalyRad) * cos(2 * radians(geomMeanLong))
                    - 0.5 * y2 * y2 * sin(4 * radians(geomMeanLong))
                    - 1.25 * eccentricity * eccentricity * sin(2 * anomalyRad)
            )

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let comps = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes =
            Double(comps.hour ?? 0) * 60
            + Double(comps.minute ?? 0)
            + Double(comps.second ?? 0) / 60
        let trueSolarTime = wrapMinutes(minutes + eqTime + 4 * longitude)
        var hourAngle = trueSolarTime / 4 - 180
        if hourAngle < -180 {
            hourAngle += 360
        }

        let latRad = radians(latitude)
        let declRad = radians(declination)
        let haRad = radians(hourAngle)
        let cosZenith = max(
            -1,
            min(
                1,
                sin(latRad) * sin(declRad) + cos(latRad) * cos(declRad) * cos(haRad)
            )
        )
        let zenith = degrees(acos(cosZenith))
        let elevation = 90 - zenith

        let azimuth: Double
        let denom = cos(latRad) * sin(radians(zenith))
        if abs(denom) < 0.000001 {
            azimuth = hourAngle > 0 ? 180 : 0
        } else {
            let cosAz = max(
                -1,
                min(1, (sin(latRad) * cos(radians(zenith)) - sin(declRad)) / denom)
            )
            let az = degrees(acos(cosAz))
            azimuth = hourAngle > 0 ? wrapDegrees(az + 180) : wrapDegrees(540 - az)
        }

        return Result(azimuth: azimuth, elevation: elevation)
    }

    static func fallbackCoordinate(for date: Date = Date()) -> (latitude: Double, longitude: Double) {
        let hours = Double(TimeZone.current.secondsFromGMT(for: date)) / 3600
        return (30, hours * 15)
    }

    private static func julianDay(_ date: Date) -> Double {
        date.timeIntervalSince1970 / 86400 + 2440587.5
    }

    private static func radians(_ degrees: Double) -> Double {
        degrees * .pi / 180
    }

    private static func degrees(_ radians: Double) -> Double {
        radians * 180 / .pi
    }

    private static func wrapDegrees(_ value: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: 360)
        if result < 0 { result += 360 }
        return result
    }

    private static func wrapMinutes(_ value: Double) -> Double {
        var result = value.truncatingRemainder(dividingBy: 1440)
        if result < 0 { result += 1440 }
        return result
    }
}
