import SwiftUI
import UIKit

struct ReviewScreen: View {
    @ObservedObject var editor: EditorState

    let onEditWatermark: () -> Void
    let onEditTime: () -> Void
    let onEditLocation: () -> Void
    let onEditFormat: () -> Void
    let onSave: () -> Void
    let onCancel: () -> Void

    @State private var pendingTextRect: CGRect?
    @State private var editingTextID: UUID?
    @State private var showShapeHelp = false
    @State private var customColor: Color = .white

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image = editor.capturedImage {
                VStack(spacing: 10) {
                    topBar
                    imageArea(image)
                    colorBar
                    if case .text = editor.selectedAnnotation?.body {
                        textSizeBar
                    }
                    toolBar
                    hintBar
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 8)
            } else {
                Text("没有照片")
                    .foregroundStyle(.secondary)
            }

            if let rect = pendingTextRect {
                HandwritingOverlay(
                    initialText: editingInitialText,
                    onApply: { text in
                        applyText(text, to: rect)
                        pendingTextRect = nil
                        editingTextID = nil
                    },
                    onCancel: {
                        pendingTextRect = nil
                        editingTextID = nil
                    }
                )
            }
        }
        .sheet(isPresented: $showShapeHelp) {
            shapeHelpSheet
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button(action: onCancel) {
                Label("返回", systemImage: "chevron.left")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)

            Spacer()

            Button("格式", action: onEditFormat)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.12), in: Capsule())
                .foregroundStyle(.white)

            Button(action: onEditWatermark) {
                Label("水印", systemImage: "text.badge.plus")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)

            Button("保存", action: onSave)
                .buttonStyle(.borderedProminent)
                .disabled(editor.isSaving)
        }
    }

    private func imageArea(_ image: UIImage) -> some View {
        ZStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()

            AnnotationRenderer(
                annotations: editor.annotations,
                selectedID: editor.selectedAnnotationID
            )

            AnnotationInputView(
                tool: editor.activeTool,
                annotations: editor.annotations,
                selectedID: editor.selectedAnnotationID,
                strokeColor: editor.annotationColor,
                lineWidth: editor.strokeWidth.normalizedWidth,
                onShapeGroup: { strokes in
                    handleShapeGroup(strokes)
                },
                onTextRect: { rect in
                    pendingTextRect = rect
                    editingTextID = nil
                },
                onSelect: { id in
                    editor.selectedAnnotationID = id
                    if let id, let annotation = editor.annotations.first(where: { $0.id == id }) {
                        editor.annotationColor = annotation.color
                    }
                },
                onBeginMove: {
                    editor.beginInteractiveEdit()
                },
                onMove: { id, delta in
                    guard var annotation = editor.annotations.first(where: { $0.id == id }) else { return }
                    annotation.translate(by: delta)
                    editor.replaceAnnotationInPlace(annotation)
                },
                onDelete: { id in
                    editor.deleteAnnotation(id: id)
                },
                onEditText: { id in
                    beginEditingText(id)
                }
            )

            WatermarkOverlay(
                timeText: WatermarkFormatter.timeString(
                    editor.timeOverride ?? editor.capturedAt,
                    format: editor.timeFormat
                ),
                locationText: displayedLocation,
                coordinateText: editor.showCoordinates
                    ? WatermarkFormatter.coordinateString(
                        editor.displayedCoordinate(fallback: editor.capturedCoordinate)
                    )
                    : "",
                onTapTime: onEditTime,
                onTapLocation: onEditLocation
            )
        }
        .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var colorBar: some View {
        HStack(spacing: 8) {
            ForEach(AnnotationColor.palette, id: \.self) { color in
                Button {
                    editor.recolorSelected(to: color)
                    customColor = color.color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 24, height: 24)
                        .overlay(
                            Circle()
                                .stroke(
                                    editor.annotationColor == color ? Color.white : Color.white.opacity(0.25),
                                    lineWidth: editor.annotationColor == color ? 2.4 : 1
                                )
                        )
                }
                .buttonStyle(.plain)
            }

            ColorPicker("", selection: $customColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 28, height: 28)
                .onChange(of: customColor) { _, newValue in
                    editor.recolorSelected(to: AnnotationColor(newValue))
                }

            Spacer()

            ForEach(StrokeWidthOption.allCases) { option in
                Button(option.title) {
                    editor.strokeWidth = option
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    editor.strokeWidth == option ? Color.white : Color.white.opacity(0.12),
                    in: Capsule()
                )
                .foregroundStyle(editor.strokeWidth == option ? Color.black : Color.white)
            }
        }
    }

    private var textSizeBar: some View {
        HStack {
            Text("字号")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
            Slider(
                value: Binding(
                    get: {
                        if case .text(let text) = editor.selectedAnnotation?.body {
                            return Double(text.fontSize)
                        }
                        return 0.04
                    },
                    set: { newValue in
                        guard var selected = editor.selectedAnnotation else { return }
                        selected.scaleText(to: CGFloat(newValue))
                        editor.replaceAnnotationInPlace(selected)
                    }
                ),
                in: 0.018...0.12
            )
            .tint(.white)
        }
    }

    private var toolBar: some View {
        HStack(spacing: 10) {
            toolButton("标记", systemImage: "pencil.tip", tool: .marker)
            Button {
                createOrEditTextBox()
            } label: {
                Label("文字/手写", systemImage: "textbox")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        editor.activeTool == .text ? Color.white : Color.white.opacity(0.12),
                        in: Capsule()
                    )
                    .foregroundStyle(editor.activeTool == .text ? Color.black : Color.white)
            }
            .buttonStyle(.plain)

            Spacer()

            Button {
                editor.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(editor.undoStack.isEmpty)
            .opacity(editor.undoStack.isEmpty ? 0.35 : 1)
            .accessibilityLabel("撤销")

            Button {
                editor.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .disabled(editor.redoStack.isEmpty)
            .opacity(editor.redoStack.isEmpty ? 0.35 : 1)
            .accessibilityLabel("重做")

            Button {
                showShapeHelp = true
            } label: {
                Image(systemName: "questionmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .accessibilityLabel("支持的符号")
        }
    }

    private var hintBar: some View {
        Text(hintText)
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hintText: String {
        switch editor.activeTool {
        case .marker:
            return "用细笔描符号；箭头可一笔、两笔或三笔。选好颜色和粗细后再画"
        case .text:
            return "在照片上拖出文字框，或再点「文字/手写」直接新建。写完后可拖动、改颜色"
        case .idle:
            return "点选标记或文字框后可拖动、改颜色或删除；点时间或地点可改水印"
        }
    }

    private var displayedLocation: String {
        editor.displayedLocation(fallback: editor.capturedLocation)
    }

    private var editingInitialText: String {
        guard let editingTextID,
              let annotation = editor.annotations.first(where: { $0.id == editingTextID }),
              case .text(let text) = annotation.body else {
            return ""
        }
        return text.text
    }

    private func toolButton(
        _ title: String,
        systemImage: String,
        tool: AnnotationTool
    ) -> some View {
        let selected = editor.activeTool == tool
        return Button {
            editor.activeTool = selected ? .idle : tool
            if editor.activeTool != .idle {
                editor.selectedAnnotationID = nil
            }
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    selected ? Color.white : Color.white.opacity(0.12),
                    in: Capsule()
                )
                .foregroundStyle(selected ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func createOrEditTextBox() {
        if let selected = editor.selectedAnnotation, case .text = selected.body {
            beginEditingText(selected.id)
            return
        }
        if editor.activeTool == .text {
            let rect = CGRect(x: 0.16, y: 0.38, width: 0.68, height: 0.18)
            pendingTextRect = rect
            editingTextID = nil
            return
        }
        editor.activeTool = .text
        editor.selectedAnnotationID = nil
    }

    private func beginEditingText(_ id: UUID) {
        guard let annotation = editor.annotations.first(where: { $0.id == id }),
              case .text(let text) = annotation.body else { return }
        editingTextID = id
        pendingTextRect = text.rect
        editor.selectedAnnotationID = id
    }

    private func handleShapeGroup(_ strokes: [[CGPoint]]) {
        let lineWidth = editor.strokeWidth.normalizedWidth
        let color = editor.annotationColor

        if let result = ShapeRecognizer.recognize(strokes) {
            addRecognized(result, lineWidth: lineWidth, color: color)
            return
        }

        if let last = editor.annotations.last,
           let merged = ShapeRecognizer.recognizeMerging(previous: last, newStrokes: strokes) {
            editor.replaceLastAnnotation(
                with: Annotation(
                    id: last.id,
                    body: .shape(
                        ShapeAnnotation(
                            kind: merged.kind,
                            strokes: merged.strokes,
                            lineWidth: lineWidth,
                            color: color
                        )
                    )
                )
            )
            editor.showToast("识别为：\(merged.kind.title)")
            return
        }

        editor.addAnnotation(
            Annotation(
                body: .ink(
                    InkAnnotation(
                        strokes: strokes,
                        lineWidth: lineWidth,
                        color: color
                    )
                )
            )
        )
    }

    private func addRecognized(
        _ result: ShapeRecognitionResult,
        lineWidth: CGFloat,
        color: AnnotationColor
    ) {
        editor.addAnnotation(
            Annotation(
                body: .shape(
                    ShapeAnnotation(
                        kind: result.kind,
                        strokes: result.strokes,
                        lineWidth: lineWidth,
                        color: color
                    )
                )
            )
        )
        editor.showToast("识别为：\(result.kind.title)")
    }

    private func applyText(_ text: String, to rect: CGRect) {
        guard let image = editor.capturedImage else { return }
        let boxSize = CGSize(
            width: rect.width * image.size.width,
            height: rect.height * image.size.height
        )
        let pixelFontSize = TextFitter.fitMultiLineFontSize(
            text: text,
            boxSize: boxSize,
            imageWidth: image.size.width
        )
        let normalizedFontSize = pixelFontSize / image.size.width

        if let editingTextID,
           var annotation = editor.annotations.first(where: { $0.id == editingTextID }) {
            annotation.updateText(text, fontSize: normalizedFontSize)
            annotation.recolor(editor.annotationColor)
            editor.updateAnnotation(annotation)
        } else {
            editor.addAnnotation(
                Annotation(
                    body: .text(
                        TextBoxAnnotation(
                            rect: rect,
                            text: text,
                            fontSize: normalizedFontSize,
                            color: editor.annotationColor
                        )
                    )
                )
            )
        }
        editor.activeTool = .idle
    }

    private var shapeHelpSheet: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ShapeKind.allCases) { kind in
                        Text(kind.title)
                    }
                } header: {
                    Text("支持手绘识别的符号")
                } footer: {
                    Text("箭头可以一笔画完，也可以分两笔或三笔。加号、叉号用两笔。问号、感叹号需要带点。识别不出时保留原手绘。")
                }
            }
            .navigationTitle("符号列表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") {
                        showShapeHelp = false
                    }
                }
            }
        }
    }
}
