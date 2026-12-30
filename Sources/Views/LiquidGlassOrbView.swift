import Metal
import SwiftUI
import simd

enum OrbShaderAvailability {
    static let isAvailable: Bool = {
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = device.makeDefaultLibrary() else {
            return false
        }
        return library.makeFunction(name: "liquidGlassOrb") != nil
    }()
}

final class OrbMotionModel {
    var orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    var time: TimeInterval = 0
    var rippleAge: Float = -1
    var light = SunLightState.fallback
    var center = CGPoint(x: 0, y: 0)
    var radius: CGFloat = 53
}

struct LiquidGlassOrbView: View {
    let motion: OrbMotionModel
    var time: TimeInterval

    var body: some View {
        ZStack {
            if OrbShaderAvailability.isAvailable {
                GeometryReader { geometry in
                    let size = geometry.size
                    Rectangle()
                        .fill(Color.white.opacity(0.001))
                        .colorEffect(
                            ShaderLibrary.liquidGlassOrb(
                                .float2(Float(size.width), Float(size.height)),
                                .float4(
                                    motion.orientation.imag.x,
                                    motion.orientation.imag.y,
                                    motion.orientation.imag.z,
                                    motion.orientation.real
                                ),
                                .float2(Float(motion.light.lightX), Float(motion.light.lightY)),
                                .float(Float(time)),
                                .float(Float(motion.light.intensity)),
                                .float(Float(motion.light.warmth)),
                                .float(motion.rippleAge),
                                .float3(Float(motion.light.red), Float(motion.light.green), Float(motion.light.blue))
                            )
                        )
                }
            } else {
                fallbackGlass
            }
        }
        .clipShape(Circle())
        .allowsHitTesting(false)
    }

    private var fallbackGlass: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.9),
                                Color.white.opacity(0.25),
                                Color.white.opacity(0.55)
                            ],
                            startPoint: UnitPoint(
                                x: 0.5 + motion.light.lightX * 0.5,
                                y: 0.5 + motion.light.lightY * 0.5
                            ),
                            endPoint: UnitPoint(
                                x: 0.5 - motion.light.lightX * 0.5,
                                y: 0.5 - motion.light.lightY * 0.5
                            )
                        ),
                        lineWidth: 1.6
                    )
            }
            .overlay(alignment: .topLeading) {
                Circle()
                    .fill(Color.white.opacity(0.85))
                    .frame(width: 16, height: 16)
                    .blur(radius: 1.2)
                    .offset(
                        x: 53 + motion.light.lightX * 28 - 8,
                        y: 53 + motion.light.lightY * 28 - 8
                    )
            }
    }
}
