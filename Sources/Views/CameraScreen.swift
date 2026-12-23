import SwiftUI
import UIKit

struct CameraScreen: View {
    @ObservedObject var camera: CameraController
    @ObservedObject var location: LocationService
    @ObservedObject var editor: EditorState

    let onCapture: () -> Void
    let onEditWatermark: () -> Void

    @State private var showGrid = false
    @State private var zoomBase: CGFloat = 1.0
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 12) {
            topBar
            Spacer(minLength: 0)
            preview
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            location.start()
            camera.start()
        }
        .onDisappear {
            camera.stop()
        }
        .onChange(of: camera.position) { _, _ in
            zoomBase = 1
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                location.start()
                camera.start()
            } else if newPhase == .background {
                camera.stop()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: onEditWatermark) {
                Label("水印", systemImage: "textformat")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)

            if editor.hasManualOverrides {
                Text("手动")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.yellow.opacity(0.25), in: Capsule())
                    .foregroundStyle(.yellow)
            }

            Spacer()

            Button {
                showGrid.toggle()
            } label: {
                Image(systemName: "grid")
                    .font(.title3)
                    .frame(width: 40, height: 40)
                    .background(
                        Color.white.opacity(showGrid ? 0.22 : 0.12),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .accessibilityLabel("网格")
        }
    }

    private var preview: some View {
        ZStack(alignment: .bottomLeading) {
            CameraPreviewView(session: camera.session)

            if showGrid {
                GridOverlay()
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                WatermarkOverlay(
                    timeText: WatermarkFormatter.timeString(editor.timeOverride ?? context.date),
                    locationText: effectiveLocation
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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

    private var footer: some View {
        HStack {
            Button(action: camera.toggleFlash) {
                Image(systemName: flashIcon)
                    .font(.title3)
                    .frame(width: 52, height: 52)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(camera.position == .front || !camera.isAuthorized)
            .opacity(camera.position == .front ? 0.4 : 1)
            .accessibilityLabel("闪光灯")

            Spacer()

            Button(action: onCapture) {
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                        .frame(width: 80, height: 80)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 66, height: 66)
                }
            }
            .buttonStyle(.plain)
            .disabled(!camera.isReady || camera.isCapturing)
            .opacity((camera.isReady && !camera.isCapturing) ? 1 : 0.5)
            .accessibilityLabel("拍照")

            Spacer()

            Button(action: camera.switchCamera) {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.title3)
                    .frame(width: 52, height: 52)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(camera.isCapturing)
            .accessibilityLabel("切换摄像头")
        }
        .padding(.horizontal, 20)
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

    private var effectiveLocation: String {
        (editor.locationOverride ?? location.placeName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var flashIcon: String {
        camera.flashMode == .on ? "bolt.fill" : "bolt.slash.fill"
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
