import SwiftUI

struct AnnotationInputView: View {
    let tool: AnnotationTool
    let onShapeGroup: ([[CGPoint]]) -> Void
    let onTextRect: (CGRect) -> Void

    @State private var activeStroke: [CGPoint] = []
    @State private var pendingStrokes: [[CGPoint]] = []
    @State private var textStart: CGPoint?
    @State private var textRect: CGRect?
    @State private var recognitionTask: Task<Void, Never>?
    @State private var groupToken = UUID()

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Canvas { context, size in
                    let strokes = pendingStrokes + (activeStroke.isEmpty ? [] : [activeStroke])
                    BrushStroke.draw(
                        strokes: strokes,
                        lineWidth: LayoutMetrics.annotationLineWidth,
                        color: .white,
                        in: &context,
                        size: size,
                        paintStyle: true
                    )

                    if let rect = textRect {
                        let displayRect = CGRect(
                            x: rect.minX * size.width,
                            y: rect.minY * size.height,
                            width: rect.width * size.width,
                            height: rect.height * size.height
                        )
                        context.stroke(
                            Path(roundedRect: displayRect, cornerRadius: 4),
                            with: .color(.white.opacity(0.85)),
                            style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                        )
                    }
                }
                .shadow(color: .black.opacity(0.45), radius: 1.2, x: 0, y: 1)
                .allowsHitTesting(false)

                Color.clear
                    .contentShape(Rectangle())
                    .gesture(dragGesture(size: geometry.size))
            }
        }
        .allowsHitTesting(tool != .idle)
        .onChange(of: tool) { _, _ in
            flushPending()
            activeStroke = []
            textStart = nil
            textRect = nil
        }
        .onDisappear {
            recognitionTask?.cancel()
            recognitionTask = nil
        }
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                switch tool {
                case .idle:
                    break
                case .marker:
                    if activeStroke.isEmpty {
                        cancelRecognitionTimer()
                    }
                    activeStroke.append(normalized(value.location, size: size))
                case .text:
                    if textStart == nil {
                        textStart = normalized(value.startLocation, size: size)
                    }
                    if let start = textStart {
                        textRect = normalizedRect(
                            from: start,
                            to: normalized(value.location, size: size)
                        )
                    }
                }
            }
            .onEnded { value in
                switch tool {
                case .idle:
                    break
                case .marker:
                    activeStroke.append(normalized(value.location, size: size))
                    if activeStroke.count >= 2 {
                        pendingStrokes.append(activeStroke)
                    }
                    activeStroke = []
                    scheduleRecognition()
                case .text:
                    let start = textStart ?? normalized(value.startLocation, size: size)
                    let end = normalized(value.location, size: size)
                    let rect = normalizedRect(from: start, to: end)
                    textStart = nil
                    textRect = nil
                    if rect.width > 0.04 && rect.height > 0.035 {
                        onTextRect(rect)
                    }
                }
            }
    }

    private func normalized(_ point: CGPoint, size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return .zero }
        return CGPoint(
            x: min(max(point.x / size.width, 0), 1),
            y: min(max(point.y / size.height, 0), 1)
        )
    }

    private func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    private func scheduleRecognition() {
        recognitionTask?.cancel()
        let token = UUID()
        groupToken = token
        recognitionTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_150_000_000)
            guard !Task.isCancelled else { return }
            guard groupToken == token else { return }
            let group = pendingStrokes
            pendingStrokes = []
            recognitionTask = nil
            if !group.isEmpty {
                onShapeGroup(group)
            }
        }
    }

    private func cancelRecognitionTimer() {
        recognitionTask?.cancel()
        recognitionTask = nil
        groupToken = UUID()
    }

    private func flushPending() {
        recognitionTask?.cancel()
        recognitionTask = nil
        groupToken = UUID()
        let group = pendingStrokes
        pendingStrokes = []
        if !group.isEmpty {
            onShapeGroup(group)
        }
    }
}
