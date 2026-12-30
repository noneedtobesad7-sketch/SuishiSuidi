import SwiftUI
import simd

struct LiquidGlassOrbView: View {
    var orientation: simd_quatf
    var light: SunLightState
    var time: TimeInterval
    var rippleAge: Float

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .colorEffect(
                    ShaderLibrary.liquidGlassOrb(
                        .float2(Float(size.width), Float(size.height)),
                        .float4(
                            orientation.imag.x,
                            orientation.imag.y,
                            orientation.imag.z,
                            orientation.real
                        ),
                        .float2(Float(light.lightX), Float(-light.lightY)),
                        .float(Float(time)),
                        .float(Float(light.intensity)),
                        .float(Float(light.warmth)),
                        .float(rippleAge),
                        .float3(Float(light.red), Float(light.green), Float(light.blue))
                    )
                )
        }
        .allowsHitTesting(false)
    }
}
