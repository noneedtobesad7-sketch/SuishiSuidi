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
    @Published var timeOverride: Date?
    @Published var locationOverride: String?
    @Published var capturedAt: Date = Date()
    @Published var capturedLocation: String = ""
    @Published var isSaving = false
    @Published var saveError: String?
    @Published var toast: String?

    var hasManualOverrides: Bool {
        timeOverride != nil || locationOverride != nil
    }

    func enterReview(image: UIImage, capturedAt: Date, capturedLocation: String) {
        capturedImage = ImageUtilities.normalized(image)
        self.capturedAt = capturedAt
        self.capturedLocation = capturedLocation
        annotations = []
        undoStack = []
        redoStack = []
        activeTool = .idle
        isSaving = false
        saveError = nil
        mode = .review
    }

    func addAnnotation(_ annotation: Annotation) {
        pushUndo()
        annotations.append(annotation)
        redoStack.removeAll()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
    }

    func finishAfterSave() {
        let message = "已保存到相册（EXIF 已移除）"
        resetReview()
        timeOverride = nil
        locationOverride = nil
        showToast(message)
    }

    func cancelReview() {
        resetReview()
    }

    func showToast(_ message: String) {
        toast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.toast == message else { return }
            self.toast = nil
        }
    }

    private func resetReview() {
        mode = .camera
        capturedImage = nil
        annotations = []
        undoStack = []
        redoStack = []
        activeTool = .idle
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
