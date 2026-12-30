import SwiftUI
import UIKit
import simd

struct GlassBeadShutter: View {
    @ObservedObject var location: LocationService
    let motion: OrbMotionModel
    let enabled: Bool
    let action: () -> Void

    @StateObject private var lighting = SunLightingController()
    @StateObject private var spin = BeadSpinController()
    @State private var pressed = false
    @State private var dragMoved = false
    @State private var rippleStartedAt: Date?
    @State private var appearedAt = Date()
    @Environment(\.scenePhase) private var scenePhase

    private let beadSize: CGFloat = 106

    var body: some View {
        Group {
            if CameraScreen.isUISnapshot {
                LiquidGlassOrbView(motion: motion, time: 0)
                    .frame(width: beadSize, height: beadSize)
                    .clipShape(Circle())
                    .contentShape(Circle())
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: scenePhase != .active)) { timeline in
                    LiquidGlassOrbView(
                        motion: motion,
                        time: timeline.date.timeIntervalSince(appearedAt)
                    )
                    .frame(width: beadSize, height: beadSize)
                    .clipShape(Circle())
                    .contentShape(Circle())
                    .task(id: timeline.date) {
                        publish(at: timeline.date)
                    }
                }
            }
        }
        .frame(width: beadSize, height: beadSize)
        .scaleEffect(pressed ? 0.94 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pressed)
        .opacity(enabled ? 1 : 0.5)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: OrbFrameKey.self,
                    value: geometry.frame(in: .named("camera"))
                )
            }
        }
        .gesture(shutterGesture)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("snapshot-orb")
        .accessibilityLabel("拍照")
        .accessibilityHint("拖动可以转动玻璃珠，轻点拍照")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard enabled else { return }
            beginCaptureRipple()
        }
        .onAppear {
            appearedAt = Date()
            motion.radius = beadSize / 2
            if CameraScreen.isUISnapshot {
                motion.light = .fallback
                motion.time = 0
            } else {
                lighting.start(location: location)
            }
        }
        .onDisappear {
            lighting.stop()
            spin.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            guard !CameraScreen.isUISnapshot else { return }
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
        .onChange(of: lighting.state) { _, state in
            motion.light = state
        }
    }

    private func publish(at date: Date) {
        motion.orientation = spin.displayedOrientation(at: date)
        motion.time = date.timeIntervalSince(appearedAt)
        motion.light = lighting.state
        if let rippleStartedAt {
            motion.rippleAge = Float(date.timeIntervalSince(rippleStartedAt))
        } else {
            motion.rippleAge = -1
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
                    spin.drag(to: value.location, in: CGSize(width: beadSize, height: beadSize))
                    motion.orientation = spin.liveOrientation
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
                beginCaptureRipple()
            }
    }

    private func beginCaptureRipple() {
        rippleStartedAt = Date()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            action()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            rippleStartedAt = nil
        }
    }
}

struct OrbFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

@MainActor
final class BeadSpinController: ObservableObject {
    @Published private(set) var isCoasting = false
    @Published private(set) var liveOrientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))

    private var orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    private var lastVector: SIMD3<Float>?
    private var lastTime: Date?
    private var angularAxis = SIMD3<Float>(0, 1, 0)
    private var angularSpeed: Float = 0
    private var coastStart: Date?
    private var coastOrientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    private var coastAxis = SIMD3<Float>(0, 1, 0)
    private var coastSpeed: Float = 0

    func displayedOrientation(at date: Date) -> simd_quatf {
        guard isCoasting, let coastStart else { return liveOrientation }
        let elapsed = Float(date.timeIntervalSince(coastStart))
        let decay: Float = 2.2
        let angle = coastSpeed / decay * (1 - exp(-decay * elapsed))
        let delta = simd_quatf(angle: angle, axis: coastAxis)
        return simd_mul(delta, coastOrientation)
    }

    func drag(to point: CGPoint, in size: CGSize) {
        isCoasting = false
        coastStart = nil
        let current = Self.project(point, in: size)
        let now = Date()
        if let lastVector, let lastTime {
            let axisRaw = simd_cross(lastVector, current)
            let axisLength = simd_length(axisRaw)
            if axisLength > 0.0001 {
                let axis = axisRaw / axisLength
                let dot = max(-1, min(1, simd_dot(lastVector, current)))
                let angle = acos(dot)
                let delta = simd_quatf(angle: angle, axis: axis)
                orientation = simd_mul(delta, orientation)
                liveOrientation = orientation
                let dt = Float(max(now.timeIntervalSince(lastTime), 1.0 / 120.0))
                angularAxis = axis
                angularSpeed = angle / dt
            }
        }
        lastVector = current
        lastTime = now
    }

    func endDrag() {
        lastVector = nil
        lastTime = nil
        let speed = max(-14, min(14, angularSpeed))
        guard abs(speed) > 0.4 else {
            angularSpeed = 0
            isCoasting = false
            return
        }
        coastOrientation = orientation
        coastAxis = angularAxis
        coastSpeed = speed
        coastStart = Date()
        isCoasting = true
        angularSpeed = 0

        let duration = min(1.8, Double(abs(speed) / 2.2))
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard self.isCoasting else { return }
            self.orientation = self.displayedOrientation(at: Date())
            self.liveOrientation = self.orientation
            self.isCoasting = false
            self.coastStart = nil
        }
    }

    func stop() {
        isCoasting = false
        coastStart = nil
        angularSpeed = 0
        lastVector = nil
    }

    private static func project(_ point: CGPoint, in size: CGSize) -> SIMD3<Float> {
        let x = Float((point.x / max(size.width, 1)) * 2 - 1)
        let y = Float(1 - (point.y / max(size.height, 1)) * 2)
        let radius2 = x * x + y * y
        if radius2 < 1 {
            return simd_normalize(SIMD3(x, y, sqrt(1 - radius2)))
        }
        return simd_normalize(SIMD3(x, y, 0))
    }
}
