import SwiftUI

struct WatermarkEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var editor: EditorState
    let baselineDate: Date
    let baselineLocation: String

    @State private var manualTime: Bool
    @State private var timeDraft: Date
    @State private var manualLocation: Bool
    @State private var locationDraft: String

    init(editor: EditorState, baselineDate: Date, baselineLocation: String) {
        _editor = ObservedObject(wrappedValue: editor)
        self.baselineDate = baselineDate
        self.baselineLocation = baselineLocation
        _manualTime = State(initialValue: editor.timeOverride != nil)
        _timeDraft = State(initialValue: editor.timeOverride ?? baselineDate)
        _manualLocation = State(initialValue: editor.locationOverride != nil)
        _locationDraft = State(initialValue: editor.locationOverride ?? baselineLocation)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("手动修改时间", isOn: $manualTime)
                    if manualTime {
                        DatePicker(
                            "时间",
                            selection: $timeDraft,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    }
                    Text("真实时间：\(WatermarkFormatter.timeString(baselineDate))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("时间")
                }

                Section {
                    Toggle("手动修改地点", isOn: $manualLocation)
                    if manualLocation {
                        TextField("地点", text: $locationDraft)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }
                    Text("真实地点：\(baselineLocation)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("地点")
                }

                Section {
                    Button("恢复真实时间和地点") {
                        manualTime = false
                        manualLocation = false
                        timeDraft = baselineDate
                        locationDraft = baselineLocation
                    }
                }
            }
            .navigationTitle("水印")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { apply() }
                }
            }
        }
    }

    private func apply() {
        editor.timeOverride = manualTime ? timeDraft : nil
        if manualLocation {
            let trimmed = locationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            editor.locationOverride = trimmed.isEmpty ? baselineLocation : trimmed
        } else {
            editor.locationOverride = nil
        }
        dismiss()
    }
}
