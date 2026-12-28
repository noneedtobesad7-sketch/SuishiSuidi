import SwiftUI

enum WatermarkEditorFocus {
    case all
    case time
    case location
}

struct WatermarkEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var editor: EditorState
    let baselineDate: Date
    let baselineLocation: String
    let baselineCoordinate: GeoCoordinate?
    var liveCoordinate: GeoCoordinate? = nil
    var isReducedAccuracy: Bool = false
    var focus: WatermarkEditorFocus = .all

    @State private var timeText: String
    @State private var timeDraft: Date
    @State private var locationDraft: String
    @State private var coordinateDraft: GeoCoordinate?
    @State private var parseError: String?
    @State private var isMatchingCoordinate = false
    @State private var coordinateMatchMessage: String?
    @State private var geocodeTask: Task<Void, Never>?
    @State private var suppressAddressGeocode = false

    init(
        editor: EditorState,
        baselineDate: Date,
        baselineLocation: String,
        baselineCoordinate: GeoCoordinate?,
        liveCoordinate: GeoCoordinate? = nil,
        isReducedAccuracy: Bool = false,
        focus: WatermarkEditorFocus = .all
    ) {
        _editor = ObservedObject(wrappedValue: editor)
        self.baselineDate = baselineDate
        self.baselineLocation = baselineLocation
        self.baselineCoordinate = baselineCoordinate
        self.liveCoordinate = liveCoordinate
        self.isReducedAccuracy = isReducedAccuracy
        self.focus = focus
        let currentDate = editor.timeOverride ?? baselineDate
        _timeDraft = State(initialValue: currentDate)
        _timeText = State(
            initialValue: WatermarkFormatter.timeString(currentDate, format: editor.timeFormat)
        )
        _locationDraft = State(
            initialValue: editor.locationOverride ?? baselineLocation
        )
        _coordinateDraft = State(
            initialValue: editor.coordinateOverride ?? baselineCoordinate
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                if focus != .location {
                    timeSection
                }
                if focus != .time {
                    locationSection
                }
                Section {
                    Button("恢复真实时间和地点") {
                        timeDraft = baselineDate
                        timeText = WatermarkFormatter.timeString(baselineDate, format: editor.timeFormat)
                        suppressAddressGeocode = true
                        locationDraft = baselineLocation
                        coordinateDraft = baselineCoordinate
                        parseError = nil
                        coordinateMatchMessage = nil
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { apply() }
                }
            }
            .onDisappear {
                geocodeTask?.cancel()
            }
        }
    }

    private var navigationTitle: String {
        switch focus {
        case .all: return "水印"
        case .time: return "编辑时间"
        case .location: return "编辑地点"
        }
    }

    private var timeSection: some View {
        Section {
            TextField("输入时间，例如 2026-12-28 12:29:57", text: $timeText)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .keyboardType(.numbersAndPunctuation)
                .onChange(of: timeText) { _, newValue in
                    if let parsed = WatermarkFormatter.parseTime(newValue) {
                        timeDraft = parsed
                        parseError = nil
                    }
                }

            DatePicker(
                "系统时间",
                selection: $timeDraft,
                displayedComponents: [.date, .hourAndMinute]
            )
            .onChange(of: timeDraft) { _, newValue in
                timeText = WatermarkFormatter.timeString(newValue, format: editor.timeFormat)
                parseError = nil
            }

            Text("真实时间：\(WatermarkFormatter.timeString(baselineDate, format: editor.timeFormat))")
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let parseError {
                Text(parseError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("时间")
        } footer: {
            Text("可以手动输入时间，也可以用系统日期时间选择器。")
        }
    }

    private var locationSection: some View {
        Section {
            TextField("输入地点", text: $locationDraft)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .onSubmit {
                    Task { await matchCoordinateFromAddress() }
                }
                .onChange(of: locationDraft) { _, newValue in
                    if suppressAddressGeocode {
                        suppressAddressGeocode = false
                        return
                    }
                    scheduleAddressGeocode(newValue)
                }

            Button("按地址更新经纬度") {
                Task { await matchCoordinateFromAddress() }
            }
            .disabled(
                locationDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || isMatchingCoordinate
            )

            if isMatchingCoordinate {
                Text("正在匹配经纬度…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let coordinateMatchMessage {
                Text(coordinateMatchMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let coordinateDraft {
                Text("将写入水印的经纬度：\(WatermarkFormatter.coordinateString(coordinateDraft))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("当前还没有可用经纬度")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            LocationPickerView(
                locationText: $locationDraft,
                coordinate: $coordinateDraft,
                fallbackCoordinate: baselineCoordinate,
                liveCoordinate: liveCoordinate,
                isReducedAccuracy: isReducedAccuracy,
                onResolvedPlace: {
                    suppressAddressGeocode = true
                    coordinateMatchMessage = nil
                }
            )

            Text("真实地点：\(baselineLocation)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("地点")
        } footer: {
            Text("可以手动输入地点，也可以在地图上搜索或点选。改地址后会自动匹配经纬度。")
        }
    }

    private func scheduleAddressGeocode(_ address: String) {
        geocodeTask?.cancel()
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        geocodeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            await matchCoordinateFromAddress()
        }
    }

    @MainActor
    private func matchCoordinateFromAddress() async {
        let trimmed = locationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isMatchingCoordinate = true
        coordinateMatchMessage = nil
        let matched = await LocationService.geocodeAddress(
            trimmed,
            near: coordinateDraft ?? baselineCoordinate
        )
        isMatchingCoordinate = false
        if let matched {
            coordinateDraft = matched
            coordinateMatchMessage = "已按地址更新经纬度"
        } else {
            coordinateMatchMessage = "没有匹配到经纬度，可改用地图选点"
        }
    }

    private func apply() {
        if focus != .location {
            guard let parsed = WatermarkFormatter.parseTime(timeText) else {
                parseError = "时间格式无法识别，请输入如 2026-12-28 12:29:57"
                return
            }
            editor.timeOverride = parsed
        }

        if focus != .time {
            let trimmed = locationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            editor.locationOverride = trimmed.isEmpty ? baselineLocation : trimmed
            editor.coordinateOverride = coordinateDraft
        }
        dismiss()
    }
}
