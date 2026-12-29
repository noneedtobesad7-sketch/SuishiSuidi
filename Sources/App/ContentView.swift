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
                Color.black.opacity(0.4).ignoresSafeArea()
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
        Task { @MainActor in
            let captureDate = Date()
            let capturedLocation = editor.displayedLocation(fallback: location.placeName)
            let capturedCoordinate = editor.displayedCoordinate(
                fallback: location.displayedCoordinate ?? location.coordinate
            )
            let capturedApproximate = editor.coordinateOverride == nil
                && location.coordinatesAreApproximate
            do {
                let image = try await camera.capturePhoto()
                editor.enterReview(
                    image: image,
                    capturedAt: captureDate,
                    capturedLocation: capturedLocation,
                    capturedCoordinate: capturedCoordinate,
                    capturedCoordinatesAreApproximate: capturedApproximate
                )
            } catch {
                editor.saveError = "拍照失败：\(error.localizedDescription)"
            }
        }
    }

    private func importPhoto(_ image: UIImage) {
        editor.enterReview(
            image: image,
            capturedAt: Date(),
            capturedLocation: editor.displayedLocation(fallback: location.placeName),
            capturedCoordinate: editor.displayedCoordinate(
                fallback: location.displayedCoordinate ?? location.coordinate
            ),
            capturedCoordinatesAreApproximate: editor.coordinateOverride == nil
                && location.coordinatesAreApproximate
        )
    }

    private func save() {
        guard let image = editor.capturedImage, !editor.isSaving else { return }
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
        Task { @MainActor in
            let rendered = ImageComposer.render(
                image: image,
                timeText: timeText,
                locationText: locationText,
                coordinateText: coordinateText,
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

extension WatermarkEditorFocus: Identifiable {
    var id: String {
        switch self {
        case .all: return "all"
        case .time: return "time"
        case .location: return "location"
        }
    }
}
