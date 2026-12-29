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
    @State private var showClearConfirm = false
    @State private var customColor: Color = .white

    var body: some View {
        ZStack {
            reviewBackdrop

            if let image = editor.capturedImage {
                VStack(spacing: 12) {
                    topBar
                    if editor.isPreparingCapture {
                        Text("正在载入原图…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    imageArea(image)
                    glassToolbar
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 8)
            } else {
                ContentUnavailableView("没有照片", systemImage: "photo")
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
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "清除全部标注？",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清除", role: .destructive) {
                editor.clearAnnotations()
            }
            Button("取消", role: .cancel) {}
        }
        .onAppear {
            customColor = editor.annotationColor.color
        }
        .onChange(of: editor.annotationColor) { _, newValue in
            customColor = newValue.color
        }
    }

    private var topBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Label("重拍", systemImage: "chevron.left")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.glass)
                .accessibilityLabel("返回重拍")

                Spacer()

                Button("格式", action: onEditFormat)
                    .buttonStyle(.glass)

                Button("水印", action: onEditWatermark)
                    .buttonStyle(.glass)

                Button("保存", action: onSave)
                    .buttonStyle(.glassProminent)
                    .disabled(editor.isSaving || editor.isPreparingCapture)
            }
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
                        editor.displayedCoordinate(fallback: editor.capturedCoordinate),
                        approximate: editor.displayedCoordinatesAreApproximate(
                            liveApproximate: false
                        )
                    )
                    : "",
                onTapTime: onEditTime,
                onTapLocation: onEditLocation
            )
        }
        .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var reviewBackdrop: some View {
        if let image = editor.capturedImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .blur(radius: 42, opaque: true)
                .overlay {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                }
                .ignoresSafeArea()
        } else {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
        }
    }

    private var glassToolbar: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("工具", selection: toolSelection) {
                Text("画笔").tag(AnnotationTool.marker)
                Text("文字框").tag(AnnotationTool.text)
                Text("选择").tag(AnnotationTool.idle)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("标注工具")

            if editor.activeTool == .text {
                Button("新建文字框") {
                    createOrEditTextBox()
                }
                .buttonStyle(.glass)
            }

            if editor.activeTool == .marker {
                Picker("粗细", selection: $editor.strokeWidth) {
                    ForEach(StrokeWidthOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("画笔粗细")
            }

            colorRow

            if case .text = editor.selectedAnnotation?.body {
                textSizeBar
            }

            actionRow

            Text(hintText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }

    private var toolSelection: Binding<AnnotationTool> {
        Binding(
            get: { editor.activeTool },
            set: { newValue in
                if newValue == .text {
                    createOrEditTextBox()
                } else {
                    editor.activeTool = newValue
                    if newValue != .idle {
                        editor.selectedAnnotationID = nil
                    }
                }
            }
        )
    }

    private var colorRow: some View {
        HStack(spacing: 10) {
            ForEach(AnnotationColor.palette, id: \.self) { color in
                Button {
                    editor.recolorSelected(to: color)
                    customColor = color.color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 26, height: 26)
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    editor.annotationColor == color ? Color.white : Color.white.opacity(0.28),
                                    lineWidth: editor.annotationColor == color ? 2.4 : 1
                                )
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("颜色")
            }

            ColorPicker("自定义颜色", selection: $customColor, supportsOpacity: false)
                .labelsHidden()
                .onChange(of: customColor) { _, newValue in
                    editor.recolorSelected(to: AnnotationColor(newValue))
                }

            Spacer(minLength: 0)
        }
    }

    private var actionRow: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                glassIconButton("arrow.uturn.backward", enabled: !editor.undoStack.isEmpty, label: "撤销") {
                    editor.undo()
                }
                glassIconButton("arrow.uturn.forward", enabled: !editor.redoStack.isEmpty, label: "重做") {
                    editor.redo()
                }
                glassIconButton("trash", enabled: !editor.annotations.isEmpty, label: "清除") {
                    showClearConfirm = true
                }
                glassIconButton("questionmark", enabled: true, label: "支持的符号") {
                    showShapeHelp = true
                }
                Spacer()
                Button("保存", action: onSave)
                    .buttonStyle(.glassProminent)
                    .disabled(editor.isSaving || editor.isPreparingCapture)
            }
        }
    }

    private var textSizeBar: some View {
        HStack {
            Text("字号")
                .font(.caption)
                .foregroundStyle(.secondary)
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
        }
    }

    private var hintText: String {
        switch editor.activeTool {
        case .marker:
            return "用细笔描符号；箭头可一笔、两笔或三笔。选好颜色和粗细后再画"
        case .text:
            return "在照片上拖出文字框，或再点「文字框」直接新建。写完后可拖动、改颜色"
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

    private func glassIconButton(
        _ systemName: String,
        enabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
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
