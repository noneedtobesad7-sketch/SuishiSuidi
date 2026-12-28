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
    @State private var shutterPressed = false
    @State private var lastHapticEV: Float = 0
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 10) {
                telemetryBar
                viewfinder
                exposureStrip
                shutterBar
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .onAppear {
            location.start()
            camera.start()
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
    }

    private var telemetryBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                telemetryItem("SHUTTER", camera.shutterText)
                telemetryItem("ISO", camera.isoText)
                telemetryItem("WB", camera.wbText)
                telemetryItem("FOCUS", camera.focusText)
                telemetryItem("METER", camera.meterText)
            }
            .padding(.vertical, 6)

            if location.isReducedAccuracy {
                Text("精确位置已关闭，地点可能不够准")
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func telemetryItem(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color.white.opacity(0.42))
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private var viewfinder: some View {
        ZStack {
            CameraPreviewView(session: camera.session) { layerPoint, devicePoint in
                camera.focusAndExpose(at: devicePoint)
                focusPoint = layerPoint
                focusVisible = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    if focusPoint == layerPoint {
                        withAnimation(.easeOut(duration: 0.35)) {
                            focusVisible = false
                        }
                    }
                }
            }

            if editor.showGrid {
                GridOverlay()
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                WatermarkOverlay(
                    timeText: WatermarkFormatter.timeString(
                        editor.timeOverride ?? context.date,
                        format: editor.timeFormat
                    ),
                    locationText: editor.displayedLocation(fallback: location.placeName),
                    coordinateText: editor.showCoordinates
                        ? WatermarkFormatter.coordinateString(
                            editor.displayedCoordinate(fallback: location.coordinate)
                        )
                        : "",
                    onTapTime: onEditTime,
                    onTapLocation: onEditLocation
                )
            }

            if let focusPoint, focusVisible {
                FocusReticle(point: focusPoint)
                    .transition(.opacity)
            }

            VStack {
                HStack {
                    viewfinderCircleButton(flashIcon, disabled: camera.position == .front || !camera.isAuthorized) {
                        camera.toggleFlash()
                    }
                    .accessibilityLabel("闪光灯")
                    Spacer()
                    viewfinderCircleButton("gearshape.fill") {
                        onEditFormat()
                    }
                    .accessibilityLabel("格式与网格")
                }
                .padding(12)

                Spacer()

                zoomPills
                    .padding(.bottom, 14)
            }

            if !camera.isAuthorized {
                permissionOverlay
            } else if !camera.isReady {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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

    private var zoomPills: some View {
        HStack(spacing: 8) {
            ForEach(camera.zoomPresets) { preset in
                let active = abs(camera.zoomFactor - preset.factor) < 0.12
                Button {
                    camera.setZoom(preset.factor, animated: true)
                    zoomBase = preset.factor
                } label: {
                    Text(preset.label)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(
                            Circle().fill(active ? Color(red: 0.898, green: 0.224, blue: 0.208) : Color.black.opacity(0.45))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(preset.label)毫米")
            }
        }
    }

    private var exposureStrip: some View {
        VStack(spacing: 6) {
            Text("EV OFFSET")
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Color(red: 0.898, green: 0.224, blue: 0.208))

            HStack(spacing: 12) {
                Button {
                    camera.setExposureBias(0)
                    lastHapticEV = 0
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plusminus.circle")
                            .font(.system(size: 22, weight: .medium))
                        Text(evReadout)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .frame(width: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重置曝光")

                ExposureRulerSlider(
                    value: camera.exposureBias,
                    range: camera.minExposureBias...max(camera.maxExposureBias, camera.minExposureBias + 0.1)
                ) { newValue in
                    camera.setExposureBias(newValue)
                    if abs(newValue - lastHapticEV) >= 0.1 {
                        lastHapticEV = newValue
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }

                Button(action: onEditWatermark) {
                    VStack(spacing: 4) {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 20, weight: .medium))
                        Text("水印")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("水印")
            }
        }
        .padding(.horizontal, 4)
    }

    private var shutterBar: some View {
        HStack {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                libraryThumb
            }
            .buttonStyle(.plain)
            .accessibilityLabel("相册")

            Spacer()

            Button(action: onCapture) {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 74, height: 74)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 60, height: 60)
                        .scaleEffect(shutterPressed ? 0.88 : 1)
                }
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        withAnimation(.easeOut(duration: 0.08)) {
                            shutterPressed = true
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.easeOut(duration: 0.12)) {
                            shutterPressed = false
                        }
                    }
            )
            .disabled(!camera.isReady || camera.isCapturing)
            .opacity((camera.isReady && !camera.isCapturing) ? 1 : 0.5)
            .accessibilityLabel("拍照")

            Spacer()

            Button(action: camera.switchCamera) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(camera.isCapturing)
            .accessibilityLabel("切换摄像头")
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private var libraryThumb: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.12))
                .frame(width: 48, height: 48)
            if let thumbnail = editor.lastThumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white)
            }
        }
    }

    private var permissionOverlay: some View {
        VStack(spacing: 10) {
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
            .buttonStyle(.borderedProminent)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.82))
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

    private func viewfinderCircleButton(
        _ systemName: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Color.black.opacity(0.45), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    private func hideFocus() {
        focusPoint = nil
        focusVisible = false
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

private struct ExposureRulerSlider: View {
    let value: Float
    let range: ClosedRange<Float>
    let onChange: (Float) -> Void

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let span = max(range.upperBound - range.lowerBound, 0.1)
            let progress = CGFloat((value - range.lowerBound) / span)
            let tickCount = 21

            ZStack {
                HStack(spacing: 0) {
                    ForEach(0..<tickCount, id: \.self) { index in
                        let isCenter = index == tickCount / 2
                        Rectangle()
                            .fill(isCenter ? Color(red: 0.898, green: 0.224, blue: 0.208) : Color.white.opacity(index % 5 == 0 ? 0.85 : 0.38))
                            .frame(width: isCenter ? 2 : 1, height: isCenter ? 22 : (index % 5 == 0 ? 14 : 8))
                        if index < tickCount - 1 {
                            Spacer(minLength: 0)
                        }
                    }
                }

                Rectangle()
                    .fill(Color.white)
                    .frame(width: 2, height: 26)
                    .offset(x: (progress - 0.5) * width)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let x = min(max(gesture.location.x, 0), width)
                        let next = range.lowerBound + Float(x / width) * span
                        onChange(next)
                    }
            )
        }
        .frame(height: 32)
    }
}

private struct FocusReticle: View {
    let point: CGPoint

    var body: some View {
        GeometryReader { geometry in
            let box: CGFloat = 68
            let x = min(max(point.x, box / 2), geometry.size.width - box / 2)
            let y = min(max(point.y, box / 2), geometry.size.height - box / 2)
            RoundedRectangle(cornerRadius: 3)
                .stroke(Color.white.opacity(0.92), lineWidth: 1.2)
                .frame(width: box, height: box)
                .position(x: x, y: y)
        }
        .allowsHitTesting(false)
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
            .stroke(Color.white.opacity(0.35), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}
