import Foundation
import PencilKit
import Combine

final class HandwritingSession: ObservableObject {
    @Published var recognizedText: String = ""
    @Published var isRecognizing = false
    @Published var message: String?
    @Published var languageMode: HandwritingLanguageMode = .mixed

    private var chineseRecognizer: PKStrokeRecognizer
    private var englishRecognizer: PKStrokeRecognizer
    private var mixedRecognizer: PKStrokeRecognizer
    private var autoTask: Task<Void, Never>?
    private var token = 0

    init() {
        chineseRecognizer = Self.makeRecognizer(identifiers: ["zh-Hans", "zh", "zh-Hant"])
        englishRecognizer = Self.makeRecognizer(identifiers: ["en", "en-US"])
        mixedRecognizer = Self.makeRecognizer(identifiers: ["zh-Hans", "en", "zh-Hant", "zh"])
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

        let text = await recognizeText(from: drawing)

        guard currentToken == token else { return }
        isRecognizing = false
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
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

    @MainActor
    private func recognizeText(from drawing: PKDrawing) async -> String {
        switch languageMode {
        case .chinese:
            return await recognize(drawing, with: chineseRecognizer)
        case .english:
            return await recognize(drawing, with: englishRecognizer)
        case .mixed:
            async let mixed = recognize(drawing, with: mixedRecognizer)
            async let english = recognize(drawing, with: englishRecognizer)
            async let chinese = recognize(drawing, with: chineseRecognizer)
            let mixedText = await mixed
            let englishText = await english
            let chineseText = await chinese
            return Self.pickBest(
                mixed: mixedText,
                english: englishText,
                chinese: chineseText
            )
        }
    }

    @MainActor
    private func recognize(_ drawing: PKDrawing, with recognizer: PKStrokeRecognizer) async -> String {
        await recognizer.updateDrawing(drawing)
        let strokeIDs = Set(drawing.strokes.map(\.id))
        let text = await recognizer.recognizedText(strokeIDs: strokeIDs)
        return (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func pickBest(mixed: String, english: String, chinese: String) -> String {
        let englishLooksLatin = looksLatin(english)
        let mixedLooksLatin = looksLatin(mixed)
        let chineseLooksCJK = looksCJK(chinese)
        let mixedLooksCJK = looksCJK(mixed)

        if englishLooksLatin && !mixedLooksLatin && !chineseLooksCJK {
            return english
        }
        if englishLooksLatin && mixedLooksCJK && !mixedLooksLatin {
            return english
        }
        if !mixed.isEmpty {
            return mixed
        }
        if chineseLooksCJK {
            return chinese
        }
        if englishLooksLatin {
            return english
        }
        return [mixed, chinese, english].first { !$0.isEmpty } ?? ""
    }

    private static func looksLatin(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else {
            return text.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
        }
        let latin = letters.filter { $0.isASCII }
        return Double(latin.count) / Double(letters.count) >= 0.7
    }

    private static func looksCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    private static func makeRecognizer(identifiers: [String]) -> PKStrokeRecognizer {
        let desired = identifiers.map { Locale.Language(identifier: $0) }
        let available = desired.filter { PKStrokeRecognizer.supportedLanguages.contains($0) }
        return PKStrokeRecognizer(
            preferredLanguages: available.isEmpty ? nil : available
        )
    }
}
