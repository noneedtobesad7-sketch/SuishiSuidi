import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var editor = EditorState()
    @StateObject private var camera = CameraController()
    @StateObject private var location = LocationService()

    @State private var editorFocus: WatermarkEditorFocus?
    @State private var showingFormatSheet = false
    @State private var baselineDate = Date()
    @State private var baselineLocation = ""
    @State private var baselineCoordinate: GeoCoordinate?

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
                    onEditWatermark: { openWatermarkEditor(.all) },
                    onEditTime: { openWatermarkEditor(.time) },
                    onEditLocation: { openWatermarkEditor(.location) },
                    onEditFormat: { showingFormatSheet = true },
                    onImportPhoto: importPhoto
                )
            case .review:
                ReviewScreen(
                    editor: editor,
                    onEditWatermark: { openWatermarkEditor(.all) },
                    onEditTime: { openWatermarkEditor(.time) },
                    onEditLocation: { openWatermarkEditor(.location) },
                    onEditFormat: { showingFormatSheet = true },
                    onSave: save,
                    onCancel: {
                        editor.cancelReview()
                    }
                )
            }

            if editor.isSaving {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .ignoresSafeArea()
                ProgressView("保存中…")
                    .padding(20)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
            }

            if let toast = editor.toast {
                VStack {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(.regular, in: .capsule)
                        .padding(.top, 18)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .sheet(item: $editorFocus) { focus in
            WatermarkEditorView(
                editor: editor,
                baselineDate: baselineDate,
                baselineLocation: baselineLocation,
                baselineCoordinate: baselineCoordinate,
                liveCoordinate: location.displayedCoordinate ?? location.coordinate,
                isReducedAccuracy: location.isReducedAccuracy,
                coordinatesAreApproximate: editor.displayedCoordinatesAreApproximate(
                    liveApproximate: location.coordinatesAreApproximate
                ),
                onRequestPreciseLocation: {
                    location.requestTemporaryPreciseLocation()
                },
                focus: focus
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingFormatSheet) {
            FormatEditorView(editor: editor)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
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

    private func openWatermarkEditor(_ focus: WatermarkEditorFocus) {
        if editor.mode == .review {
            baselineDate = editor.capturedAt
            baselineLocation = editor.capturedLocation
            baselineCoordinate = editor.capturedCoordinate
        } else {
            baselineDate = Date()
            baselineLocation = location.placeName
            baselineCoordinate = location.displayedCoordinate ?? location.coordinate
        }
        editorFocus = focus
    }

    private func capture() {
        let captureDate = Date()
        let capturedLocation = editor.displayedLocation(fallback: location.placeName)
        let capturedCoordinate = editor.displayedCoordinate(
            fallback: location.displayedCoordinate ?? location.coordinate
        )
        let capturedApproximate = editor.coordinateOverride == nil
            && location.coordinatesAreApproximate
        let generation = editor.beginCapturePreparation()
        Task {
            do {
                let data = try await camera.capturePhotoData()
                let preview = await Task.detached(priority: .userInitiated) {
                    ImageUtilities.previewImage(from: data)
                }.value
                guard let preview else {
                    await MainActor.run {
                        editor.failCapturePreparation(generation: generation, message: "拍照失败：无法读取照片")
                    }
                    return
                }
                await MainActor.run {
                    editor.finishCapturePreparation(
                        generation: generation,
                        image: preview,
                        capturedAt: captureDate,
                        capturedLocation: capturedLocation,
                        capturedCoordinate: capturedCoordinate,
                        capturedCoordinatesAreApproximate: capturedApproximate,
                        awaitingFullImage: true
                    )
                }
                let full = await Task.detached(priority: .userInitiated) {
                    ImageUtilities.decodedImage(from: data)
                }.value
                await MainActor.run {
                    if let full {
                        editor.replaceCapturedImage(full, generation: generation)
                    } else {
                        editor.replaceCapturedImage(preview, generation: generation)
                    }
                }
            } catch {
                await MainActor.run {
                    editor.failCapturePreparation(
                        generation: generation,
                        message: "拍照失败：\(error.localizedDescription)"
                    )
                }
            }
        }
    }

    private func importPhoto(_ image: UIImage) {
        let generation = editor.beginCapturePreparation()
        let capturedAt = Date()
        let capturedLocation = editor.displayedLocation(fallback: location.placeName)
        let capturedCoordinate = editor.displayedCoordinate(
            fallback: location.displayedCoordinate ?? location.coordinate
        )
        let capturedApproximate = editor.coordinateOverride == nil
            && location.coordinatesAreApproximate
        Task {
            let prepared = await Task.detached(priority: .userInitiated) {
                ImageUtilities.normalized(image)
            }.value
            await MainActor.run {
                editor.finishCapturePreparation(
                    generation: generation,
                    image: prepared,
                    capturedAt: capturedAt,
                    capturedLocation: capturedLocation,
                    capturedCoordinate: capturedCoordinate,
                    capturedCoordinatesAreApproximate: capturedApproximate
                )
            }
        }
    }

    private func save() {
        guard let image = editor.capturedImage, !editor.isSaving, !editor.isPreparingCapture else { return }
        let timeText = WatermarkFormatter.timeString(
            editor.timeOverride ?? editor.capturedAt,
            format: editor.timeFormat
        )
        let locationText = (editor.locationOverride ?? editor.capturedLocation)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let coordinateText = editor.showCoordinates
            ? WatermarkFormatter.coordinateString(
                editor.coordinateOverride ?? editor.capturedCoordinate,
                approximate: editor.displayedCoordinatesAreApproximate(liveApproximate: false)
            )
            : ""
        let annotations = editor.annotations

        editor.isSaving = true
        Task {
            let rendered = await Task.detached(priority: .userInitiated) {
                ImageComposer.render(
                    image: image,
                    timeText: timeText,
                    locationText: locationText,
                    coordinateText: coordinateText,
                    annotations: annotations
                )
            }.value
            do {
                try await PhotoSaver.saveWithoutMetadata(rendered)
                await MainActor.run {
                    editor.finishAfterSave()
                }
            } catch {
                await MainActor.run {
                    editor.isSaving = false
                    editor.saveError = error.localizedDescription
                }
            }
        }
    }
}

extension WatermarkEditorFocus: Identifiable {
    var id: String {
        switch self {
        case .all: return "all"
        case .time: return "time"
        case .location: return "location"
        }
    }
}
