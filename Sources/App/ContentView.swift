import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var editor = EditorState()
    @StateObject private var camera = CameraController()
    @StateObject private var location = LocationService()

    @State private var showingWatermarkSheet = false
    @State private var baselineDate = Date()
    @State private var baselineLocation = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch editor.mode {
            case .camera:
                CameraScreen(
                    camera: camera,
                    location: location,
                    editor: editor,
                    onCapture: capture,
                    onEditWatermark: openWatermarkEditor
                )
            case .review:
                ReviewScreen(
                    editor: editor,
                    onEditWatermark: openWatermarkEditor,
                    onSave: save,
                    onCancel: {
                        editor.cancelReview()
                    }
                )
            }

            if editor.isSaving {
                Color.black.opacity(0.4).ignoresSafeArea()
                ProgressView("保存中…")
                    .padding()
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
            }

            if let toast = editor.toast {
                VStack {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.78), in: Capsule())
                        .padding(.top, 18)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showingWatermarkSheet) {
            WatermarkEditorView(
                editor: editor,
                baselineDate: baselineDate,
                baselineLocation: baselineLocation
            )
        }
        .alert(
            "出错了",
            isPresented: Binding(
                get: { editor.saveError != nil },
                set: { if !$0 { editor.saveError = nil } }
            )
        ) {
            Button("好", role: .cancel) {
                editor.saveError = nil
            }
        } message: {
            Text(editor.saveError ?? "")
        }
    }

    private func openWatermarkEditor() {
        if editor.mode == .review {
            baselineDate = editor.capturedAt
            baselineLocation = editor.capturedLocation
        } else {
            baselineDate = Date()
            baselineLocation = location.placeName
        }
        showingWatermarkSheet = true
    }

    private func capture() {
        Task { @MainActor in
            let captureDate = Date()
            let capturedLocation = location.placeName
            do {
                let image = try await camera.capturePhoto()
                editor.enterReview(
                    image: image,
                    capturedAt: captureDate,
                    capturedLocation: capturedLocation
                )
            } catch {
                editor.saveError = "拍照失败：\(error.localizedDescription)"
            }
        }
    }

    private func save() {
        guard let image = editor.capturedImage, !editor.isSaving else { return }
        let timeText = WatermarkFormatter.timeString(
            editor.timeOverride ?? editor.capturedAt
        )
        let locationText = (editor.locationOverride ?? editor.capturedLocation)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let annotations = editor.annotations

        editor.isSaving = true
        Task { @MainActor in
            let rendered = ImageComposer.render(
                image: image,
                timeText: timeText,
                locationText: locationText,
                annotations: annotations
            )
            do {
                try await PhotoSaver.saveWithoutMetadata(rendered)
                editor.finishAfterSave()
            } catch {
                editor.isSaving = false
                editor.saveError = error.localizedDescription
            }
        }
    }
}
