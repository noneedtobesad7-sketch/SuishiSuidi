import SwiftUI

struct AnnotationInputView: View {
    let tool: AnnotationTool
    let annotations: [Annotation]
    let selectedID: UUID?
    let strokeColor: AnnotationColor
    let lineWidth: CGFloat
    let onShapeGroup: ([[CGPoint]]) -> Void
    let onTextRect: (CGRect) -> Void
    let onSelect: (UUID?) -> Void
    let onBeginMove: () -> Void
    let onMove: (UUID, CGPoint) -> Void
    let onDelete: (UUID) -> Void
    let onEditText: (UUID) -> Void

    @State private var activeStroke: [CGPoint] = []
    @State private var pendingStrokes: [[CGPoint]] = []
    @State private var textStart: CGPoint?
    @State private var textRect: CGRect?
    @State private var recognitionTask: Task<Void, Never>?
    @State private var groupToken = UUID()
    @State private var movingID: UUID?
    @State private var lastMovePoint: CGPoint?
    @State private var didMove = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let strokes = pendingStrokes + (activeStroke.isEmpty ? [] : [activeStroke])
                    BrushStroke.draw(
                        strokes: strokes,
                        lineWidth: lineWidth,
                        color: strokeColor.color,
                        in: &context,
                        size: size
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
                .allowsHitTesting(false)

                Color.clear
                    .contentShape(Rectangle())
                    .gesture(dragGesture(size: geometry.size))

                if tool == .idle, let selected = annotations.first(where: { $0.id == selectedID }) {
                    selectionChrome(for: selected, size: geometry.size)
                }
            }
        }
        .allowsHitTesting(tool != .idle || !annotations.isEmpty)
        .onChange(of: tool) { _, _ in
            flushPending()
            activeStroke = []
            textStart = nil
            textRect = nil
            movingID = nil
            lastMovePoint = nil
        }
        .onDisappear {
            recognitionTask?.cancel()
            recognitionTask = nil
        }
    }

    private func selectionChrome(for annotation: Annotation, size: CGSize) -> some View {
        let box = annotation.boundingBox
        let display = CGRect(
            x: box.minX * size.width,
            y: box.minY * size.height,
            width: box.width * size.width,
            height: box.height * size.height
        )
        return HStack(spacing: 6) {
            Button {
                onDelete(annotation.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.black.opacity(0.72), in: Circle())
            }
            .buttonStyle(.plain)

            if case .text = annotation.body {
                Button {
                    onEditText(annotation.id)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(Color.black.opacity(0.72), in: Circle())
                }
                .buttonStyle(.plain)
            }

            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Color.black.opacity(0.72), in: Circle())
        }
        .position(
            x: min(max(display.maxX, 54), size.width - 18),
            y: max(display.minY - 16, 16)
        )
    }

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                switch tool {
                case .idle:
                    handleIdleChanged(value, size: size)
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
                    handleIdleEnded(value, size: size)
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

    private func handleIdleChanged(_ value: DragGesture.Value, size: CGSize) {
        let point = normalized(value.location, size: size)
        if movingID == nil {
            if let hit = hitTest(normalized(value.startLocation, size: size)) {
                movingID = hit.id
                lastMovePoint = normalized(value.startLocation, size: size)
                didMove = false
                onSelect(hit.id)
            }
        }
        guard let movingID, let lastMovePoint else { return }
        let delta = CGPoint(x: point.x - lastMovePoint.x, y: point.y - lastMovePoint.y)
        if hypot(delta.x, delta.y) > 0.002 {
            if !didMove {
                onBeginMove()
                didMove = true
            }
            onMove(movingID, delta)
            self.lastMovePoint = point
        }
    }

    private func handleIdleEnded(_ value: DragGesture.Value, size: CGSize) {
        let start = normalized(value.startLocation, size: size)
        if !didMove {
            if let hit = hitTest(start) {
                onSelect(hit.id)
            } else {
                onSelect(nil)
            }
        }
        movingID = nil
        lastMovePoint = nil
        didMove = false
    }

    private func hitTest(_ point: CGPoint) -> Annotation? {
        annotations.reversed().first { $0.contains(point) }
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
