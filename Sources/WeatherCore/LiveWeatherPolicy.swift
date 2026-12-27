import Foundation

public struct WeatherCity: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let country: String?
    public let admin1: String?
    public let latitude: Double
    public let longitude: Double

    public init(id: Int, name: String, country: String? = nil, admin1: String? = nil,
                latitude: Double, longitude: Double) {
        self.id = id; self.name = name; self.country = country; self.admin1 = admin1
        self.latitude = latitude; self.longitude = longitude
    }

    public var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 200
            && latitude.isFinite && longitude.isFinite
            && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    public var displayName: String {
        [name, admin1, country].compactMap { $0 }.reduce(into: [String]()) {
            if !$1.isEmpty && !$0.contains($1) { $0.append($1) }
        }.joined(separator: ", ")
    }
}

public enum LiveWeatherError: Error, LocalizedError {
    case invalidResponse
    case staleResponse

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: return String(localized: "The weather data was invalid.", table: "LiveWeather")
        case .staleResponse: return String(localized: "Current weather data is unavailable.", table: "LiveWeather")
        }
    }
}

public struct LiveWeatherOptions: Codable, Equatable, Sendable {
    public var followPrecipitation = false
    public var followWindSpeed = false
    public var followWindDirection = false
    public var showSummary = false
    public var useDayNight = false
    /// An unspecified day or night effect follows the selected city's season.
    public var dayMode: WeatherMode?
    public var nightMode: WeatherMode?

    public init() {}
}

/// A missing value leaves the corresponding manual setting in control.
public struct LiveWeatherAdjustments: Equatable, Sendable {
    public var intensity: Double?
    public var wind: Double?
    public var windStrength: Double?

    public init() {}
}

public struct LiveWeatherSnapshot: Equatable, Sendable {
    public let observedAt: Date
    public let weatherCode: Int
    public let rain: Double
    public let showers: Double
    public let snowfall: Double
    public private(set) var temperature: Double?
    private var interval: Double?
    private var windSpeed: Double?
    private var windDirection: Double?
    fileprivate var isDay: Bool?
    fileprivate var seasonalMode: WeatherMode?

    public init(observedAt: Date, weatherCode: Int, rain: Double, showers: Double, snowfall: Double) {
        self.observedAt = observedAt; self.weatherCode = weatherCode
        self.rain = rain; self.showers = showers; self.snowfall = snowfall
    }

    public var isValid: Bool {
        Self.supportedCodes.contains(weatherCode)
            && [rain, showers, snowfall].allSatisfy { $0.isFinite && (0...1_000).contains($0) }
            && observedAt.timeIntervalSince1970.isFinite
    }

    public func isFresh(at now: Date) -> Bool {
        let age = now.timeIntervalSince(observedAt)
        return isValid && age >= -900 && age <= LiveWeatherPolicy.maximumAge
    }

    public var precipitationMode: WeatherMode? {
        guard isValid else { return nil }
        if snowfall > 0 || [71, 73, 75, 77, 85, 86].contains(weatherCode) { return .snow }
        if rain + showers > 0 || [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82].contains(weatherCode) {
            return .rain
        }
        return nil
    }

    public var conditionDescription: String {
        if let mode = precipitationMode {
            return mode == .snow ? String(localized: "Snow", table: "LiveWeather")
                                 : String(localized: "Rain", table: "LiveWeather")
        }
        switch weatherCode {
        case 0, 1: return String(localized: "Clear", table: "LiveWeather")
        case 2, 3: return String(localized: "Cloudy", table: "LiveWeather")
        case 45, 48: return String(localized: "Foggy", table: "LiveWeather")
        case 95, 96, 97, 99: return String(localized: "Thunderstorms without precipitation", table: "LiveWeather")
        default: return String(localized: "Default effect", table: "LiveWeather")
        }
    }

    public func adjustments(for options: LiveWeatherOptions) -> LiveWeatherAdjustments {
        var result = LiveWeatherAdjustments()
        if options.followPrecipitation, let mode = precipitationMode, let interval {
            // Open-Meteo sums over the preceding interval. Scale to 10 mm/h of rain or 3 cm/h of snow.
            let fraction = (mode == .snow ? snowfall / 3 : (rain + showers) / 10) * 3600 / interval
            result.intensity = 0.2 + 0.8 * sqrt(min(1, fraction))
        }
        if options.followWindSpeed, let windSpeed { result.windStrength = min(1, windSpeed / 12) }
        if options.followWindDirection, let windDirection {
            // Bearings point toward the source. Wind from the east moves particles left.
            let horizontal = -sin(windDirection * .pi / 180)
            result.wind = abs(horizontal) < 0.0001 ? 0 : horizontal
        }
        return result
    }

    private static func season(at date: Date, offset: Int, latitude: Double, isDay: Bool) -> WeatherMode? {
        guard let zone = TimeZone(secondsFromGMT: offset) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let month = (calendar.component(.month, from: date) + (latitude < 0 ? 6 : 0)) % 12
        switch month {
        case 3...5: return isDay ? .cherryBlossom : .stardust
        case 6...8: return isDay ? .bubbles : .fireflies
        case 9...11: return isDay ? .autumn : .stardust
        default: return .snow
        }
    }

    public static func decode(_ data: Data, for city: WeatherCity, now: Date) throws -> Self {
        struct Response: Decodable {
            struct Current: Decodable {
                let time: Double
                let weather_code: Int
                let rain: Double
                let showers: Double
                let snowfall: Double
                let interval: Double?
                let temperature_2m: Double?
                let wind_speed_10m: Double?
                let wind_direction_10m: Double?
                let is_day: Int?
            }
            let latitude: Double
            let longitude: Double
            let utc_offset_seconds: Int?
            let current: Current
        }
        guard city.isValid, data.count <= 512_000 else { throw LiveWeatherError.invalidResponse }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let longitudeDelta = abs(response.longitude - city.longitude)
        guard response.latitude.isFinite, response.longitude.isFinite,
              (-90...90).contains(response.latitude), (-180...180).contains(response.longitude),
              abs(response.latitude - city.latitude) <= 2,
              min(longitudeDelta, 360 - longitudeDelta) <= 2 else { throw LiveWeatherError.invalidResponse }
        let current = response.current
        var result = Self(observedAt: Date(timeIntervalSince1970: current.time), weatherCode: current.weather_code,
                          rain: current.rain, showers: current.showers, snowfall: current.snowfall)
        guard result.isValid else { throw LiveWeatherError.invalidResponse }
        guard result.isFresh(at: now) else { throw LiveWeatherError.staleResponse }
        if let seconds = current.interval, (1...3600).contains(seconds) { result.interval = seconds }
        if let value = current.temperature_2m, (-100...70).contains(value) { result.temperature = value }
        if let speed = current.wind_speed_10m, (0...150).contains(speed) { result.windSpeed = speed }
        if let bearing = current.wind_direction_10m, (0...360).contains(bearing) { result.windDirection = bearing }
        if let day = current.is_day, day == 0 || day == 1 {
            result.isDay = day == 1
            if let offset = response.utc_offset_seconds, (-43_200...50_400).contains(offset) {
                result.seasonalMode = season(at: result.observedAt, offset: offset, latitude: city.latitude, isDay: day == 1)
            }
        }
        return result
    }

    private static let supportedCodes: Set<Int> = [0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57,
                                                  61, 63, 65, 66, 67, 71, 73, 75, 77,
                                                  80, 81, 82, 85, 86, 95, 96, 97, 99]
}

public enum LiveWeatherPolicy {
    public static let refreshInterval: TimeInterval = 15 * 60
    public static let firstRetryInterval: TimeInterval = 30
    public static let maximumAge: TimeInterval = 60 * 60
    public static let manualOverrideDuration: TimeInterval = 30 * 60

    public static func retryInterval(after previous: TimeInterval) -> TimeInterval {
        min(refreshInterval, max(firstRetryInterval, previous * 2))
    }

    /// nil keeps the user's manual choice while its temporary override is active.
    public static func mode(snapshot: LiveWeatherSnapshot?, fallback: WeatherMode,
                            now: Date, manualUntil: Date?, options: LiveWeatherOptions = .init()) -> WeatherMode? {
        if let manualUntil, manualUntil > now { return nil }
        guard let snapshot, snapshot.isFresh(at: now) else { return fallback }
        if let precipitation = snapshot.precipitationMode { return precipitation }
        guard options.useDayNight, let isDay = snapshot.isDay else { return fallback }
        return (isDay ? options.dayMode : options.nightMode) ?? snapshot.seasonalMode ?? fallback
    }
}
