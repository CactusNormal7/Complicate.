import Foundation
import CoreLocation
import os

#if canImport(WeatherKit)
import WeatherKit
#endif

/// Air quality index and live UV index for the user's current area.
///
/// Two different sources, for a reason:
///
/// - **UV** comes from WeatherKit, which reports it natively and is already
///   entitled on an Apple developer account. No third party, no API key.
/// - **AQI** is not in WeatherKit at all, so it comes from Open-Meteo's air
///   quality endpoint — free, keyless, no account, and it returns both the
///   European and US AQI scales so we can match what the user's region expects.
///
/// Location is coarse on purpose: `CLLocationAccuracy` at kilometre scale is
/// plenty for regional air quality, keeps the "precise location" toggle off, and
/// costs a fraction of the power of a fine fix on a background wake-up.
public final class EnvironmentMetricProvider: NSObject, MetricProviding, @unchecked Sendable {

    public static let shared = EnvironmentMetricProvider()

    private let locationManager = CLLocationManager()
    private let store: SharedStore
    private let session: URLSession
    private let logger = Logger(subsystem: "com.complicate.app", category: "Environment")

    public init(store: SharedStore = .shared) {
        self.store = store

        let configuration = URLSessionConfiguration.ephemeral
        // A background wake-up that hangs on the network is a wake-up wasted, and
        // watchOS will kill us long before URLSession's 60 s default gives up.
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration)

        super.init()
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    public var provided: Set<MetricKind> { [.airQuality, .ultravioletIndex] }

    public func authorizationState() async -> ProviderAuthorization {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return .granted
        case .denied, .restricted:                    return .denied
        case .notDetermined:                          return .notDetermined
        @unknown default:                             return .notDetermined
        }
    }

    public func requestAuthorization() {
        locationManager.requestWhenInUseAuthorization()
    }

    public func read(_ kinds: Set<MetricKind>) async -> [MetricKind: MetricValue] {
        let wanted = kinds.intersection(provided)
        guard !wanted.isEmpty else { return [:] }

        let authorization = await authorizationState()
        guard authorization == .granted else {
            return allMarked(wanted, as: authorization.metricState)
        }

        guard let coordinate = await currentCoordinate() else {
            return allMarked(wanted, as: .noData)
        }

        var results: [MetricKind: MetricValue] = [:]

        // Both reads are network-bound and independent, and a background wake-up
        // is far too short to run them one after the other.
        await withTaskGroup(of: (MetricKind, MetricValue)?.self) { group in
            if wanted.contains(.airQuality) {
                group.addTask { (.airQuality, await self.airQuality(at: coordinate)) }
            }
            if wanted.contains(.ultravioletIndex) {
                group.addTask { (.ultravioletIndex, await self.ultraviolet(at: coordinate)) }
            }
            for await entry in group {
                guard let entry else { continue }
                results[entry.0] = entry.1
            }
        }
        return results
    }

    // MARK: - Location

    /// The last known fix, refreshed only when it has gone stale. Requesting a
    /// new fix on every tick is the single most expensive thing an environment
    /// complication can do to a watch battery.
    private func currentCoordinate() async -> CLLocationCoordinate2D? {
        if let cached: CachedLocation = store.codable(CachedLocation.self, forKey: .lastKnownLocation),
           Date.now.timeIntervalSince(cached.date) < 3600 {
            return CLLocationCoordinate2D(latitude: cached.latitude, longitude: cached.longitude)
        }

        if let location = locationManager.location,
           Date.now.timeIntervalSince(location.timestamp) < 3 * 3600 {
            cache(location)
            return location.coordinate
        }

        // No usable cached fix. Ask for one, but do not block a background task
        // indefinitely waiting for the radio.
        return await withCheckedContinuation { continuation in
            let delegate = OneShotLocationDelegate { [weak self] location in
                if let location { self?.cache(location) }
                continuation.resume(returning: location?.coordinate)
            }
            self.oneShotDelegate = delegate
            locationManager.delegate = delegate
            locationManager.requestLocation()

            DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
                delegate.timeout()
            }
        }
    }

    private var oneShotDelegate: OneShotLocationDelegate?

    private func cache(_ location: CLLocation) {
        store.setCodable(CachedLocation(latitude: location.coordinate.latitude,
                                        longitude: location.coordinate.longitude,
                                        date: location.timestamp),
                         forKey: .lastKnownLocation)
    }

    struct CachedLocation: Codable, Sendable {
        var latitude: Double
        var longitude: Double
        var date: Date
    }

    // MARK: - Air quality (Open-Meteo)

    private func airQuality(at coordinate: CLLocationCoordinate2D) async -> MetricValue {
        // The scale users recognise differs by region; Europe reads the European
        // AQI, everyone else reads the US one. Requesting both costs nothing.
        var components = URLComponents(string: "https://air-quality-api.open-meteo.com/v1/air-quality")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.3f", coordinate.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.3f", coordinate.longitude)),
            URLQueryItem(name: "current", value: "european_aqi,us_aqi"),
            URLQueryItem(name: "timezone", value: "auto")
        ]

        guard let url = components?.url else { return .unavailable(.airQuality, .failed) }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .unavailable(.airQuality, .failed)
            }
            let payload = try JSONDecoder().decode(AirQualityResponse.self, from: data)

            let usesEuropeanScale = Self.usesEuropeanAQIScale
            let index = usesEuropeanScale
                ? (payload.current.europeanAQI ?? payload.current.usAQI)
                : (payload.current.usAQI ?? payload.current.europeanAQI)

            guard let index else { return .unavailable(.airQuality, .noData) }

            return MetricValue(kind: .airQuality,
                               number: index,
                               text: MetricFormatter.airQualityBand(index),
                               date: .now,
                               expiry: .now.addingTimeInterval(3 * 3600))
        } catch {
            logger.error("AQI fetch failed: \(error.localizedDescription, privacy: .public)")
            return .unavailable(.airQuality, .failed)
        }
    }

    static var usesEuropeanAQIScale: Bool {
        guard let region = Locale.current.region?.identifier else { return false }
        // The EEA scale is what national air-quality services in these countries publish.
        let europeanAQIRegions: Set<String> = [
            "FR", "BE", "NL", "LU", "DE", "AT", "CH", "IT", "ES", "PT", "IE",
            "DK", "SE", "NO", "FI", "IS", "PL", "CZ", "SK", "HU", "SI", "HR",
            "RO", "BG", "GR", "EE", "LV", "LT", "CY", "MT", "GB"
        ]
        return europeanAQIRegions.contains(region)
    }

    private struct AirQualityResponse: Decodable {
        struct Current: Decodable {
            let europeanAQI: Double?
            let usAQI: Double?

            enum CodingKeys: String, CodingKey {
                case europeanAQI = "european_aqi"
                case usAQI = "us_aqi"
            }
        }
        let current: Current
    }

    // MARK: - UV index (WeatherKit)

    private func ultraviolet(at coordinate: CLLocationCoordinate2D) async -> MetricValue {
        #if canImport(WeatherKit)
        do {
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let weather = try await WeatherService.shared.weather(for: location, including: .current)
            let index = Double(weather.uvIndex.value)

            return MetricValue(kind: .ultravioletIndex,
                               number: index,
                               text: MetricFormatter.uvBand(index),
                               date: weather.date,
                               // UV changes with the sun, so an hour is the most
                               // an afternoon reading is worth.
                               expiry: .now.addingTimeInterval(3600))
        } catch {
            logger.error("UV fetch failed: \(error.localizedDescription, privacy: .public)")
            return .unavailable(.ultravioletIndex, .failed)
        }
        #else
        return .unavailable(.ultravioletIndex, .unsupported)
        #endif
    }
}

/// Bridges `requestLocation`'s single callback into an `async` continuation,
/// guaranteeing exactly one resume even if the manager reports twice or never.
private final class OneShotLocationDelegate: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private var completion: ((CLLocation?) -> Void)?
    private let lock = NSLock()

    init(completion: @escaping (CLLocation?) -> Void) {
        self.completion = completion
    }

    private func finish(_ location: CLLocation?) {
        lock.lock()
        let block = completion
        completion = nil
        lock.unlock()
        block?(location)
    }

    func timeout() { finish(nil) }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }
}
