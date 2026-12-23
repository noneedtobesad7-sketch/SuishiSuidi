import SwiftUI
import PencilKit
import UIKit

struct HandwritingOverlay: View {
    let onApply: (String) -> Void
    let onCancel: () -> Void

    @StateObject private var session = HandwritingSession()
    @State private var drawing = PKDrawing()
    @State private var resetID = UUID()

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                HStack {
                    Text("手写输入")
                        .font(.headline)
                    Spacer()
                    Button("取消") {
                        onCancel()
                    }
                }

                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white)
                    HandwritingCanvas(
                        drawing: $drawing,
                        onChange: { newDrawing in
                            session.drawingDidChange(newDrawing)
                        }
                    )
                    .id(resetID)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .frame(height: 300)

                TextField("手写识别结果", text: $session.recognizedText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...3)

                if let message = session.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(spacing: 12) {
                    Button("清空") {
                        clearCanvas()
                    }
                    Spacer()
                    Button {
                        Task {
                            await session.recognize(drawing)
                        }
                    } label: {
                        if session.isRecognizing {
                            ProgressView()
                        } else {
                            Text("识别")
                        }
                    }
                    .disabled(drawing.strokes.isEmpty || session.isRecognizing)
                    .buttonStyle(.bordered)

                    Button("放进文字框") {
                        let text = session.recognizedText
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        onApply(text)
                    }
                    .disabled(
                        session.isRecognizing
                            || session.recognizedText
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                                .isEmpty
                    )
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(16)
            .background(
                Color(uiColor: .systemBackground),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .padding(16)
        }
    }

    private func clearCanvas() {
        drawing = PKDrawing()
        resetID = UUID()
        session.reset()
    }
}

private struct HandwritingCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    let onChange: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvasView = PKCanvasView()
        canvasView.drawing = drawing
        canvasView.drawingPolicy = .anyInput
        canvasView.tool = PKInkingTool(.pen, color: .black, width: 3)
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.isScrollEnabled = false
        canvasView.delegate = context.coordinator
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: HandwritingCanvas

        init(_ parent: HandwritingCanvas) {
            self.parent = parent
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            parent.drawing = canvasView.drawing
            parent.onChange(canvasView.drawing)
        }
    }
}
