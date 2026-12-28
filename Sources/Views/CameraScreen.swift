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

    @State private var showGrid = false
    @State private var zoomBase: CGFloat = 1.0
    @State private var pickerItem: PhotosPickerItem?
    @State private var focusPoint: CGPoint?
    @State private var showExposureSlider = false
    @State private var exposureDraft: Float = 0
    @State private var previewSize: CGSize = .zero
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            PaletteBackground()

            VStack(spacing: 10) {
                topPaintRow
                preview
                hint
                bottomPaletteRow
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .onAppear {
            location.start()
            camera.start()
        }
        .onDisappear {
            camera.stop()
        }
        .onChange(of: camera.position) { _, _ in
            zoomBase = 1
            focusPoint = nil
            showExposureSlider = false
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

    private var topPaintRow: some View {
        ZStack {
            HStack(spacing: 10) {
                paintChip("格式", color: Color(red: 0.86, green: 0.55, blue: 0.22), action: onEditFormat)
                paintChip("水印", color: Color(red: 0.25, green: 0.48, blue: 0.78), action: onEditWatermark)

                if editor.hasManualOverrides {
                    Text("手动")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.yellow.opacity(0.28), in: Capsule())
                        .foregroundStyle(.yellow)
                }

                Spacer()

                Button {
                    showGrid.toggle()
                } label: {
                    Image(systemName: "grid")
                        .font(.title3)
                        .frame(width: 42, height: 42)
                        .background(
                            paintFill(
                                showGrid
                                    ? Color(red: 0.28, green: 0.62, blue: 0.42)
                                    : Color(red: 0.38, green: 0.55, blue: 0.36)
                            ),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .accessibilityLabel("网格")
            }

            Button(action: camera.toggleFlash) {
                Image(systemName: flashIcon)
                    .font(.title3)
                    .frame(width: 42, height: 42)
                    .background(paintFill(Color(red: 0.93, green: 0.78, blue: 0.22)), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(camera.position == .front || !camera.isAuthorized)
            .opacity(camera.position == .front ? 0.4 : 1)
            .accessibilityLabel("闪光灯")
        }
    }

    private var preview: some View {
        ZStack {
            CameraPreviewView(session: camera.session) { layerPoint, devicePoint in
                camera.focusAndExpose(at: devicePoint)
                focusPoint = layerPoint
                exposureDraft = camera.exposureBias
                showExposureSlider = true
            }

            if showGrid {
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

            if let focusPoint {
                FocusBoxOverlay(point: focusPoint)
            }

            if !camera.isAuthorized {
                permissionOverlay
            } else if !camera.isReady {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color(red: 0.45, green: 0.30, blue: 0.16).opacity(0.55), lineWidth: 3)
        )
        .overlay(alignment: .topLeading) {
            if showExposureSlider, let focusPoint {
                exposureSlider(at: focusPoint)
            }
        }
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { previewSize = geometry.size }
                    .onChange(of: geometry.size) { _, newSize in
                        previewSize = newSize
                    }
            }
        )
        .contentShape(Rectangle())
        .gesture(
            MagnificationGesture()
                .onChanged { value in
                    camera.setZoom(zoomBase * value)
                }
                .onEnded { value in
                    zoomBase = min(
                        max(zoomBase * value, 1),
                        camera.maxZoomFactor
                    )
                }
        )
    }

    private var hint: some View {
        Text("点按预览对焦，旁边滑条可调曝光")
            .font(.footnote)
            .foregroundStyle(Color(red: 0.32, green: 0.22, blue: 0.12).opacity(0.85))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bottomPaletteRow: some View {
        HStack(alignment: .center) {
            PhotosPicker(selection: $pickerItem, matching: .images) {
                libraryThumb
            }
            .buttonStyle(.plain)
            .accessibilityLabel("相册")

            Spacer()

            ZStack {
                Ellipse()
                    .fill(Color(red: 0.42, green: 0.28, blue: 0.16).opacity(0.55))
                    .frame(width: 118, height: 92)
                    .overlay(
                        Ellipse()
                            .stroke(Color(red: 0.30, green: 0.18, blue: 0.10).opacity(0.7), lineWidth: 3)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)

                Button(action: onCapture) {
                    ZStack {
                        Circle()
                            .stroke(Color.white, lineWidth: 4)
                            .frame(width: 78, height: 78)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 64, height: 64)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!camera.isReady || camera.isCapturing)
                .opacity((camera.isReady && !camera.isCapturing) ? 1 : 0.5)
                .accessibilityLabel("拍照")
            }

            Spacer()

            Button(action: camera.switchCamera) {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.title3)
                    .frame(width: 54, height: 54)
                    .background(paintFill(Color(red: 0.55, green: 0.32, blue: 0.62)), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(camera.isCapturing)
            .accessibilityLabel("切换摄像头")
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }

    private var libraryThumb: some View {
        ZStack {
            Circle()
                .fill(paintFill(Color(red: 0.78, green: 0.33, blue: 0.28)))
                .frame(width: 54, height: 54)
            if let thumbnail = editor.lastThumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 46, height: 46)
                    .clipShape(Circle())
            } else {
                Image(systemName: "photo.on.rectangle")
                    .font(.title3)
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
        camera.flashMode == .on ? "bolt.fill" : "bolt.slash.fill"
    }

    private func exposureSlider(at point: CGPoint) -> some View {
        let sliderHeight: CGFloat = 120
        let x = min(max(point.x + 54, 22), max(previewSize.width - 22, 22))
        let y = min(max(point.y, 70), max(previewSize.height - 70, 70))

        return VStack(spacing: 4) {
            Image(systemName: "sun.max.fill")
                .font(.caption)
                .foregroundStyle(.yellow)
            Slider(
                value: Binding(
                    get: { Double(exposureDraft) },
                    set: { value in
                        exposureDraft = Float(value)
                        camera.setExposureBias(Float(value))
                    }
                ),
                in: Double(camera.minExposureBias)...Double(max(camera.maxExposureBias, camera.minExposureBias + 0.1))
            )
            .rotationEffect(.degrees(-90))
            .frame(width: sliderHeight, height: 28)
            .tint(.yellow)
        }
        .frame(width: 40, height: sliderHeight + 22)
        .contentShape(Rectangle())
        .offset(x: x - 20, y: y - (sliderHeight + 22) / 2)
    }

    private func paintChip(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(paintFill(color), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func paintFill(_ color: Color) -> Color {
        color.opacity(0.92)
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

private struct PaletteBackground: View {
    var body: some View {
        ZStack {
            Color(red: 0.78, green: 0.60, blue: 0.38)
                .ignoresSafeArea()

            GeometryReader { geometry in
                Ellipse()
                    .fill(Color(red: 0.70, green: 0.50, blue: 0.30).opacity(0.55))
                    .frame(width: geometry.size.width * 1.15, height: geometry.size.height * 0.92)
                    .position(x: geometry.size.width * 0.52, y: geometry.size.height * 0.50)

                Circle()
                    .fill(Color(red: 0.86, green: 0.42, blue: 0.28).opacity(0.35))
                    .frame(width: 46, height: 46)
                    .position(x: 28, y: geometry.size.height * 0.22)

                Circle()
                    .fill(Color(red: 0.28, green: 0.52, blue: 0.78).opacity(0.32))
                    .frame(width: 38, height: 38)
                    .position(x: geometry.size.width - 26, y: geometry.size.height * 0.30)

                Circle()
                    .fill(Color(red: 0.92, green: 0.78, blue: 0.28).opacity(0.30))
                    .frame(width: 34, height: 34)
                    .position(x: 34, y: geometry.size.height * 0.72)
            }
            .ignoresSafeArea()
        }
    }
}

private struct FocusBoxOverlay: View {
    let point: CGPoint

    var body: some View {
        GeometryReader { geometry in
            let box: CGFloat = 72
            let x = min(max(point.x, box / 2), geometry.size.width - box / 2)
            let y = min(max(point.y, box / 2), geometry.size.height - box / 2)
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.yellow, lineWidth: 1.5)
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
