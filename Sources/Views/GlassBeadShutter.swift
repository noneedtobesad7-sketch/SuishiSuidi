import SwiftUI
import UIKit

struct GlassBeadShutter: View {
    @ObservedObject var location: LocationService
    let enabled: Bool
    let action: () -> Void

    @StateObject private var lighting = SunLightingController()
    @State private var pressed = false
    @Environment(\.scenePhase) private var scenePhase

    private let beadSize: CGFloat = 106

    var body: some View {
        let light = lighting.state
        Button(action: action) {
            ZStack {
                contactShadow(light)
                causticSpot(light)
                bead(light)
                    .scaleEffect(pressed ? 0.94 : 1)
                    .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pressed)
            }
            .frame(width: 132, height: 140)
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
        .onAppear {
            lighting.start(location: location)
        }
        .onDisappear {
            lighting.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                lighting.start(location: location)
            } else if phase == .background {
                lighting.stop()
            }
        }
        .onChange(of: location.coordinate) { _, _ in
            lighting.refreshSolar(location: location)
        }
    }

    private func contactShadow(_ light: SunLightState) -> some View {
        Ellipse()
            .fill(Color.black.opacity(light.shadowOpacity))
            .frame(
                width: 72 + abs(light.shadowOffset.width) * 0.4,
                height: 16 + light.shadowBlur * 0.22
            )
            .blur(radius: light.shadowBlur)
            .offset(
                x: light.shadowOffset.width,
                y: 50 + light.shadowOffset.height * 0.35
            )
            .allowsHitTesting(false)
    }

    private func causticSpot(_ light: SunLightState) -> some View {
        Ellipse()
            .fill(light.color.opacity(0.62 * light.intensity))
            .frame(width: 22, height: 10)
            .blur(radius: 2.4)
            .offset(
                x: light.shadowOffset.width * 0.72,
                y: 48 + light.shadowOffset.height * 0.28
            )
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    private func bead(_ light: SunLightState) -> some View {
        let highlight = UnitPoint(
            x: 0.5 + light.lightX * 0.32,
            y: 0.5 + light.lightY * 0.32
        )
        let opposite = UnitPoint(
            x: 0.5 - light.lightX * 0.36,
            y: 0.5 - light.lightY * 0.36
        )
        let lightAngle = Double(atan2(light.lightY, light.lightX)) * 180 / .pi

        return ZStack {
            Circle()
                .fill(Color.white.opacity(0.015))
                .glassEffect(.clear, in: .circle)

            // Suggests the inverted, compressed image inside a glass sphere
            // without sampling the UIKit camera preview.
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            Color.white.opacity(0.10),
                            Color.clear,
                            Color.black.opacity(0.16),
                            Color.clear,
                            Color.white.opacity(0.10)
                        ],
                        center: .center,
                        angle: .degrees(lightAngle + 90)
                    ),
                    lineWidth: 10
                )
                .blur(radius: 1.4)
                .padding(10)
                .scaleEffect(x: 1.08, y: 0.86)
                .rotationEffect(.degrees(180))
                .opacity(0.85)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.04),
                            Color.clear,
                            Color.clear,
                            Color.black.opacity(0.08),
                            Color.black.opacity(0.22)
                        ],
                        center: .center,
                        startRadius: 18,
                        endRadius: 54
                    )
                )

            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            light.color.opacity(0.85),
                            Color.white.opacity(0.28),
                            Color.black.opacity(0.28),
                            Color.white.opacity(0.55),
                            Color.white.opacity(0.95)
                        ],
                        center: .center,
                        angle: .degrees(lightAngle)
                    ),
                    lineWidth: 1.15
                )

            Circle()
                .strokeBorder(Color.white.opacity(0.55), lineWidth: 0.6)
                .padding(1.4)

            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.22),
                            Color.clear,
                            Color.black.opacity(0.08)
                        ],
                        startPoint: highlight,
                        endPoint: opposite
                    )
                )
                .frame(width: 72, height: 28)
                .rotationEffect(.degrees(lightAngle + 90))
                .blur(radius: 1.1)
                .blendMode(.plusLighter)

            Ellipse()
                .fill(Color.white.opacity(0.34 * light.intensity))
                .frame(width: 24, height: 12)
                .blur(radius: 3.2)
                .offset(x: -light.lightX * 26, y: -light.lightY * 26)
                .blendMode(.plusLighter)

            Ellipse()
                .fill(Color.white.opacity(0.98))
                .frame(width: 11, height: 7)
                .offset(x: light.lightX * 24, y: light.lightY * 24)
                .shadow(color: light.color.opacity(0.9), radius: 1.2)

            Ellipse()
                .fill(light.color.opacity(0.95))
                .frame(width: 7, height: 4.5)
                .offset(x: light.lightX * 24, y: light.lightY * 24)
        }
        .frame(width: beadSize, height: beadSize)
        .clipShape(Circle())
    }
}
