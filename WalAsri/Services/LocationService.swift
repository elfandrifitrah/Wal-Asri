import CoreLocation
import Foundation
import MapKit
import os
import ShalatCore

enum LocationLookupResult: Sendable {
    case success(SavedLocation)
    case denied
    case failed(String)
}

/// Lazy, one-shot reduced-accuracy CoreLocation requester.
/// CLLocationManager is instantiated only while locating and released immediately afterward.
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let logger = Logger(subsystem: "com.tristanarkanantapratama.walasri", category: "Location")
    private var manager: CLLocationManager?
    private var completion: ((LocationLookupResult) -> Void)?

    func requestCurrentLocation(completion: @escaping (LocationLookupResult) -> Void) {
        cancel()
        self.completion = completion

        let mgr = CLLocationManager()
        mgr.desiredAccuracy = kCLLocationAccuracyReduced
        mgr.delegate = self
        self.manager = mgr

        let status = mgr.authorizationStatus
        switch status {
        case .denied, .restricted:
            finish(.denied)
        case .notDetermined:
            mgr.requestWhenInUseAuthorization()
            mgr.requestLocation()
        case .authorizedAlways, .authorized:
            mgr.requestLocation()
        @unknown default:
            mgr.requestLocation()
        }
    }

    func cancel() {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
        completion = nil
    }

    private func finish(_ result: LocationLookupResult) {
        let cb = completion
        cancel()
        cb?(result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, let active = self.manager else { return }
            switch status {
            case .denied, .restricted:
                self.finish(.denied)
            case .authorizedAlways, .authorized:
                active.requestLocation()
            default:
                break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.first else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.logger.info("Resolved reduced location: \(loc.coordinate.latitude, privacy: .private), \(loc.coordinate.longitude, privacy: .private)")
            let saved = await self.resolveName(for: loc)
            self.finish(.success(saved))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let nsError = error as NSError
        Task { @MainActor [weak self] in
            guard let self else { return }
            if nsError.domain == kCLErrorDomain && nsError.code == CLError.denied.rawValue {
                self.finish(.denied)
            } else {
                self.logger.error("Location lookup failed: \(error.localizedDescription, privacy: .public)")
                self.finish(.failed(error.localizedDescription))
            }
        }
    }

    private func resolveName(for location: CLLocation) async -> SavedLocation {
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude

        if #available(macOS 26.0, *) {
            if let request = MKReverseGeocodingRequest(location: location) {
                if let items = try? await request.mapItems, let first = items.first {
                    let city = first.addressRepresentations?.cityName
                        ?? first.name
                        ?? nearestOfflineName(lat: lat, lon: lon)
                    let tz = first.timeZone?.identifier ?? TimeZone.current.identifier
                    return SavedLocation(
                        cityName: city,
                        countryName: "",
                        latitude: lat,
                        longitude: lon,
                        timeZoneIdentifier: tz
                    )
                }
            }
        }

        // Offline / macOS 14-15 fallback without deprecated CLGeocoder: match nearest built-in city within ~60 km or use timezone city.
        let fallbackCity = nearestOfflineName(lat: lat, lon: lon)
        return SavedLocation(
            cityName: fallbackCity,
            countryName: "",
            latitude: lat,
            longitude: lon,
            timeZoneIdentifier: TimeZone.current.identifier
        )
    }

    private func nearestOfflineName(lat: Double, lon: Double) -> String {
        let target = CLLocation(latitude: lat, longitude: lon)
        for city in SavedLocation.offlineCities {
            let dist = target.distance(from: CLLocation(latitude: city.latitude, longitude: city.longitude))
            if dist < 60_000 {
                return city.cityName
            }
        }
        let tzParts = TimeZone.current.identifier.split(separator: "/")
        if let last = tzParts.last {
            return String(last).replacingOccurrences(of: "_", with: " ")
        }
        return "Current Location"
    }
}
