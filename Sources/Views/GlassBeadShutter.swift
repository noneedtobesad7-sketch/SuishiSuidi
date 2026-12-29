import AVFoundation
import SwiftUI
import UIKit

struct GlassBeadShutter: View {
    let session: AVCaptureSession
    let light: SunLightState
    let enabled: Bool
    let action: () -> Void

    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Ellipse()
                    .fill(light.color.opacity(light.shadowOpacity * 0.55))
                    .frame(width: 54, height: 16)
                    .blur(radius: light.shadowBlur * 0.45)
                    .offset(
                        x: light.shadowOffset.width * 0.35,
                        y: 34 + light.shadowOffset.height * 0.15
                    )
                    .allowsHitTesting(false)

                Ellipse()
                    .fill(Color.black.opacity(light.shadowOpacity))
                    .frame(
                        width: 58 + abs(light.shadowOffset.width) * 0.4,
                        height: 14 + light.shadowBlur * 0.25
                    )
                    .blur(radius: light.shadowBlur)
                    .offset(light.shadowOffset)
                    .allowsHitTesting(false)

                bead
                    .scaleEffect(pressed ? 0.92 : 1)
                    .animation(.spring(response: 0.28, dampingFraction: 0.52), value: pressed)
            }
            .frame(width: 92, height: 96)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard enabled, !pressed else { return }
                    pressed = true
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                .onEnded { _ in
                    pressed = false
                }
        )
        .accessibilityLabel("拍照")
    }

    private var bead: some View {
        let size = CGSize(width: 76, height: 76)
        return ZStack {
            CameraPreviewView(session: session, interactive: false)
                .frame(width: 92, height: 92)
                .scaleEffect(1.18)
                .distortionEffect(
                    ShaderLibrary.glassBeadDistort(
                        .float2(CGPoint(x: size.width, y: size.height))
                    ),
                    maxSampleOffset: CGSize(width: 28, height: 28)
                )
                .frame(width: 76, height: 76)
                .clipShape(Circle())

            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 76, height: 76)
                .colorEffect(
                    ShaderLibrary.glassBeadShade(
                        .float2(CGPoint(x: size.width, y: size.height)),
                        .float2(CGPoint(x: light.lightX, y: light.lightY)),
                        .float(Float(light.intensity)),
                        .float(Float(light.warmth)),
                        .float(light.isMoon ? Float(1) : Float(0))
                    )
                )

            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            light.color.opacity(0.85),
                            Color.white.opacity(0.18),
                            Color.black.opacity(0.28)
                        ],
                        startPoint: UnitPoint(
                            x: 0.5 + light.lightX * 0.5,
                            y: 0.5 + light.lightY * 0.5
                        ),
                        endPoint: UnitPoint(
                            x: 0.5 - light.lightX * 0.5,
                            y: 0.5 - light.lightY * 0.5
                        )
                    ),
                    lineWidth: 1.6
                )
                .frame(width: 76, height: 76)
        }
        .frame(width: 76, height: 76)
        .shadow(color: Color.black.opacity(0.28), radius: 6, y: 3)
    }
}
