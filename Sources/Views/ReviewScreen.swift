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
    @State private var showShapeHelp = false

    var body: some View {
        ZStack {
            Color(red: 0.16, green: 0.12, blue: 0.09).ignoresSafeArea()

            if let image = editor.capturedImage {
                VStack(spacing: 10) {
                    topBar
                    imageArea(image)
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
                    onApply: { text in
                        applyText(text, to: rect)
                        pendingTextRect = nil
                    },
                    onCancel: {
                        pendingTextRect = nil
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
                Label("水印", systemImage: "paintbrush.pointed")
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

            AnnotationRenderer(annotations: editor.annotations)

            AnnotationInputView(
                tool: editor.activeTool,
                onShapeGroup: { strokes in
                    handleShapeGroup(strokes)
                },
                onTextRect: { rect in
                    pendingTextRect = rect
                }
            )
        }
        .aspectRatio(image.size.width / image.size.height, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var toolBar: some View {
        HStack(spacing: 10) {
            toolButton("标记", systemImage: "paintbrush.pointed", tool: .marker)
            toolButton("文字", systemImage: "textbox", tool: .text)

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
            return "用画笔描符号；箭头可一笔、两笔或三笔，停顿稍长也会继续组合识别"
        case .text:
            return "在照片上画一个框，然后在透明画布上用画笔手写"
        case .idle:
            return "点时间或地点可直接改水印；选择「标记」或「文字」后在照片上操作"
        }
    }

    private var displayedLocation: String {
        editor.displayedLocation(fallback: editor.capturedLocation)
    }

    private func toolButton(
        _ title: String,
        systemImage: String,
        tool: AnnotationTool
    ) -> some View {
        let selected = editor.activeTool == tool
        return Button {
            editor.activeTool = selected ? .idle : tool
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

    private func handleShapeGroup(_ strokes: [[CGPoint]]) {
        if let result = ShapeRecognizer.recognize(strokes) {
            addRecognized(result)
            return
        }

        if let last = editor.annotations.last,
           let merged = ShapeRecognizer.recognizeMerging(previous: last, newStrokes: strokes) {
            editor.replaceLastAnnotation(
                with: Annotation(
                    body: .shape(
                        ShapeAnnotation(
                            kind: merged.kind,
                            strokes: merged.strokes,
                            lineWidth: LayoutMetrics.annotationLineWidth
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
                        lineWidth: LayoutMetrics.annotationLineWidth
                    )
                )
            )
        )
    }

    private func addRecognized(_ result: ShapeRecognitionResult) {
        editor.addAnnotation(
            Annotation(
                body: .shape(
                    ShapeAnnotation(
                        kind: result.kind,
                        strokes: result.strokes,
                        lineWidth: LayoutMetrics.annotationLineWidth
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
        editor.addAnnotation(
            Annotation(
                body: .text(
                    TextBoxAnnotation(
                        rect: rect,
                        text: text,
                        fontSize: normalizedFontSize
                    )
                )
            )
        )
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
