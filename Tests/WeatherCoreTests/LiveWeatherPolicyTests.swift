import XCTest
@testable import WeatherCore

final class LiveWeatherPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let city = WeatherCity(id: 1, name: "서울", country: "대한민국", latitude: 37.5665, longitude: 126.978)

    func testWeatherRetriesDoubleUpToRegularInterval() {
        var delay: TimeInterval = 0
        for expected: TimeInterval in [30, 60, 120, 240, 480, 900, 900] {
            delay = LiveWeatherPolicy.retryInterval(after: delay)
            XCTAssertEqual(delay, expected)
        }
    }

    private func snapshot(code: Int, rain: Double = 0, showers: Double = 0, snowfall: Double = 0,
                          age: TimeInterval = 0) -> LiveWeatherSnapshot {
        LiveWeatherSnapshot(observedAt: now.addingTimeInterval(-age), weatherCode: code,
                            rain: rain, showers: showers, snowfall: snowfall)
    }

    func testSnowAndFreezingRainUseWeatherCodesWithoutTemperatureGuessing() {
        for code in [71, 73, 75, 77, 85, 86] { XCTAssertEqual(snapshot(code: code).precipitationMode, .snow) }
        for code in [51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82] {
            XCTAssertEqual(snapshot(code: code).precipitationMode, .rain)
        }
        XCTAssertEqual(snapshot(code: 61, rain: 1, snowfall: 0.1).precipitationMode, .snow)
    }

    func testDryThunderstormAndFairWeatherUseChosenFallback() {
        for code in [0, 1, 2, 3, 45, 48, 95, 96, 97, 99] {
            XCTAssertEqual(LiveWeatherPolicy.mode(snapshot: snapshot(code: code), fallback: .cherryBlossom,
                                                  now: now, manualUntil: nil), .cherryBlossom)
        }
        XCTAssertEqual(snapshot(code: 95, showers: 0.1).precipitationMode, .rain)
    }

    func testManualChoiceExpiresAtThirtyMinutesAndStaleDataFallsBack() {
        let snow = snapshot(code: 73)
        let expiry = now.addingTimeInterval(LiveWeatherPolicy.manualOverrideDuration)
        XCTAssertNil(LiveWeatherPolicy.mode(snapshot: snow, fallback: .autumn, now: now, manualUntil: expiry))
        XCTAssertEqual(LiveWeatherPolicy.mode(snapshot: snow, fallback: .autumn, now: expiry, manualUntil: expiry), .snow)
        XCTAssertEqual(LiveWeatherPolicy.mode(snapshot: snapshot(code: 73, age: 3_601), fallback: .bubbles,
                                              now: now, manualUntil: nil), .bubbles)
        XCTAssertEqual(LiveWeatherPolicy.mode(snapshot: nil, fallback: .confetti, now: now, manualUntil: nil), .confetti)
    }

    func testInvalidAndFutureDataCannotDriveEffects() {
        XCTAssertFalse(snapshot(code: 123).isValid)
        XCTAssertFalse(snapshot(code: 0, rain: -.infinity).isValid)
        XCTAssertFalse(snapshot(code: 0, rain: -0.1).isValid)
        XCTAssertFalse(snapshot(code: 0, snowfall: .nan).isValid)
        XCTAssertFalse(snapshot(code: 0, age: -901).isFresh(at: now))
        XCTAssertTrue(snapshot(code: 0, age: 3_600).isFresh(at: now))
    }

    private func live(_ fields: [String: Any], in city: WeatherCity? = nil, at date: Date? = nil,
                      offset: Int = 0) throws -> LiveWeatherSnapshot {
        let place = city ?? self.city, time = date ?? now
        var current: [String: Any] = ["time": time.timeIntervalSince1970, "weather_code": 0,
                                      "rain": 0, "showers": 0, "snowfall": 0]
        current.merge(fields) { _, new in new }
        let data = try JSONSerialization.data(withJSONObject: [
            "latitude": place.latitude, "longitude": place.longitude,
            "utc_offset_seconds": offset, "current": current
        ])
        return try LiveWeatherSnapshot.decode(data, for: place, now: time)
    }

    func testPrecipitationUsesHourlyRatesAndSeparateSnowUnits() throws {
        var options = LiveWeatherOptions()
        let rain = try live(["interval": 900, "rain": 0.5, "showers": 0.125])
        XCTAssertEqual(rain.adjustments(for: options), .init())
        options.followPrecipitation = true
        let hourly = try live(["interval": 3600, "rain": 2.5])
        let snow = try live(["interval": 900, "snowfall": 0.1875, "rain": 10])
        for sample in [rain, hourly, snow] {
            XCTAssertEqual(try XCTUnwrap(sample.adjustments(for: options).intensity), 0.6, accuracy: 0.0001)
        }
        XCTAssertEqual(try live(["interval": 900, "snowfall": 5]).adjustments(for: options).intensity, 1)
        XCTAssertNil(try live(["rain": 1]).adjustments(for: options).intensity)
        XCTAssertNil(try live(["interval": 0, "rain": 1]).adjustments(for: options).intensity)
        XCTAssertNil(try live(["interval": 900]).adjustments(for: options).intensity)
    }

    func testAutomaticWindUsesSourceBearingAndSpeedIndependently() throws {
        var options = LiveWeatherOptions()
        let east = try live(["wind_direction_10m": 90, "wind_speed_10m": 6])
        options.followWindSpeed = true
        XCTAssertNil(east.adjustments(for: options).wind)
        XCTAssertEqual(east.adjustments(for: options).windStrength, 0.5)
        options.followWindSpeed = false
        options.followWindDirection = true
        XCTAssertNil(east.adjustments(for: options).windStrength)
        XCTAssertEqual(east.adjustments(for: options).wind, -1)
        options.followWindSpeed = true
        for degrees in [0, 180, 360] {
            XCTAssertEqual(try live(["wind_direction_10m": degrees]).adjustments(for: options).wind, 0)
        }
        let west = try live(["wind_direction_10m": 270, "wind_speed_10m": 20])
        XCTAssertEqual(west.adjustments(for: options).wind, 1)
        XCTAssertEqual(west.adjustments(for: options).windStrength, 1)
        let invalid = try live(["wind_direction_10m": 361, "wind_speed_10m": -1, "temperature_2m": 1000])
        XCTAssertEqual(invalid.adjustments(for: options), .init())
        XCTAssertNil(invalid.temperature)
    }

    func testDryModesFollowCityDayAndHemisphereUntilPrecipitationOrExpiry() throws {
        let south = WeatherCity(id: 2, name: "Sydney", latitude: -33.9, longitude: 151)
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-05-31T16:00:00Z"))
        var options = LiveWeatherOptions()
        func mode(_ sample: LiveWeatherSnapshot, age: Double = 0) -> WeatherMode? {
            LiveWeatherPolicy.mode(snapshot: sample, fallback: .confetti, now: date.addingTimeInterval(age),
                                   manualUntil: nil, options: options)
        }
        let day = try live(["is_day": 1], at: date, offset: 9 * 3600)
        let night = try live(["is_day": 0], at: date, offset: 9 * 3600)
        XCTAssertEqual(mode(day), .confetti)
        options.useDayNight = true
        XCTAssertEqual(mode(day), .bubbles)
        XCTAssertEqual(mode(night), .fireflies)
        XCTAssertEqual(mode(try live(["is_day": 0], in: south, at: date, offset: 10 * 3600)), .snow)
        XCTAssertEqual(mode(try live(["is_day": 1], at: date)), .cherryBlossom)
        XCTAssertEqual(mode(try live(["is_day": 1], in: south, at: date)), .autumn)
        XCTAssertEqual(mode(try live(["is_day": 0], at: date)), .stardust)
        options.dayMode = .stardust
        options.nightMode = .cherryBlossom
        XCTAssertEqual(mode(day), .stardust)
        XCTAssertEqual(mode(night), .cherryBlossom)
        XCTAssertEqual(mode(day, age: 3601), .confetti)
        XCTAssertEqual(mode(try live(["is_day": NSNull()], at: date)), .confetti)
        XCTAssertEqual(mode(try live(["is_day": 1, "snowfall": 0.1], at: date)), .snow)
        XCTAssertEqual(mode(try live(["is_day": 0, "showers": 0.1], at: date)), .rain)
        XCTAssertEqual(try JSONDecoder().decode(LiveWeatherOptions.self, from: JSONEncoder().encode(options)), options)
    }

    func testResponseDecodingChecksCoordinatesTimeAndNullValues() throws {
        func payload(latitude: Double = 37.57, time: Double = 1_800_000_000, rain: String = "0") -> Data {
            Data("""
            {"latitude":\(latitude),"longitude":126.98,"current":{
            "time":\(time),"weather_code":61,"rain":\(rain),"showers":0,"snowfall":0}}
            """.utf8)
        }
        XCTAssertEqual(try LiveWeatherSnapshot.decode(payload(), for: city, now: now).precipitationMode, .rain)
        XCTAssertThrowsError(try LiveWeatherSnapshot.decode(payload(latitude: 0), for: city, now: now))
        XCTAssertThrowsError(try LiveWeatherSnapshot.decode(payload(time: 1_799_996_399), for: city, now: now))
        XCTAssertThrowsError(try LiveWeatherSnapshot.decode(payload(rain: "null"), for: city, now: now))
    }

    #if SWIFT_PACKAGE
    func testEnglishDefaultsWithoutAppResources() {
        XCTAssertEqual(snapshot(code: 0).conditionDescription, "Clear")
        XCTAssertEqual(snapshot(code: 3).conditionDescription, "Cloudy")
        XCTAssertEqual(snapshot(code: 48).conditionDescription, "Foggy")
        XCTAssertEqual(snapshot(code: 61).conditionDescription, "Rain")
        XCTAssertEqual(snapshot(code: 73).conditionDescription, "Snow")
        XCTAssertEqual(snapshot(code: 95).conditionDescription, "Thunderstorms without precipitation")
        XCTAssertEqual(LiveWeatherError.invalidResponse.errorDescription, "The weather data was invalid.")
        XCTAssertEqual(LiveWeatherError.staleResponse.errorDescription, "Current weather data is unavailable.")
    }
    #endif

    func testCityPersistenceAndValidation() throws {
        XCTAssertEqual(try JSONDecoder().decode(WeatherCity.self, from: JSONEncoder().encode(city)), city)
        XCTAssertTrue(city.isValid)
        XCTAssertFalse(WeatherCity(id: 1, name: " ", latitude: 37, longitude: 127).isValid)
        XCTAssertFalse(WeatherCity(id: 1, name: "서울", latitude: 91, longitude: 127).isValid)
        XCTAssertFalse(WeatherCity(id: 1, name: "서울", latitude: 37, longitude: .nan).isValid)
        XCTAssertEqual(WeatherCity(id: 1, name: "서울", country: "대한민국", admin1: "서울",
                                  latitude: 37, longitude: 127).displayName, "서울, 대한민국")
    }
}
