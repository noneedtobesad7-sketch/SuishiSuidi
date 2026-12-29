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
    @State private var showPreciseLocationPrompt = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            GalleryWallBackground()

            VStack(spacing: 10) {
                galleryPlaque
                framedViewfinder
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

    private var galleryPlaque: some View {
        VStack(spacing: 5) {
            Text("随时随地")
                .font(.system(size: 12, weight: .medium, design: .serif))
                .tracking(3.2)
                .foregroundStyle(GalleryTheme.ivory.opacity(0.88))

            HStack(spacing: 0) {
                plaqueItem("快门", camera.shutterText)
                plaqueItem("ISO", camera.isoText)
                plaqueItem("白平衡", camera.wbText)
                plaqueItem("对焦", camera.focusText)
                plaqueItem("测光", camera.meterText)
            }

            if location.isReducedAccuracy {
                Button {
                    presentPreciseLocationPrompt()
                } label: {
                    Text("精确位置未开启")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(GalleryTheme.ivory.opacity(0.92))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(GalleryTheme.walnut.opacity(0.85), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("临时开启精确位置，或前往设置")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(GalleryTheme.plaque.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(GalleryTheme.brass.opacity(0.28), lineWidth: 0.8)
                )
        )
    }

    private func plaqueItem(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium, design: .serif))
                .tracking(0.4)
                .foregroundStyle(GalleryTheme.stone.opacity(0.85))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(GalleryTheme.ivory)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private var framedViewfinder: some View {
        GalleryPictureFrame {
            viewfinder
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                            editor.displayedCoordinate(fallback: location.displayedCoordinate),
                            approximate: editor.displayedCoordinatesAreApproximate(
                                liveApproximate: location.coordinatesAreApproximate
                            )
                        )
                        : "",
                    showsPreciseLocationHint: location.isReducedAccuracy
                        && editor.locationOverride == nil,
                    onTapTime: onEditTime,
                    onTapLocation: onEditLocation,
                    onTapPreciseLocationHint: presentPreciseLocationPrompt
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
                .padding(10)

                Spacer()

                zoomPills
                    .padding(.bottom, 12)
            }

            if !camera.isAuthorized {
                permissionOverlay
            } else if !camera.isReady {
                ProgressView()
                    .tint(GalleryTheme.ivory)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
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
                        .foregroundStyle(active ? GalleryTheme.ink : GalleryTheme.ivory)
                        .frame(width: 38, height: 38)
                        .background(
                            Circle().fill(active ? GalleryTheme.brass : Color.black.opacity(0.42))
                        )
                        .overlay(
                            Circle()
                                .stroke(GalleryTheme.ivory.opacity(active ? 0.0 : 0.28), lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(preset.label)毫米")
            }
        }
    }

    private var exposureStrip: some View {
        VStack(spacing: 6) {
            Text("曝光")
                .font(.system(size: 11, weight: .medium, design: .serif))
                .tracking(1.6)
                .foregroundStyle(GalleryTheme.brass)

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
                    .foregroundStyle(GalleryTheme.ivory)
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
                    .foregroundStyle(GalleryTheme.ivory)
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
                        .stroke(GalleryTheme.ivory, lineWidth: 3.5)
                        .frame(width: 74, height: 74)
                    Circle()
                        .stroke(GalleryTheme.brass.opacity(0.85), lineWidth: 1.2)
                        .frame(width: 66, height: 66)
                    Circle()
                        .fill(GalleryTheme.ivory)
                        .frame(width: 56, height: 56)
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
                    .foregroundStyle(GalleryTheme.ivory)
                    .frame(width: 48, height: 48)
                    .background(GalleryTheme.plaque, in: Circle())
                    .overlay(
                        Circle()
                            .stroke(GalleryTheme.brass.opacity(0.35), lineWidth: 0.8)
                    )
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
                .fill(GalleryTheme.plaque)
                .frame(width: 48, height: 48)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(GalleryTheme.brass.opacity(0.4), lineWidth: 0.9)
                )
            if let thumbnail = editor.lastThumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(GalleryTheme.ivory)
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
                .foregroundStyle(GalleryTheme.stone)
            Button("打开设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(GalleryTheme.brassDeep)
        }
        .foregroundStyle(GalleryTheme.ivory)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GalleryTheme.wall.opacity(0.88))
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
                .foregroundStyle(GalleryTheme.ivory)
                .frame(width: 38, height: 38)
                .background(Color.black.opacity(0.42), in: Circle())
                .overlay(
                    Circle()
                        .stroke(GalleryTheme.ivory.opacity(0.22), lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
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
                            .fill(isCenter ? GalleryTheme.brass : GalleryTheme.ivory.opacity(index % 5 == 0 ? 0.82 : 0.34))
                            .frame(width: isCenter ? 2 : 1, height: isCenter ? 22 : (index % 5 == 0 ? 14 : 8))
                        if index < tickCount - 1 {
                            Spacer(minLength: 0)
                        }
                    }
                }

                Rectangle()
                    .fill(GalleryTheme.ivory)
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
                .stroke(GalleryTheme.ivory.opacity(0.94), lineWidth: 1.2)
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
            .stroke(GalleryTheme.ivory.opacity(0.38), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
    }
}
