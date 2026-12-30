import Foundation
import UIKit
import Combine

final class EditorState: ObservableObject {
    @Published var mode: AppMode = .camera
    @Published var capturedImage: UIImage?
    @Published var annotations: [Annotation] = []
    @Published var undoStack: [[Annotation]] = []
    @Published var redoStack: [[Annotation]] = []
    @Published var activeTool: AnnotationTool = .idle
    @Published var selectedAnnotationID: UUID?
    @Published var annotationColor: AnnotationColor = .white
    @Published var strokeWidth: StrokeWidthOption = .medium
    @Published var showGrid = false
    @Published var timeOverride: Date?
    @Published var locationOverride: String?
    @Published var coordinateOverride: GeoCoordinate?
    @Published var capturedAt: Date = Date()
    @Published var capturedLocation: String = ""
    @Published var capturedCoordinate: GeoCoordinate?
    @Published var capturedCoordinatesAreApproximate = false
    @Published var timeFormat: TimeWatermarkFormat = .dateTimeSeconds
    @Published var showCoordinates = true
    @Published var isSaving = false
    @Published var saveError: String?
    @Published var toast: String?
    @Published var lastThumbnail: UIImage?
    @Published var isPreparingCapture = false
    private var captureGeneration = 0

    var hasManualOverrides: Bool {
        timeOverride != nil || locationOverride != nil || coordinateOverride != nil
    }

    var selectedAnnotation: Annotation? {
        annotations.first { $0.id == selectedAnnotationID }
    }

    func enterReview(
        image: UIImage,
        capturedAt: Date,
        capturedLocation: String,
        capturedCoordinate: GeoCoordinate?,
        capturedCoordinatesAreApproximate: Bool = false
    ) {
        capturedImage = image
        lastThumbnail = image
        self.capturedAt = capturedAt
        self.capturedLocation = capturedLocation
        self.capturedCoordinate = capturedCoordinate
        self.capturedCoordinatesAreApproximate = capturedCoordinatesAreApproximate
        annotations = []
        undoStack = []
        redoStack = []
        activeTool = .idle
        selectedAnnotationID = nil
        isSaving = false
        saveError = nil
        mode = .review
    }

    func beginCapturePreparation() -> Int {
        captureGeneration += 1
        isPreparingCapture = true
        return captureGeneration
    }

    func finishCapturePreparation(
        generation: Int,
        image: UIImage,
        capturedAt: Date,
        capturedLocation: String,
        capturedCoordinate: GeoCoordinate?,
        capturedCoordinatesAreApproximate: Bool,
        awaitingFullImage: Bool = false
    ) {
        guard generation == captureGeneration else { return }
        enterReview(
            image: image,
            capturedAt: capturedAt,
            capturedLocation: capturedLocation,
            capturedCoordinate: capturedCoordinate,
            capturedCoordinatesAreApproximate: capturedCoordinatesAreApproximate
        )
        isPreparingCapture = awaitingFullImage
    }

    func replaceCapturedImage(_ image: UIImage, generation: Int) {
        guard generation == captureGeneration, mode == .review else { return }
        capturedImage = image
        lastThumbnail = image
        isPreparingCapture = false
    }

    func failCapturePreparation(generation: Int, message: String) {
        guard generation == captureGeneration else { return }
        isPreparingCapture = false
        saveError = message
    }

    func addAnnotation(_ annotation: Annotation) {
        pushUndo()
        annotations.append(annotation)
        redoStack.removeAll()
        selectedAnnotationID = annotation.id
    }

    func replaceLastAnnotation(with annotation: Annotation) {
        guard !annotations.isEmpty else {
            addAnnotation(annotation)
            return
        }
        pushUndo()
        annotations[annotations.count - 1] = annotation
        redoStack.removeAll()
        selectedAnnotationID = annotation.id
    }

    func beginInteractiveEdit() {
        pushUndo()
        redoStack.removeAll()
    }

    func replaceAnnotationInPlace(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        annotations[index] = annotation
    }

    func updateAnnotation(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        pushUndo()
        annotations[index] = annotation
        redoStack.removeAll()
        selectedAnnotationID = annotation.id
    }

    func deleteAnnotation(id: UUID) {
        guard annotations.contains(where: { $0.id == id }) else { return }
        pushUndo()
        annotations.removeAll { $0.id == id }
        redoStack.removeAll()
        if selectedAnnotationID == id {
            selectedAnnotationID = nil
        }
    }

    func recolorSelected(to color: AnnotationColor) {
        annotationColor = color
        guard var selected = selectedAnnotation else { return }
        selected.recolor(color)
        updateAnnotation(selected)
    }

    func clearAnnotations() {
        guard !annotations.isEmpty else { return }
        pushUndo()
        annotations = []
        redoStack.removeAll()
        selectedAnnotationID = nil
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        if let selectedAnnotationID, !annotations.contains(where: { $0.id == selectedAnnotationID }) {
            self.selectedAnnotationID = nil
        }
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        if let selectedAnnotationID, !annotations.contains(where: { $0.id == selectedAnnotationID }) {
            self.selectedAnnotationID = nil
        }
    }

    func finishAfterSave() {
        let message = "已保存到相册（EXIF 已移除）"
        if let image = capturedImage {
            lastThumbnail = image
        }
        resetReview()
        timeOverride = nil
        locationOverride = nil
        coordinateOverride = nil
        showToast(message)
    }

    func cancelReview() {
        resetReview()
    }

    func displayedLocation(fallback: String) -> String {
        (locationOverride ?? (mode == .review ? capturedLocation : fallback))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func displayedCoordinate(fallback: GeoCoordinate?) -> GeoCoordinate? {
        coordinateOverride ?? (mode == .review ? capturedCoordinate : fallback)
    }

    func displayedCoordinatesAreApproximate(liveApproximate: Bool) -> Bool {
        if coordinateOverride != nil { return false }
        if mode == .review { return capturedCoordinatesAreApproximate }
        return liveApproximate
    }

    func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.toast == message else { return }
            self.toast = nil
        }
    }

    private func resetReview() {
        captureGeneration += 1
        isPreparingCapture = false
        mode = .camera
        capturedImage = nil
        annotations = []
        undoStack = []
        redoStack = []
        activeTool = .idle
        selectedAnnotationID = nil
        isSaving = false
        saveError = nil
    }

    private func pushUndo() {
        undoStack.append(annotations)
        if undoStack.count > 50 {
            undoStack.removeFirst()
        }
    }
}
