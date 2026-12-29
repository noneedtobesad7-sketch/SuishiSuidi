import SwiftUI
import UIKit

struct GlassBeadShutter: View {
    @ObservedObject var location: LocationService
    let enabled: Bool
    let action: () -> Void

    @StateObject private var lighting = SunLightingController()
    @State private var pressed = false
    @Environment(\.scenePhase) private var scenePhase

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
            .frame(width: 108, height: 112)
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
                width: 52 + abs(light.shadowOffset.width) * 0.35,
                height: 12 + light.shadowBlur * 0.2
            )
            .blur(radius: light.shadowBlur)
            .offset(
                x: light.shadowOffset.width,
                y: 36 + light.shadowOffset.height * 0.35
            )
            .allowsHitTesting(false)
    }

    private func causticSpot(_ light: SunLightState) -> some View {
        Ellipse()
            .fill(light.color.opacity(0.55 * light.intensity))
            .frame(width: 16, height: 8)
            .blur(radius: 2.2)
            .offset(
                x: light.shadowOffset.width * 0.72,
                y: 34 + light.shadowOffset.height * 0.28
            )
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    private func bead(_ light: SunLightState) -> some View {
        let highlight = UnitPoint(
            x: 0.5 + light.lightX * 0.34,
            y: 0.5 + light.lightY * 0.34
        )
        let opposite = UnitPoint(
            x: 0.5 - light.lightX * 0.38,
            y: 0.5 - light.lightY * 0.38
        )

        return ZStack {
            Circle()
                .fill(Color.white.opacity(0.04))
                .glassEffect(.clear, in: .circle)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.02),
                            Color.clear,
                            Color.black.opacity(0.10),
                            Color.black.opacity(0.28)
                        ],
                        center: .center,
                        startRadius: 8,
                        endRadius: 40
                    )
                )

            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            light.color.opacity(0.95),
                            Color.white.opacity(0.35),
                            Color.black.opacity(0.45),
                            Color.white.opacity(0.22),
                            light.color.opacity(0.95)
                        ],
                        center: .center,
                        angle: .degrees(Double(atan2(light.lightY, light.lightX)) * 180 / .pi)
                    ),
                    lineWidth: 1.4
                )

            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.16),
                            Color.clear,
                            Color.black.opacity(0.10)
                        ],
                        startPoint: highlight,
                        endPoint: opposite
                    )
                )
                .frame(width: 54, height: 22)
                .rotationEffect(.degrees(Double(atan2(light.lightY, light.lightX)) * 180 / .pi + 90))
                .blur(radius: 1.2)
                .blendMode(.plusLighter)

            Ellipse()
                .fill(Color.white.opacity(0.28 * light.intensity))
                .frame(width: 18, height: 10)
                .blur(radius: 3)
                .offset(x: -light.lightX * 18, y: -light.lightY * 18)
                .blendMode(.plusLighter)

            Ellipse()
                .fill(light.color.opacity(0.95))
                .frame(width: 9, height: 6)
                .offset(x: light.lightX * 16, y: light.lightY * 16)
                .shadow(color: light.color.opacity(0.8), radius: 1.5)
        }
        .frame(width: 76, height: 76)
        .clipShape(Circle())
    }
}
