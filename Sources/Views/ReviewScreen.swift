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
            GalleryWallBackground()

            if let image = editor.capturedImage {
                VStack(spacing: 10) {
                    topBar
                    imageArea(image)
                    paletteDeck
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 8)
            } else {
                Text("没有照片")
                    .foregroundStyle(GalleryTheme.stone)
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
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Label("重拍", systemImage: "chevron.left")
                    .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(GalleryTheme.ivory)
            .accessibilityLabel("返回重拍")

            Spacer()

            plaqueButton("格式", action: onEditFormat)
            plaqueButton("水印", action: onEditWatermark)

            Button("保存", action: onSave)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(GalleryTheme.save, in: Capsule())
                .foregroundStyle(GalleryTheme.ivory)
                .disabled(editor.isSaving)
        }
    }

    private func plaqueButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(GalleryTheme.plaque, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(GalleryTheme.brass.opacity(0.28), lineWidth: 0.8)
            )
            .foregroundStyle(GalleryTheme.ivory)
            .buttonStyle(.plain)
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
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(GalleryTheme.mat.opacity(0.35), lineWidth: 1)
        )
    }

    private var paletteDeck: some View {
        ZStack(alignment: .leading) {
            ArtistPaletteTray {
                VStack(alignment: .leading, spacing: 8) {
                    paintDabRow
                    widthRow
                    toolRow
                    if case .text = editor.selectedAnnotation?.body {
                        textSizeBar
                    }
                    actionRow
                    Text(hintText)
                        .font(.caption2)
                        .foregroundStyle(GalleryTheme.ink.opacity(0.72))
                        .lineLimit(2)
                }
            }

            saveThumbButton
                .padding(.leading, 10)
        }
    }

    private var paintDabRow: some View {
        HStack(spacing: 6) {
            ForEach(AnnotationColor.palette, id: \.self) { color in
                Button {
                    editor.recolorSelected(to: color)
                    customColor = color.color
                } label: {
                    PaintDab(
                        color: color.color,
                        selected: editor.annotationColor == color
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("颜色")
            }

            ColorPicker("", selection: $customColor, supportsOpacity: false)
                .labelsHidden()
                .frame(width: 30, height: 32)
                .background(
                    PaintDab(color: customColor, selected: false, custom: true)
                        .allowsHitTesting(false)
                )
                .onChange(of: customColor) { _, newValue in
                    editor.recolorSelected(to: AnnotationColor(newValue))
                }
                .accessibilityLabel("自定义颜色")

            Spacer(minLength: 0)
        }
    }

    private var widthRow: some View {
        HStack(spacing: 6) {
            ForEach(StrokeWidthOption.allCases) { option in
                Button(option.title) {
                    editor.strokeWidth = option
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    editor.strokeWidth == option ? GalleryTheme.ink : GalleryTheme.ivory.opacity(0.55),
                    in: Capsule()
                )
                .foregroundStyle(editor.strokeWidth == option ? GalleryTheme.ivory : GalleryTheme.ink)
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var toolRow: some View {
        HStack(spacing: 6) {
            modeChip("画笔", systemImage: "pencil.tip", tool: .marker)
            Button {
                createOrEditTextBox()
            } label: {
                Label("文字框", systemImage: "textbox")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        editor.activeTool == .text ? GalleryTheme.ink : GalleryTheme.ivory.opacity(0.55),
                        in: Capsule()
                    )
                    .foregroundStyle(editor.activeTool == .text ? GalleryTheme.ivory : GalleryTheme.ink)
            }
            .buttonStyle(.plain)

            modeChip("选择拖动", systemImage: "hand.draw", tool: .idle, forceIdle: true)
            Spacer(minLength: 0)
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            iconChip("arrow.uturn.backward", enabled: !editor.undoStack.isEmpty, label: "撤销") {
                editor.undo()
            }
            iconChip("arrow.uturn.forward", enabled: !editor.redoStack.isEmpty, label: "重做") {
                editor.redo()
            }
            iconChip("trash", enabled: !editor.annotations.isEmpty, label: "清除") {
                editor.clearAnnotations()
            }
            iconChip("questionmark", enabled: true, label: "支持的符号") {
                showShapeHelp = true
            }
            Spacer()
        }
    }

    private var saveThumbButton: some View {
        Button(action: onSave) {
            ZStack {
                Circle()
                    .fill(GalleryTheme.save)
                    .frame(width: 46, height: 46)
                    .shadow(color: Color.black.opacity(0.25), radius: 3, x: 0, y: 1)
                Text("保存")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(GalleryTheme.ivory)
            }
        }
        .buttonStyle(.plain)
        .disabled(editor.isSaving)
        .opacity(editor.isSaving ? 0.5 : 1)
        .accessibilityLabel("保存")
    }

    private var textSizeBar: some View {
        HStack {
            Text("字号")
                .font(.caption)
                .foregroundStyle(GalleryTheme.ink.opacity(0.75))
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
            .tint(GalleryTheme.brassDeep)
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

    private func modeChip(
        _ title: String,
        systemImage: String,
        tool: AnnotationTool,
        forceIdle: Bool = false
    ) -> some View {
        let selected = editor.activeTool == tool
        return Button {
            if forceIdle {
                editor.activeTool = .idle
            } else {
                editor.activeTool = selected ? .idle : tool
            }
            if editor.activeTool != .idle {
                editor.selectedAnnotationID = nil
            }
        } label: {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    selected ? GalleryTheme.ink : GalleryTheme.ivory.opacity(0.55),
                    in: Capsule()
                )
                .foregroundStyle(selected ? GalleryTheme.ivory : GalleryTheme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(forceIdle ? "选择拖动" : title)
    }

    private func iconChip(
        _ systemName: String,
        enabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(GalleryTheme.ivory.opacity(0.55), in: Circle())
                .foregroundStyle(GalleryTheme.ink)
        }
        .buttonStyle(.plain)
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
