import SwiftUI
import simd

final class OrbMotionModel {
    var orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    var time: TimeInterval = 0
    var rippleAge: Float = -1
    var light = SunLightState.fallback
    var center = CGPoint(x: 0, y: 0)
    var radius: CGFloat = 53
}

struct OrbLensBackground<Content: View>: View {
    let motion: OrbMotionModel
    @ViewBuilder var content: Content

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let _ = timeline.date
            content
                .layerEffect(
                    ShaderLibrary.liquidGlassOrb(
                        .float2(Float(motion.center.x), Float(motion.center.y)),
                        .float(Float(motion.radius)),
                        .float4(
                            motion.orientation.imag.x,
                            motion.orientation.imag.y,
                            motion.orientation.imag.z,
                            motion.orientation.real
                        ),
                        .float2(Float(motion.light.lightX), Float(motion.light.lightY)),
                        .float(Float(motion.time)),
                        .float(Float(motion.light.intensity)),
                        .float(Float(motion.light.warmth)),
                        .float(motion.rippleAge),
                        .float3(Float(motion.light.red), Float(motion.light.green), Float(motion.light.blue))
                    ),
                    maxSampleOffset: CGSize(width: 28, height: 28)
                )
        }
    }
}
