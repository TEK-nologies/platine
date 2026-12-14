import Foundation
import Combine
import CoreLocation

/// Météo des six prochaines heures via Open-Meteo (gratuit, sans clé, sans compte).
/// Position du Mac (Localisation) si autorisée, sinon la ville choisie dans les réglages.
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherService()

    struct Current { let temperature: Double; let code: Int; let isDay: Bool }
    struct Hour: Identifiable { let id = UUID(); let date: Date; let temperature: Double; let code: Int; let isDay: Bool }

    @Published private(set) var current: Current?
    @Published private(set) var hourly: [Hour] = []
    @Published private(set) var cityName = ""
    @Published private(set) var error: String?

    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private let locationManager = CLLocationManager()
    private var lastLocation: CLLocation?
    /// Nom de la ville trouvé à partir de la position (géocodage inverse d'Apple), au lieu de « Ma position ».
    private var placeName: String?
    private let geocoder = CLGeocoder()

    func start() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        Prefs.shared.$weatherCity.map { _ in () }
            .merge(with: Prefs.shared.$weatherUseLocation.map { _ in () },
                   Prefs.shared.$weatherEnabled.map { _ in () })
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &cancellables)
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 120
    }

    // MARK: Localisation

    private var locationAuthorized: Bool {
        let s = locationManager.authorizationStatus
        return s == .authorizedAlways || s.rawValue == 4 // 4 = « lorsque l'app est active »
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Diagnostics.log("Localisation : statut \(manager.authorizationStatus.rawValue)", key: "location")
        if locationAuthorized && Prefs.shared.weatherUseLocation { manager.requestLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        lastLocation = loc
        fetch(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude, name: placeName ?? String(localized: "Ici"))
        geocoder.reverseGeocodeLocation(loc) { [weak self] marks, _ in
            guard let self, let m = marks?.first, let name = m.locality ?? m.subAdministrativeArea ?? m.name else { return }
            DispatchQueue.main.async {
                self.placeName = name
                if self.current != nil { self.cityName = name }
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Diagnostics.log("Localisation indisponible : \(error.localizedDescription) — repli sur la ville", key: "location")
        refreshFromCity()
    }

    func format(_ celsius: Double) -> String {
        let v = Prefs.shared.weatherCelsius ? celsius : celsius * 9 / 5 + 32
        return "\(Int(v.rounded()))°"
    }

    func refresh() {
        guard Prefs.shared.weatherEnabled else { return }
        if Prefs.shared.weatherUseLocation {
            switch locationManager.authorizationStatus {
            case .notDetermined:
                locationManager.requestWhenInUseAuthorization()
                // Sans réponse à la demande de localisation, on affiche quand même la météo de la ville.
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    guard let self, self.locationManager.authorizationStatus == .notDetermined else { return }
                    self.refreshFromCity()
                }
                return
            case .denied, .restricted:
                break
            default:
                if let loc = lastLocation, Date().timeIntervalSince(loc.timestamp) < 3600 {
                    fetch(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude, name: placeName ?? String(localized: "Ici"))
                } else {
                    locationManager.requestLocation()
                }
                return
            }
        }
        refreshFromCity()
    }

    private func refreshFromCity() {
        let city = Prefs.shared.weatherCity.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty else { error = String(localized: "Choisissez une ville dans les réglages"); return }
        Task {
            var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
            geo.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"), .init(name: "language", value: "fr")]
            guard let (gData, _) = try? await URLSession.shared.data(from: geo.url!),
                  let gJSON = try? JSONSerialization.jsonObject(with: gData) as? [String: Any],
                  let place = (gJSON["results"] as? [[String: Any]])?.first,
                  let lat = place["latitude"] as? Double, let lon = place["longitude"] as? Double else {
                await MainActor.run { self.error = String(localized: "Ville introuvable : \(city)") }
                return
            }
            await MainActor.run { self.fetch(latitude: lat, longitude: lon, name: place["name"] as? String ?? city) }
        }
    }

    private func fetch(latitude: Double, longitude: Double, name: String) {
        Task {
            do {
                var f = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
                f.queryItems = [
                    .init(name: "latitude", value: String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), latitude)),
                    .init(name: "longitude", value: String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), longitude)),
                    .init(name: "current", value: "temperature_2m,weather_code,is_day"),
                    .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
                    .init(name: "forecast_hours", value: "7"),
                    .init(name: "timezone", value: "auto"),
                    .init(name: "timeformat", value: "unixtime"),
                ]
                let (fData, _) = try await URLSession.shared.data(from: f.url!)
                guard let json = try JSONSerialization.jsonObject(with: fData) as? [String: Any],
                      let cur = json["current"] as? [String: Any],
                      let hourly = json["hourly"] as? [String: Any] else { throw URLError(.cannotParseResponse) }

                let current = Current(temperature: (cur["temperature_2m"] as? NSNumber)?.doubleValue ?? 0,
                                      code: (cur["weather_code"] as? NSNumber)?.intValue ?? 0,
                                      isDay: ((cur["is_day"] as? NSNumber)?.intValue ?? 1) == 1)
                let times = hourly["time"] as? [NSNumber] ?? []
                let temps = hourly["temperature_2m"] as? [NSNumber] ?? []
                let codes = hourly["weather_code"] as? [NSNumber] ?? []
                let days = hourly["is_day"] as? [NSNumber] ?? []
                var hours: [Hour] = []
                for i in 0..<min(times.count, temps.count, codes.count) {
                    let date = Date(timeIntervalSince1970: times[i].doubleValue)
                    guard date > Date().addingTimeInterval(-1800) else { continue }
                    hours.append(Hour(date: date, temperature: temps[i].doubleValue, code: codes[i].intValue,
                                      isDay: i < days.count ? days[i].intValue == 1 : true))
                }
                let nextHours = Array(hours.prefix(6))
                Diagnostics.log("Météo : \(name) \(Int(current.temperature))°C", key: "weather")
                await MainActor.run {
                    self.cityName = name
                    self.current = current
                    self.hourly = nextHours
                    self.error = nil
                }
            } catch {
                Diagnostics.log("Météo indisponible : \(error.localizedDescription)", key: "weather")
                await MainActor.run { self.error = String(localized: "Météo indisponible") }
            }
        }
    }

    // Codes météo WMO → symbole SF et libellé.
    static func symbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func label(for code: Int) -> String {
        switch code {
        case 0: return String(localized: "Ciel dégagé")
        case 1: return String(localized: "Plutôt dégagé")
        case 2: return String(localized: "Partiellement nuageux")
        case 3: return String(localized: "Couvert")
        case 45, 48: return String(localized: "Brouillard")
        case 51, 53, 55, 56, 57: return String(localized: "Bruine")
        case 61, 63, 65, 66, 67: return String(localized: "Pluie")
        case 80, 81, 82: return String(localized: "Averses")
        case 71, 73, 75, 77, 85, 86: return String(localized: "Neige")
        case 95, 96, 99: return String(localized: "Orage")
        default: return "—"
        }
    }
}
