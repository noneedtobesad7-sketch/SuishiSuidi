import Combine
import CoreMotion
import Foundation
import SwiftUI
import UIKit

struct SunLightState: Equatable {
    /// Screen-space direction toward the light. +x is right, +y is down.
    var lightX: CGFloat
    var lightY: CGFloat
    var elevation: Double
    var intensity: Double
    var warmth: Double
    var red: Double
    var green: Double
    var blue: Double
    var isMoon: Bool

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    var shadowOffset: CGSize {
        let length = shadowLength
        return CGSize(width: -lightX * length, height: -lightY * length)
    }

    var shadowLength: CGFloat {
        let clamped = max(-8, min(elevation, 80))
        if elevation < -6 {
            return 10
        }
        let t = (80 - clamped) / 88
        return 6 + CGFloat(t) * 22
    }

    var shadowBlur: CGFloat {
        if elevation < -6 { return 16 }
        if elevation < 10 { return 14 }
        if elevation > 50 { return 5 }
        return 9
    }

    var shadowOpacity: Double {
        if elevation < -6 { return 0.22 }
        if elevation < 10 { return 0.28 }
        return 0.38
    }

    static let fallback = SunLightState(
        lightX: -0.35,
        lightY: -0.82,
        elevation: 45,
        intensity: 0.85,
        warmth: 0.15,
        red: 1,
        green: 0.98,
        blue: 0.94,
        isMoon: false
    )
}

@MainActor
final class SunLightingController: ObservableObject {
    @Published private(set) var state = SunLightState.fallback

    private let motion = CMMotionManager()
    private var solarTimer: Timer?
    private var solar = SolarPosition.Result(azimuth: 180, elevation: 45)
    private var lastLatitude = 30.0
    private var lastLongitude = 120.0
    private var running = false

    func start(location: LocationService) {
        guard !running else {
            refreshSolar(location: location)
            return
        }
        running = true
        refreshSolar(location: location)
        solarTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSolar(location: location)
            }
        }

        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20.0
        motion.startDeviceMotionUpdates(using: .xMagneticNorthZVertical, to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.publish(Self.makeState(solar: self.solar, motion: motion))
        }
    }

    func stop() {
        running = false
        solarTimer?.invalidate()
        solarTimer = nil
        motion.stopDeviceMotionUpdates()
    }

    func refreshSolar(location: LocationService) {
        let coordinate = location.coordinate
        if let coordinate, coordinate.isValid {
            lastLatitude = coordinate.latitude
            lastLongitude = coordinate.longitude
        } else {
            let fallback = SolarPosition.fallbackCoordinate()
            lastLatitude = fallback.latitude
            lastLongitude = fallback.longitude
        }
        solar = SolarPosition.position(
            date: Date(),
            latitude: lastLatitude,
            longitude: lastLongitude
        )
        if let motion = motion.deviceMotion {
            publish(Self.makeState(solar: solar, motion: motion))
        } else {
            publish(Self.makeState(solar: solar, motion: nil))
        }
    }

    private func publish(_ next: SunLightState) {
        let previous = state
        let dot = previous.lightX * next.lightX + previous.lightY * next.lightY
        let angle = acos(min(1, max(-1, Double(dot)))) * 180 / .pi
        let lightingChanged =
            abs(previous.intensity - next.intensity) > 0.02
            || abs(previous.elevation - next.elevation) > 0.4
            || previous.isMoon != next.isMoon
            || abs(previous.red - next.red) > 0.02
        if angle < 0.35, !lightingChanged {
            return
        }
        state = next
    }

    private static func makeState(
        solar: SolarPosition.Result,
        motion: CMDeviceMotion?
    ) -> SunLightState {
        let azimuth = solar.azimuth * .pi / 180
        let elevation = solar.elevation * .pi / 180
        let world = SIMD3<Double>(
            sin(azimuth) * cos(elevation),
            cos(azimuth) * cos(elevation),
            sin(elevation)
        )

        let device: SIMD3<Double>
        if let motion {
            let m = motion.attitude.rotationMatrix
            device = SIMD3(
                m.m11 * world.x + m.m12 * world.y + m.m13 * world.z,
                m.m21 * world.x + m.m22 * world.y + m.m23 * world.z,
                m.m31 * world.x + m.m32 * world.y + m.m33 * world.z
            )
        } else {
            device = SIMD3(world.x, world.z, -world.y)
        }

        var lightX = CGFloat(device.x)
        var lightY = CGFloat(-device.y)
        let length = max(0.001, hypot(lightX, lightY))
        lightX /= length
        lightY /= length

        let elev = solar.elevation
        let moon = elev < -6
        let warmth: Double
        let color: (Double, Double, Double)
        let intensity: Double

        if moon {
            warmth = -0.45
            color = (0.72, 0.80, 1.0)
            intensity = 0.28
        } else if elev < 10 {
            let t = max(0, min(1, (elev + 4) / 14))
            warmth = 1 - t
            color = (
                1.0,
                0.72 + 0.26 * t,
                0.38 + 0.56 * t
            )
            intensity = 0.45 + 0.4 * t
        } else {
            warmth = 0.08
            color = (1.0, 0.98, 0.95)
            intensity = min(1, 0.55 + elev / 90)
        }

        return SunLightState(
            lightX: lightX,
            lightY: lightY,
            elevation: elev,
            intensity: intensity,
            warmth: warmth,
            red: color.0,
            green: color.1,
            blue: color.2,
            isMoon: moon
        )
    }
}
