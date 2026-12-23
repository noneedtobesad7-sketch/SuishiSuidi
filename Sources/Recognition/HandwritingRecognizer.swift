import Foundation
import PencilKit
import Combine

final class HandwritingSession: ObservableObject {
    @Published var recognizedText: String = ""
    @Published var isRecognizing = false
    @Published var message: String?

    private let recognizer: PKStrokeRecognizer
    private var autoTask: Task<Void, Never>?
    private var token = 0

    init() {
        let desired: [Locale.Language] = [
            Locale.Language(identifier: "zh-Hans"),
            Locale.Language(identifier: "zh"),
            Locale.Language(identifier: "zh-Hant"),
            Locale.Language(identifier: "en")
        ]
        let available = desired.filter { PKStrokeRecognizer.supportedLanguages.contains($0) }
        recognizer = PKStrokeRecognizer(
            preferredLanguages: available.isEmpty ? nil : available
        )
    }

    func drawingDidChange(_ drawing: PKDrawing) {
        autoTask?.cancel()
        guard !drawing.strokes.isEmpty else { return }
        autoTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self, !Task.isCancelled else { return }
            await self.recognize(drawing)
        }
    }

    @MainActor
    func recognize(_ drawing: PKDrawing) async {
        guard !drawing.strokes.isEmpty else {
            message = "先在画布上写字"
            return
        }

        token += 1
        let currentToken = token
        isRecognizing = true
        message = nil

        await recognizer.updateDrawing(drawing)
        let strokeIDs = Set(drawing.strokes.map { $0.id })
        let text = await recognizer.recognizedText(strokeIDs: strokeIDs)

        guard currentToken == token else { return }
        isRecognizing = false
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        recognizedText = trimmed
        if trimmed.isEmpty {
            message = "没有识别到文字，再试一次"
        }
    }

    func reset() {
        autoTask?.cancel()
        autoTask = nil
        token += 1
        isRecognizing = false
        recognizedText = ""
        message = nil
    }
}
