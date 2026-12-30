import SwiftUI
import PhotosUI
import UIKit

struct CameraScreen: View {
    @ObservedObject var camera: CameraController
    @ObservedObject var location: LocationService
    @ObservedObject var editor: EditorState

    let onCapture: () -> Void
    let onEditWatermark: () -> Void
    let onEditTime: () -> Void
    let onEditLocation: () -> Void
    let onEditFormat: () -> Void
    let onImportPhoto: (UIImage) -> Void

    @State private var zoomBase: CGFloat = 1.0
    @State private var pickerItem: PhotosPickerItem?
    @State private var focusPoint: CGPoint?
    @State private var focusVisible = false
    @State private var focusToken = 0
    @State private var lastHapticEV: Float = 0
    @State private var showPreciseLocationPrompt = false
    @State private var showExposureSlider = false
    @Namespace private var glassNamespace
    @State private var orbMotion = OrbMotionModel()
    @State private var orbCenter = CGPoint.zero
    @State private var orbZoomRadius: CGFloat = 132
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    static var isUISnapshot: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiSnapshot")
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            previewLayer
                .ignoresSafeArea()
                .onPreferenceChange(OrbFrameKey.self) { frame in
                    guard frame != .zero else { return }
                    let center = CGPoint(x: frame.midX, y: frame.midY)
                    orbMotion.center = center
                    orbMotion.radius = min(frame.width, frame.height) / 2
                    orbCenter = center
                }

            VStack(spacing: 12) {
                topBar
                if location.isReducedAccuracy {
                    preciseLocationPill
                }
                Spacer(minLength: 0)
                    .allowsHitTesting(false)
                if showExposureSlider {
                    exposurePanel
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                shutterCluster
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .coordinateSpace(name: "camera")
        .onAppear {
            if CameraScreen.isUISnapshot {
                location.prepareUISnapshot()
            } else {
                location.start()
                camera.start()
            }
            zoomBase = camera.zoomFactor
        }
        .onDisappear {
            camera.stop()
        }
        .onChange(of: camera.position) { _, _ in
            zoomBase = 1
            hideFocus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard !CameraScreen.isUISnapshot else { return }
            if newPhase == .active {
                location.start()
                camera.start()
            } else if newPhase == .background {
                camera.stop()
            }
        }
        .onChange(of: pickerItem) { _, newItem in
            guard let newItem else { return }
            Task { await importPhoto(newItem) }
        }
        .onChange(of: location.isPreciseLocation) { _, isPrecise in
            if isPrecise {
                showPreciseLocationPrompt = false
            }
        }
        .confirmationDialog(
            "精确位置未开启",
            isPresented: $showPreciseLocationPrompt,
            titleVisibility: .visible
        ) {
            Button("临时开启精确位置") {
                location.requestTemporaryPreciseLocation()
            }
            Button("打开设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("未开启时，地点只显示到区/县，经纬度约为 1 公里精度。可临时开启精确位置，或到系统设置里打开。")
        }
    }

    private var previewLayer: some View {
        ZStack {
            if CameraScreen.isUISnapshot {
                SnapshotCameraBackground()
            } else {
                CameraPreviewView(
                    session: camera.session,
                    onTap: { layerPoint, devicePoint in
                        camera.focusAndExpose(at: devicePoint)
                        showFocus(at: layerPoint)
                    },
                    onLongPress: { layerPoint, devicePoint in
                        camera.lockFocusAndExposure(at: devicePoint)
                        showFocus(at: layerPoint)
                    }
                )
            }

            if editor.showGrid {
                GridOverlay()
            }

            LiveWatermarkClock(
                editor: editor,
                location: location,
                center: orbCenter,
                zoomRadius: orbZoomRadius,
                onTapTime: onEditTime,
                onTapLocation: onEditLocation
            )

            if let focusPoint, focusVisible {
                FocusReticle(point: focusPoint, locked: camera.isFocusLocked, token: focusToken)
                    .transition(.opacity)
            }

            if !CameraScreen.isUISnapshot && !camera.isAuthorized {
                permissionOverlay
            } else if !CameraScreen.isUISnapshot && !camera.isReady {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            MagnificationGesture()
                .onChanged { value in
                    camera.setZoom(zoomBase * value)
                }
                .onEnded { value in
                    let next = min(max(zoomBase * value, camera.minZoomFactor), camera.maxZoomFactor)
                    camera.setZoom(next)
                    zoomBase = next
                }
        )
    }

    private var topBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                glassCircleButton(
                    flashIcon,
                    disabled: camera.position == .front || !camera.isAuthorized
                ) {
                    camera.toggleFlash()
                }
                .accessibilityLabel("闪光灯")
                .glassEffectID("flash", in: glassNamespace)

                Spacer()

                glassCircleButton("plusminus") {
                    withAnimation(.snappy) {
                        showExposureSlider.toggle()
                    }
                }
                .accessibilityLabel("曝光补偿")
                .glassEffectID("exposure-toggle", in: glassNamespace)

                glassCircleButton("text.badge.plus", action: onEditWatermark)
                    .accessibilityLabel("水印")
                    .glassEffectID("watermark", in: glassNamespace)

                glassCircleButton("gearshape", action: onEditFormat)
                    .accessibilityLabel("格式与网格")
                    .glassEffectID("format", in: glassNamespace)
            }
        }
    }

    private var preciseLocationPill: some View {
        Button(action: presentPreciseLocationPrompt) {
            Label("精确位置未开启", systemImage: "location.slash")
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.glass)
        .accessibilityHint("临时开启精确位置，或前往设置")
    }

    private var exposurePanel: some View {
        HStack(spacing: 12) {
            Button {
                camera.setExposureBias(0)
                lastHapticEV = 0
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } label: {
                Text(evReadout)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .frame(minWidth: 40)
            }
            .buttonStyle(.glass)
            .accessibilityLabel("重置曝光")

            Slider(
                value: Binding(
                    get: { Double(camera.exposureBias) },
                    set: { newValue in
                        let bias = Float(newValue)
                        camera.setExposureBias(bias)
                        if abs(bias - lastHapticEV) >= 0.1 {
                            lastHapticEV = bias
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                    }
                ),
                in: Double(camera.minExposureBias)...Double(max(camera.maxExposureBias, camera.minExposureBias + 0.1))
            )
            .tint(.yellow)
            .accessibilityLabel("曝光补偿")

            Text(evReadout)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 36, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
        .glassEffectID("exposure-panel", in: glassNamespace)
    }

    private var shutterCluster: some View {
        GeometryReader { geometry in
            let presets = camera.zoomPresets
            let radius = min(geometry.size.width * 0.38, 132)
            let center = CGPoint(
                x: geometry.size.width / 2,
                y: geometry.size.height - 92
            )
            ZStack {
                arcItem(angle: 204, radius: radius, center: center) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        libraryThumb
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("相册")
                }

                ForEach(Array(presets.enumerated()), id: \.element.id) { index, preset in
                    let t = presets.count == 1 ? 0.5 : CGFloat(index) / CGFloat(max(presets.count - 1, 1))
                    let degrees = 150 - 120 * t
                    arcItem(angle: degrees, radius: radius, center: center) {
                        zoomPresetButton(preset)
                    }
                }

                arcItem(angle: -24, radius: radius, center: center) {
                    Button(action: camera.switchCamera) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.title3.weight(.semibold))
                            .frame(width: 52, height: 52)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(camera.isCapturing)
                    .accessibilityLabel("切换摄像头")
                }

                GlassBeadShutter(
                    location: location,
                    motion: orbMotion,
                    enabled: (CameraScreen.isUISnapshot || camera.isReady) && !camera.isCapturing,
                    action: onCapture
                )
                .position(center)
            }
        }
        .frame(height: 268)
        .onAppear {
            orbZoomRadius = min(UIScreen.main.bounds.width * 0.38, 132)
        }
    }

    private func arcItem<Content: View>(
        angle: CGFloat,
        radius: CGFloat,
        center: CGPoint,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let radians = angle * .pi / 180
        return content()
            .position(
                x: center.x + cos(radians) * radius,
                y: center.y - sin(radians) * radius
            )
    }

    private var libraryThumb: some View {
        ZStack {
            if let thumbnail = editor.lastThumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "photo")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
    }

    private var permissionOverlay: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill")
                .font(.largeTitle)
            Text("需要相机权限")
                .font(.headline)
            Text("允许后才能拍照")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("打开设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.glassProminent)
        }
        .padding(24)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.55))
    }

    private var flashIcon: String {
        switch camera.flashMode {
        case .on: return "bolt.fill"
        case .auto: return "bolt.badge.a"
        default: return "bolt.slash"
        }
    }

    private var evReadout: String {
        let value = camera.exposureBias
        if abs(value) < 0.05 { return "0.0" }
        return String(format: "%+.1f", value)
    }

    @ViewBuilder
    private func zoomPresetButton(_ preset: ZoomPreset) -> some View {
        let active = abs(camera.zoomFactor - preset.factor) < 0.12
        let label = zoomLabel(for: preset.factor)
        let button = Button {
            camera.setZoom(preset.factor, animated: true)
            zoomBase = preset.factor
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(minWidth: 36, minHeight: 36)
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel("\(label) 变焦")

        if active {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.glass)
        }
    }

    private func glassCircleButton(
        _ systemName: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    private func zoomLabel(for factor: CGFloat) -> String {
        if abs(factor - factor.rounded()) < 0.05 {
            return "\(Int(factor.rounded()))×"
        }
        let rounded = (factor * 10).rounded() / 10
        if abs(rounded - rounded.rounded()) < 0.05 {
            return "\(Int(rounded.rounded()))×"
        }
        return String(format: "%g×", rounded)
    }

    private func showFocus(at point: CGPoint) {
        focusPoint = point
        focusVisible = true
        focusToken += 1
        let token = focusToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if focusToken == token {
                withAnimation(.easeOut(duration: 0.35)) {
                    focusVisible = false
                }
            }
        }
    }

    private func hideFocus() {
        focusPoint = nil
        focusVisible = false
    }

    private func presentPreciseLocationPrompt() {
        location.requestTemporaryPreciseLocation()
        showPreciseLocationPrompt = true
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                editor.saveError = "无法读取这张照片"
                pickerItem = nil
                return
            }
            pickerItem = nil
            onImportPhoto(image)
        } catch {
            pickerItem = nil
            editor.saveError = "无法读取这张照片"
        }
    }
}

private struct LiveWatermarkClock: View {
    @ObservedObject var editor: EditorState
    @ObservedObject var location: LocationService
    let center: CGPoint
    let zoomRadius: CGFloat
    let onTapTime: () -> Void
    let onTapLocation: () -> Void

    var body: some View {
        Group {
            if CameraScreen.isUISnapshot {
                watermark(at: Date(timeIntervalSince1970: 1_798_675_200))
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    watermark(at: context.date)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("snapshot-watermark")
    }

    private func watermark(at date: Date) -> some View {
        ArcWatermarkOverlay(
            timeText: WatermarkFormatter.timeString(
                editor.timeOverride ?? date,
                format: editor.timeFormat
            ),
            locationText: editor.displayedLocation(fallback: location.placeName),
            coordinateText: editor.showCoordinates
                ? WatermarkFormatter.coordinateString(
                    editor.displayedCoordinate(fallback: location.displayedCoordinate),
                    approximate: editor.displayedCoordinatesAreApproximate(
                        liveApproximate: location.coordinatesAreApproximate
                    )
                )
                : "",
            center: center,
            zoomRadius: zoomRadius,
            onTapTime: onTapTime,
            onTapLocation: onTapLocation
        )
    }
}

private struct FocusReticle: View {
    let point: CGPoint
    let locked: Bool
    let token: Int

    @State private var lockedIn = false

    var body: some View {
        GeometryReader { geometry in
            let box: CGFloat = 78
            let x = min(max(point.x, box / 2), geometry.size.width - box / 2)
            let y = min(max(point.y, box / 2), geometry.size.height - box / 2)
            ZStack {
                FocusCross()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                    .shadow(color: .black.opacity(0.55), radius: 1.4)
                    .frame(width: box, height: box)
                    .scaleEffect(lockedIn ? 1 : 1.28)

                if locked {
                    Text("锁定")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 1)
                        .offset(y: 48)
                }
            }
            .position(x: x, y: y)
        }
        .allowsHitTesting(false)
        .onAppear { snapLock() }
        .onChange(of: token) { _, _ in
            lockedIn = false
            snapLock()
        }
    }

    private func snapLock() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
            lockedIn = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

private struct FocusCross: Shape {
    func path(in rect: CGRect) -> Path {
        let arm: CGFloat = 16
        let gap: CGFloat = 7
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.midY - gap - arm))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.midY - gap))
        path.move(to: CGPoint(x: rect.midX, y: rect.midY + gap))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.midY + gap + arm))
        path.move(to: CGPoint(x: rect.midX - gap - arm, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX - gap, y: rect.midY))
        path.move(to: CGPoint(x: rect.midX + gap, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX + gap + arm, y: rect.midY))
        return path
    }
}

private struct SnapshotCameraBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.72, green: 0.38, blue: 0.28),
                Color(red: 0.86, green: 0.55, blue: 0.32),
                Color(red: 0.45, green: 0.28, blue: 0.22)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .topTrailing) {
            Rectangle()
                .fill(Color(red: 0.95, green: 0.78, blue: 0.42))
                .frame(width: 120, height: 180)
                .padding(.top, 80)
                .padding(.trailing, 24)
        }
        .ignoresSafeArea()
        .accessibilityIdentifier("snapshot-camera-background")
    }
}

private struct GridOverlay: View {
    var body: some View {
        GeometryReader { geometry in
            Path { path in
                for index in 1...2 {
                    let fraction = CGFloat(index) / 3
                    let x = geometry.size.width * fraction
                    let y = geometry.size.height * fraction
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.38), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}
