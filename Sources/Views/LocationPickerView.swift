import SwiftUI
import MapKit
import CoreLocation

struct LocationPickerView: View {
    @Binding var locationText: String
    @Binding var coordinate: GeoCoordinate?
    var fallbackCoordinate: GeoCoordinate?

    @State private var query = ""
    @State private var results: [PlaceSearchResult] = []
    @State private var isSearching = false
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
            }

            if isSearching {
                ProgressView("正在搜索…")
                    .font(.footnote)
            }
            if let searchMessage {
                Text(searchMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(results) { result in
                            Button {
                                apply(result)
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
                    if let selectedCoordinate {
                        Marker(
                            locationText.isEmpty ? "所选地点" : locationText,
                            coordinate: selectedCoordinate.clCoordinate
                        )
                    }
                }
                .mapStyle(.standard)
                .onTapGesture { position in
                    if let tapped = proxy.convert(position, from: .local) {
                        Task { await pick(coordinate: GeoCoordinate(tapped), suggestedName: nil) }
                    }
                }
            }
            .frame(minHeight: 220)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text("可搜索或点地图选点；选中后仍可改下面的地点文字。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear {
            let start = coordinate ?? fallbackCoordinate
            selectedCoordinate = start
            if let start {
                cameraPosition = .region(
                    MKCoordinateRegion(
                        center: start.clCoordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
                    )
                )
            }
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
                center: selectedCoordinate.clCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.4, longitudeDelta: 0.4)
            )
        }

        do {
            let response = try await MKLocalSearch(request: request).start()
            results = response.mapItems.compactMap { item in
                guard let name = item.name, !name.isEmpty else { return nil }
                let subtitle = [
                    item.placemark.locality,
                    item.placemark.administrativeArea,
                    item.placemark.country
                ]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
                return PlaceSearchResult(
                    name: name,
                    subtitle: subtitle,
                    coordinate: GeoCoordinate(item.placemark.coordinate)
                )
            }
            if results.isEmpty {
                searchMessage = "没有找到相关地点"
            }
        } catch {
            searchMessage = "搜索失败，请稍后重试"
        }
    }

    private func apply(_ result: PlaceSearchResult) {
        locationText = result.name
        coordinate = result.coordinate
        selectedCoordinate = result.coordinate
        cameraPosition = .region(
            MKCoordinateRegion(
                center: result.coordinate.clCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            )
        )
    }

    private func pick(coordinate tapped: GeoCoordinate, suggestedName: String?) async {
        selectedCoordinate = tapped
        coordinate = tapped
        cameraPosition = .region(
            MKCoordinateRegion(
                center: tapped.clCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            )
        )

        if let suggestedName, !suggestedName.isEmpty {
            locationText = suggestedName
            return
        }

        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: tapped.latitude, longitude: tapped.longitude)
        let placemarks = try? await geocoder.reverseGeocodeLocation(location)
        if let placemark = placemarks?.first {
            locationText = LocationService.displayName(for: placemark)
        } else if locationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            locationText = WatermarkFormatter.coordinateString(tapped)
        }
    }
}

private struct PlaceSearchResult: Identifiable {
    let id = UUID()
    let name: String
    let subtitle: String
    let coordinate: GeoCoordinate
}
