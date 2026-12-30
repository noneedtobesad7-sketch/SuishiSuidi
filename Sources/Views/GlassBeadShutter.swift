import SwiftUI
import UIKit

struct GlassBeadShutter: View {
    @ObservedObject var location: LocationService
    let enabled: Bool
    let action: () -> Void

    @StateObject private var lighting = SunLightingController()
    @StateObject private var spin = BeadSpinController()
    @State private var pressed = false
    @State private var dragMoved = false
    @Environment(\.scenePhase) private var scenePhase

    private let beadSize: CGFloat = 106

    var body: some View {
        let light = lighting.state
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !spin.isCoasting)) { timeline in
            bead(light, angle: spin.displayedAngle(at: timeline.date))
                .scaleEffect(pressed ? 0.94 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pressed)
        }
        .frame(width: beadSize, height: beadSize)
        .contentShape(Circle())
        .opacity(enabled ? 1 : 0.5)
        .gesture(shutterGesture)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("拍照")
        .accessibilityHint("拖动可以转动玻璃珠，轻点拍照")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard enabled else { return }
            action()
        }
        .onAppear {
            lighting.start(location: location)
        }
        .onDisappear {
            lighting.stop()
            spin.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                lighting.start(location: location)
            } else if phase == .background {
                lighting.stop()
                spin.stop()
            }
        }
        .onChange(of: location.coordinate) { _, _ in
            lighting.refreshSolar(location: location)
        }
    }

    private var shutterGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard enabled else { return }
                pressed = true
                let distance = hypot(value.translation.width, value.translation.height)
                if distance > 8 {
                    dragMoved = true
                    spin.drag(to: value.location, center: CGPoint(x: beadSize / 2, y: beadSize / 2))
                }
            }
            .onEnded { value in
                pressed = false
                guard enabled else { return }
                let distance = hypot(value.translation.width, value.translation.height)
                if dragMoved || distance > 12 {
                    spin.endDrag()
                    dragMoved = false
                    return
                }
                dragMoved = false
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                action()
            }
    }

    private func bead(_ light: SunLightState, angle: Double) -> some View {
        let lightAngle = Double(atan2(light.lightY, light.lightX)) * 180 / .pi
        let travel = beadSize * 0.30

        return ZStack {
            Circle()
                .fill(Color.white.opacity(0.02))
                .glassEffect(.clear, in: .circle)

            // Interior detail rotates with the finger. Lighting stays fixed to the sun.
            beadInterior
                .rotationEffect(.radians(angle))
                .clipShape(Circle())

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.10 * light.intensity),
                            Color.clear,
                            Color.black.opacity(0.10),
                            Color.black.opacity(0.30)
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

            Ellipse()
                .fill(Color.white.opacity(0.28 * light.intensity))
                .frame(width: 28, height: 12)
                .blur(radius: 3.4)
                .offset(x: -light.lightX * travel, y: -light.lightY * travel)
                .blendMode(.plusLighter)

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

    private var beadInterior: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
                .padding(16)
            Circle()
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                .padding(30)

            Capsule()
                .fill(Color.white.opacity(0.10))
                .frame(width: 62, height: 1.2)
                .offset(y: -8)
            Capsule()
                .fill(Color.black.opacity(0.10))
                .frame(width: 48, height: 1)
                .offset(y: 14)

            ForEach(0..<7, id: \.self) { index in
                Circle()
                    .fill(Color.white.opacity(index.isMultiple(of: 2) ? 0.22 : 0.12))
                    .frame(width: index.isMultiple(of: 3) ? 3.2 : 2.2, height: index.isMultiple(of: 3) ? 3.2 : 2.2)
                    .offset(
                        x: CGFloat(cos(Double(index) * 0.9)) * 22,
                        y: CGFloat(sin(Double(index) * 1.3)) * 18
                    )
            }
        }
        .frame(width: beadSize, height: beadSize)
    }
}

@MainActor
final class BeadSpinController: ObservableObject {
    @Published private(set) var isCoasting = false
    @Published private(set) var liveAngle: Double = 0

    private var angle: Double = 0
    private var velocity: Double = 0
    private var lastDragAngle: Double?
    private var lastDragTime: Date?
    private var coastStart: Date?
    private var coastAngle: Double = 0
    private var coastVelocity: Double = 0
    private var lastHapticStep = 0

    func displayedAngle(at date: Date) -> Double {
        guard isCoasting, let coastStart else { return liveAngle }
        let elapsed = date.timeIntervalSince(coastStart)
        let decay = 2.4
        // Integral of v0 * e^(-decay * t)
        return coastAngle + coastVelocity / decay * (1 - exp(-decay * elapsed))
    }

    func drag(to point: CGPoint, center: CGPoint) {
        isCoasting = false
        coastStart = nil
        let current = atan2(point.y - center.y, point.x - center.x)
        let now = Date()
        if let lastDragAngle, let lastDragTime {
            var delta = current - lastDragAngle
            if delta > .pi { delta -= 2 * .pi }
            if delta < -.pi { delta += 2 * .pi }
            angle += delta
            liveAngle = angle
            let dt = max(now.timeIntervalSince(lastDragTime), 1.0 / 120.0)
            velocity = delta / dt
            tickIfNeeded()
        }
        lastDragAngle = current
        lastDragTime = now
    }

    func endDrag() {
        lastDragAngle = nil
        lastDragTime = nil
        let clamped = max(-18, min(18, velocity))
        guard abs(clamped) > 0.35 else {
            velocity = 0
            isCoasting = false
            return
        }
        coastAngle = angle
        coastVelocity = clamped
        coastStart = Date()
        isCoasting = true
        velocity = 0

        let duration = min(1.6, abs(clamped) / 2.4)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard self.isCoasting, let coastStart = self.coastStart else { return }
            self.angle = self.displayedAngle(at: Date())
            self.liveAngle = self.angle
            self.isCoasting = false
            self.coastStart = nil
            _ = coastStart
        }
    }

    func stop() {
        isCoasting = false
        coastStart = nil
        velocity = 0
        lastDragAngle = nil
    }

    private func tickIfNeeded() {
        let step = Int((angle / (.pi / 7)).rounded(.towardZero))
        guard step != lastHapticStep else { return }
        lastHapticStep = step
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
