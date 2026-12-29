import SwiftUI
import MapKit
import CoreLocation

struct LocationPickerView: View {
    @Binding var locationText: String
    @Binding var coordinate: GeoCoordinate?
    var fallbackCoordinate: GeoCoordinate?
    var liveCoordinate: GeoCoordinate?
    var isReducedAccuracy: Bool = false
    var onResolvedPlace: (() -> Void)?
    var onUsedCurrentLocation: (() -> Void)?

    @State private var query = ""
    @State private var results: [PlaceSearchResult] = []
    @State private var isSearching = false
    @State private var isResolvingPlace = false
    @State private var searchMessage: String?
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var selectedCoordinate: GeoCoordinate?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("搜索地点", text: $query)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        Task { await search() }
                    }
                Button("搜索") {
                    Task { await search() }
                }
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)

                Button("当前位置") {
                    Task { await useCurrentLocation() }
                }
                .disabled(liveCoordinate == nil && fallbackCoordinate == nil)
            }

            if isSearching {
                ProgressView("正在搜索…")
                    .font(.footnote)
            }
            if isResolvingPlace {
                ProgressView("正在补全详细地址…")
                    .font(.footnote)
            }
            if let searchMessage {
                Text(searchMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if isReducedAccuracy {
                Text("精确位置未开启。当前位置只显示到区/县；搜索或点地图选点会显示完整地址。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(results) { result in
                            Button {
                                Task { await apply(result) }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(result.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if !result.subtitle.isEmpty {
                                        Text(result.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 120)
            }

            MapReader { proxy in
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    if let selectedCoordinate {
                        Marker(
                            locationText.isEmpty ? "所选地点" : locationText,
                            coordinate: ChinaCoordinateConverter.mapKitCoordinate(
                                fromStorage: selectedCoordinate
                            )
                        )
                    }
                }
                .mapStyle(.standard)
                .onTapGesture { position in
                    if let tapped = proxy.convert(position, from: .local) {
                        let storage = ChinaCoordinateConverter.storageCoordinate(fromMapKit: tapped)
                        Task { await pick(coordinate: storage) }
                    }
                }
            }
            .frame(minHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text("可搜索或点地图选点；选中后会保留具体地点，并自动补全省市区街道等前缀。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear {
            syncSelection(coordinate ?? fallbackCoordinate, recenter: true)
        }
        .onChange(of: coordinate) { _, newValue in
            syncSelection(newValue, recenter: true)
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        searchMessage = nil
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let selectedCoordinate {
            request.region = MKCoordinateRegion(
                center: ChinaCoordinateConverter.mapKitCoordinate(fromStorage: selectedCoordinate),
                span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
            )
        }

        do {
            let response = try await MKLocalSearch(request: request).start()
            var resolved: [PlaceSearchResult] = []
            for item in response.mapItems {
                guard let name = item.name, !name.isEmpty else { continue }
                let subtitle = await LocationService.displayName(for: item)
                resolved.append(
                    PlaceSearchResult(
                        name: name,
                        subtitle: subtitle == name ? "" : subtitle,
                        coordinate: ChinaCoordinateConverter.storageCoordinate(
                            fromMapKit: item.placemark.coordinate
                        ),
                        mapItem: item
                    )
                )
            }
            results = resolved
            if results.isEmpty {
                searchMessage = "没有找到相关地点"
            }
        } catch {
            searchMessage = "搜索失败，请稍后重试"
        }
    }

    private func apply(_ result: PlaceSearchResult) async {
        isResolvingPlace = true
        defer { isResolvingPlace = false }

        coordinate = result.coordinate
        selectedCoordinate = result.coordinate
        cameraPosition = region(for: result.coordinate)
        onResolvedPlace?()
        locationText = await LocationService.displayName(for: result.mapItem)
    }

    private func pick(coordinate tapped: GeoCoordinate) async {
        isResolvingPlace = true
        defer { isResolvingPlace = false }

        selectedCoordinate = tapped
        coordinate = tapped
        cameraPosition = region(for: tapped)
        onResolvedPlace?()
        locationText = await LocationService.displayName(forCoordinate: tapped)
    }

    private func useCurrentLocation() async {
        guard let current = liveCoordinate ?? fallbackCoordinate else { return }
        isResolvingPlace = true
        defer { isResolvingPlace = false }

        selectedCoordinate = current
        coordinate = current
        cameraPosition = region(for: current)
        onUsedCurrentLocation?()
        locationText = await LocationService.displayName(
            forCoordinate: current,
            administrativeOnly: isReducedAccuracy
        )
    }

    private func syncSelection(_ value: GeoCoordinate?, recenter: Bool) {
        selectedCoordinate = value
        guard recenter, let value else { return }
        cameraPosition = region(for: value)
    }

    private func region(for coordinate: GeoCoordinate) -> MapCameraPosition {
        .region(
            MKCoordinateRegion(
                center: ChinaCoordinateConverter.mapKitCoordinate(fromStorage: coordinate),
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            )
        )
    }
}

private struct PlaceSearchResult: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: GeoCoordinate
    let mapItem: MKMapItem
}
