import SwiftUI
import UIKit

enum ShutterBeadStyle: String, CaseIterable, Identifiable {
    case clear
    case frosted
    case tinted
    case marble

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: return "透明"
        case .frosted: return "磨砂"
        case .tinted: return "淡彩"
        case .marble: return "花芯"
        }
    }

    func next(step: Int) -> ShutterBeadStyle {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return .clear }
        let next = (index + step + all.count * 4) % all.count
        return all[next]
    }
}

struct GlassBeadShutter: View {
    @ObservedObject var location: LocationService
    let enabled: Bool
    let action: () -> Void

    @StateObject private var lighting = SunLightingController()
    @AppStorage("shutterBeadStyle") private var styleRaw = ShutterBeadStyle.clear.rawValue
    @State private var pressed = false
    @State private var styleLabelVisible = false
    @State private var styleLabelTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    private let beadSize: CGFloat = 106

    private var style: ShutterBeadStyle {
        ShutterBeadStyle(rawValue: styleRaw) ?? .clear
    }

    var body: some View {
        let light = lighting.state
        ZStack {
            contactShadow(light)
            causticSpot(light)
            bead(light)
                .scaleEffect(pressed ? 0.94 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pressed)
                .animation(.snappy(duration: 0.28), value: styleRaw)

            if styleLabelVisible {
                Text(style.title)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                    .offset(y: -78)
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: 148, height: 168)
        .contentShape(Circle())
        .opacity(enabled ? 1 : 0.5)
        .gesture(shutterGesture)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("拍照")
        .accessibilityValue(style.title)
        .accessibilityHint("左右滑动可切换玻璃珠样式")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard enabled else { return }
            action()
        }
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                cycleStyle(step: 1)
            case .decrement:
                cycleStyle(step: -1)
            @unknown default:
                break
            }
        }
        .onAppear {
            lighting.start(location: location)
        }
        .onDisappear {
            lighting.stop()
            styleLabelTask?.cancel()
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

    private var shutterGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard enabled else { return }
                if !pressed {
                    pressed = true
                }
            }
            .onEnded { value in
                pressed = false
                guard enabled else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) >= 34, abs(dx) > abs(dy) * 1.15 {
                    cycleStyle(step: dx < 0 ? 1 : -1)
                    return
                }
                if hypot(dx, dy) <= 14 {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    action()
                }
            }
    }

    private func cycleStyle(step: Int) {
        let next = style.next(step: step)
        styleRaw = next.rawValue
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.snappy(duration: 0.22)) {
            styleLabelVisible = true
        }
        styleLabelTask?.cancel()
        styleLabelTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                styleLabelVisible = false
            }
        }
    }

    private func contactShadow(_ light: SunLightState) -> some View {
        Ellipse()
            .fill(Color.black.opacity(min(0.55, light.shadowOpacity + 0.12)))
            .frame(
                width: 78 + abs(light.shadowOffset.width) * 0.55,
                height: 18 + light.shadowBlur * 0.24
            )
            .blur(radius: light.shadowBlur)
            .offset(
                x: light.shadowOffset.width * 1.15,
                y: 54 + light.shadowOffset.height * 0.45
            )
            .allowsHitTesting(false)
    }

    private func causticSpot(_ light: SunLightState) -> some View {
        Ellipse()
            .fill(Color.white.opacity(0.55 * light.intensity))
            .frame(width: 24, height: 11)
            .blur(radius: 2.2)
            .offset(
                x: light.shadowOffset.width * 0.85,
                y: 58 + max(0, light.shadowOffset.height) * 0.35
            )
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    private func bead(_ light: SunLightState) -> some View {
        let lightAngle = Double(atan2(light.lightY, light.lightX)) * 180 / .pi
        let travel = beadSize * 0.30

        return ZStack {
            styleBody(light)

            // Spherical shading: lit side stays open, far side darkens.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.10 * light.intensity),
                            Color.clear,
                            Color.black.opacity(0.10),
                            Color.black.opacity(style == .marble ? 0.42 : 0.30)
                        ],
                        center: UnitPoint(
                            x: 0.5 + light.lightX * 0.28,
                            y: 0.5 + light.lightY * 0.28
                        ),
                        startRadius: 4,
                        endRadius: beadSize * 0.62
                    )
                )

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.16 * light.intensity),
                            Color.clear,
                            Color.black.opacity(0.22)
                        ],
                        startPoint: UnitPoint(
                            x: 0.5 + light.lightX * 0.5,
                            y: 0.5 + light.lightY * 0.5
                        ),
                        endPoint: UnitPoint(
                            x: 0.5 - light.lightX * 0.5,
                            y: 0.5 - light.lightY * 0.5
                        )
                    )
                )
                .blendMode(.overlay)

            // Fresnel rim: darker glass edge, brighter on the sun side.
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            Color.white.opacity(0.35),
                            Color.black.opacity(0.55),
                            Color.white.opacity(0.22),
                            Color.white.opacity(0.95)
                        ],
                        center: .center,
                        angle: .degrees(lightAngle)
                    ),
                    lineWidth: 2.2
                )

            Circle()
                .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.8)
                .padding(2.2)

            // Soft secondary reflection on the opposite inner edge.
            Ellipse()
                .fill(Color.white.opacity(0.28 * light.intensity))
                .frame(width: 28, height: 12)
                .blur(radius: 3.4)
                .offset(x: -light.lightX * travel, y: -light.lightY * travel)
                .blendMode(.plusLighter)

            // Bright specular that tracks the sun.
            Ellipse()
                .fill(Color.white.opacity(0.98))
                .frame(width: 16, height: 9)
                .shadow(color: .white.opacity(0.85), radius: 1.4)
                .offset(x: light.lightX * travel, y: light.lightY * travel)

            Ellipse()
                .fill(Color.white.opacity(0.55))
                .frame(width: 7, height: 4)
                .offset(
                    x: light.lightX * travel - 3,
                    y: light.lightY * travel - 2
                )
        }
        .frame(width: beadSize, height: beadSize)
        .clipShape(Circle())
    }

    @ViewBuilder
    private func styleBody(_ light: SunLightState) -> some View {
        switch style {
        case .clear:
            Circle()
                .fill(Color.white.opacity(0.02))
                .glassEffect(.clear, in: .circle)
        case .frosted:
            Circle()
                .fill(Color.white.opacity(0.16))
                .glassEffect(.regular, in: .circle)
            Circle()
                .fill(Color.white.opacity(0.10))
                .blur(radius: 1.2)
        case .tinted:
            Circle()
                .fill(light.color.opacity(0.16))
                .glassEffect(.clear, in: .circle)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            light.color.opacity(0.22),
                            light.color.opacity(0.08),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 2,
                        endRadius: 50
                    )
                )
        case .marble:
            Circle()
                .fill(Color.white.opacity(0.18))
                .glassEffect(.clear, in: .circle)
            marbleSwirl(light)
        }
    }

    private func marbleSwirl(_ light: SunLightState) -> some View {
        ZStack {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.15, green: 0.55, blue: 0.95).opacity(0.85),
                            Color(red: 0.95, green: 0.35, blue: 0.55).opacity(0.80),
                            Color(red: 0.98, green: 0.78, blue: 0.22).opacity(0.75)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 78, height: 18)
                .rotationEffect(.degrees(Double(atan2(light.lightY, light.lightX)) * 180 / .pi + 28))
                .blur(radius: 0.4)

            Capsule()
                .fill(Color.white.opacity(0.35))
                .frame(width: 54, height: 6)
                .rotationEffect(.degrees(Double(atan2(light.lightY, light.lightX)) * 180 / .pi + 28))
                .offset(y: -3)
        }
        .opacity(0.92)
    }
}
