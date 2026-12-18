import Combine
import Foundation
import MapKit
import os
import ShalatCore

struct CitySearchResult: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let offlineLocation: SavedLocation?
}

/// Lazy MapKit city search (created only while a search field is visible, freed on close).
/// Debounces input by 300ms, clamps queries to 100 chars, and includes instant offline city matches.
@MainActor
final class CitySearchService: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published private(set) var results: [CitySearchResult] = []
    @Published private(set) var isSearching: Bool = false

    private let logger = Logger(subsystem: "com.tristanarkanantapratama.walasri", category: "CitySearch")
    private var completer: MKLocalSearchCompleter?
    private var completionsByID: [String: MKLocalSearchCompletion] = [:]
    private var debounceTask: Task<Void, Never>?

    override init() {
        super.init()
        showOfflineDefaults()
    }

    deinit {
        debounceTask?.cancel()
    }

    func updateQuery(_ rawQuery: String) {
        debounceTask?.cancel()
        let cleaned = String(rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))

        guard !cleaned.isEmpty else {
            isSearching = false
            showOfflineDefaults()
            return
        }

        // Immediate offline matches so results appear even with zero internet.
        let offline = offlineMatches(for: cleaned)
        self.results = offline
        self.isSearching = true

        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self else { return }
            self.startCompleter(query: cleaned)
        }
    }

    func resolve(_ item: CitySearchResult) async -> SavedLocation? {
        if let offline = item.offlineLocation {
            return offline
        }
        guard let completion = completionsByID[item.id] else { return nil }

        let request = MKLocalSearch.Request(completion: completion)
        request.resultTypes = .address
        let search = MKLocalSearch(request: request)
        do {
            let response = try await search.start()
            guard let mapItem = response.mapItems.first else { return nil }
            let coord = mapItem.placemark.coordinate
            let city = mapItem.placemark.locality
                ?? mapItem.name
                ?? item.title
            let country = mapItem.placemark.country ?? item.subtitle
            let tz = mapItem.timeZone?.identifier ?? TimeZone.current.identifier
            logger.info("Selected city: \(city, privacy: .private) tz=\(tz, privacy: .public)")
            return SavedLocation(
                cityName: city,
                countryName: country,
                latitude: coord.latitude,
                longitude: coord.longitude,
                timeZoneIdentifier: tz
            )
        } catch {
            logger.error("City lookup failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func teardown() {
        debounceTask?.cancel()
        debounceTask = nil
        completer?.cancel()
        completer?.delegate = nil
        completer = nil
        completionsByID.removeAll()
    }

    private func startCompleter(query: String) {
        if completer == nil {
            let comp = MKLocalSearchCompleter()
            comp.delegate = self
            comp.resultTypes = .address
            completer = comp
        }
        completer?.queryFragment = query
    }

    private func showOfflineDefaults() {
        completionsByID.removeAll()
        results = SavedLocation.offlineCities.map { loc in
            CitySearchResult(
                id: "offline-\(loc.cityName)-\(loc.countryName)",
                title: loc.cityName,
                subtitle: loc.countryName,
                offlineLocation: loc
            )
        }
    }

    private func offlineMatches(for query: String) -> [CitySearchResult] {
        SavedLocation.offlineCities
            .filter {
                $0.cityName.localizedCaseInsensitiveContains(query)
                || $0.countryName.localizedCaseInsensitiveContains(query)
            }
            .map { loc in
                CitySearchResult(
                    id: "offline-\(loc.cityName)-\(loc.countryName)",
                    title: loc.cityName,
                    subtitle: loc.countryName,
                    offlineLocation: loc
                )
            }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            let raw = self.completer?.results ?? []
            self.isSearching = false
            self.completionsByID.removeAll()
            var merged: [CitySearchResult] = []
            for (idx, item) in raw.prefix(12).enumerated() {
                let id = "mk-\(idx)-\(item.title)-\(item.subtitle)"
                self.completionsByID[id] = item
                merged.append(CitySearchResult(
                    id: id,
                    title: item.title,
                    subtitle: item.subtitle,
                    offlineLocation: nil
                ))
            }
            if !merged.isEmpty {
                self.results = merged
            }
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.isSearching = false
        }
    }
}
