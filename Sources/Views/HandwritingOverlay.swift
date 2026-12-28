import SwiftUI
import PencilKit
import UIKit

struct HandwritingOverlay: View {
    let onApply: (String) -> Void
    let onCancel: () -> Void

    @StateObject private var session = HandwritingSession()
    @State private var strokes: [[CGPoint]] = []
    @State private var activeStroke: [CGPoint] = []
    @State private var canvasSize: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.opacity(0.08)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 12) {
                HStack {
                    Text("手写输入")
                        .font(.headline)
                        .shadow(color: .black.opacity(0.7), radius: 1.5, x: 0, y: 1)
                    Spacer()
                    languagePicker
                    Button("取消") {
                        onCancel()
                    }
                    .shadow(color: .black.opacity(0.7), radius: 1.5, x: 0, y: 1)
                }
                .foregroundStyle(.white)

                GeometryReader { geometry in
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(Color.white.opacity(0.02))
                            )

                        Canvas { context, size in
                            let live = strokes + (activeStroke.isEmpty ? [] : [activeStroke])
                            BrushStroke.draw(
                                strokes: live,
                                lineWidth: 0.020,
                                color: Color.black.opacity(0.72),
                                in: &context,
                                size: size,
                                paintStyle: true
                            )
                            BrushStroke.draw(
                                strokes: live,
                                lineWidth: 0.014,
                                color: .white,
                                in: &context,
                                size: size,
                                paintStyle: true
                            )
                        }
                        .allowsHitTesting(false)

                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(drawGesture(size: geometry.size))
                    }
                    .onAppear {
                        canvasSize = geometry.size
                    }
                    .onChange(of: geometry.size) { _, newSize in
                        canvasSize = newSize
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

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
                            await session.recognize(makeDrawing())
                        }
                    } label: {
                        if session.isRecognizing {
                            ProgressView()
                        } else {
                            Text("识别")
                        }
                    }
                    .disabled(strokes.isEmpty || session.isRecognizing)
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
                Color.black.opacity(0.16),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
            .padding(12)
        }
    }

    private var languagePicker: some View {
        HStack(spacing: 6) {
            ForEach(HandwritingLanguageMode.allCases) { mode in
                Button(mode.title) {
                    session.languageMode = mode
                    if !strokes.isEmpty {
                        Task { await session.recognize(makeDrawing()) }
                    }
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    session.languageMode == mode ? Color.white : Color.white.opacity(0.14),
                    in: Capsule()
                )
                .foregroundStyle(session.languageMode == mode ? Color.black : Color.white)
            }
        }
    }

    private func drawGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                activeStroke.append(normalized(value.location, size: size))
            }
            .onEnded { value in
                activeStroke.append(normalized(value.location, size: size))
                if activeStroke.count >= 2 {
                    strokes.append(activeStroke)
                }
                activeStroke = []
                session.drawingDidChange(makeDrawing())
            }
    }

    private func clearCanvas() {
        strokes = []
        activeStroke = []
        session.reset()
    }

    private func makeDrawing() -> PKDrawing {
        let size = canvasSize == .zero ? CGSize(width: 320, height: 420) : canvasSize
        let ink = PKInk(.pen, color: .black)
        let pkStrokes: [PKStroke] = strokes.compactMap { stroke in
            guard stroke.count >= 2 else { return nil }
            let points = stroke.enumerated().map { index, point in
                PKStrokePoint(
                    location: CGPoint(x: point.x * size.width, y: point.y * size.height),
                    timeOffset: TimeInterval(index) * 0.012,
                    size: CGSize(width: 6, height: 6),
                    opacity: 1,
                    force: 1,
                    azimuth: 0,
                    altitude: .pi / 2
                )
            }
            let path = PKStrokePath(controlPoints: points, creationDate: Date())
            return PKStroke(ink: ink, path: path)
        }
        return PKDrawing(strokes: pkStrokes)
    }

    private func normalized(_ point: CGPoint, size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return .zero }
        return CGPoint(
            x: min(max(point.x / size.width, 0), 1),
            y: min(max(point.y / size.height, 0), 1)
        )
    }
}
