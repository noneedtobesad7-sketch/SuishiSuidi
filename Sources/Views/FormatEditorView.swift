import SwiftUI

struct FormatEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var editor: EditorState

    var body: some View {
        NavigationStack {
            Form {
                Section("时间格式") {
                    Picker("时间格式", selection: $editor.timeFormat) {
                        ForEach(TimeWatermarkFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .pickerStyle(.inline)
                }

                Section {
                    Toggle("显示经纬度", isOn: $editor.showCoordinates)
                    Toggle("构图网格", isOn: $editor.showGrid)
                } footer: {
                    Text("经纬度只显示在画面水印上，保存时仍会去掉照片 EXIF。")
                }
            }
            .navigationTitle("格式与网格")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
