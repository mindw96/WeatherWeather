import Foundation
import WeatherCore

/// This protocol belongs only to the validation session; no live request is made.
private final class WeatherValidationURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var requestCount = 0
    private static var statusCode = 200
    private static var retryAfter: String?
    static let timestamp: Double = 1_800_000_000

    static var requests: Int {
        lock.lock(); defer { lock.unlock() }
        return requestCount
    }

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        requestCount = 0; statusCode = 200; retryAfter = nil
    }

    static func failRequests(status: Int = 503, retryAfter: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        statusCode = status
        self.retryAfter = retryAfter
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requestCount += 1
        let status = Self.statusCode, retryAfter = Self.retryAfter
        Self.lock.unlock()
        guard let url = request.url,
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        func value(_ name: String) -> String { query.first { $0.name == name }?.value ?? "" }
        let data: Data
        if url.host == "geocoding-api.open-meteo.com" {
            let city: String
            switch value("language") {
            case "ko": city = "서울"
            case "en": city = "Seoul"
            default:
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            data = Data("""
            {"results":[{"id":1,"name":"\(city)","latitude":37.5,"longitude":127}]}
            """.utf8)
        } else {
            let fields = Set(value("current").components(separatedBy: ","))
            guard fields.isSuperset(of: ["weather_code", "rain", "showers", "snowfall", "is_day",
                                         "temperature_2m", "wind_speed_10m", "wind_direction_10m"]),
                  value("wind_speed_unit") == "ms", value("timeformat") == "unixtime", value("timezone") == "auto" else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }
            let latitude = value("latitude"), longitude = value("longitude")
            let code = latitude == "38.0" ? 73 : (latitude == "42.0" ? 0 : 61)
            data = Data("""
            {"latitude":\(latitude),"longitude":\(longitude),"utc_offset_seconds":32400,
            "current":{"time":\(Self.timestamp),"interval":900,"temperature_2m":12.1,"is_day":0,
            "wind_speed_10m":6,"wind_direction_10m":90,"weather_code":\(code),
            "rain":\(code == 61 ? 0.625 : 0),"showers":0,"snowfall":0}}
            """.utf8)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                       headerFields: retryAfter.map { ["Retry-After": $0] })!
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.04) { [self] in
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    // Deliberately deliver late replies to exercise cancellation and generation checks.
    override func stopLoading() {}
}

enum LiveWeatherValidation {
    @MainActor
    static func run(to path: String) async {
        WeatherValidationURLProtocol.reset()
        let korean = Bundle.main.preferredLocalizations.first == "ko"
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WeatherValidationURLProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var time = Date(timeIntervalSince1970: WeatherValidationURLProtocol.timestamp)
        var modes: [WeatherMode] = []
        let service = LiveWeatherService(session: session, now: { time }, automaticallyPolls: false) { modes.append($0) }
        let city = WeatherCity(id: 1, name: "서울", latitude: 37.5, longitude: 127)
        let nextCity = WeatherCity(id: 2, name: "도시 B", latitude: 38, longitude: 127)
        var checks: [String: Bool] = [:]
        func waitForReply() async { try? await Task.sleep(nanoseconds: 150_000_000) }
        func finishRequest(_ target: LiveWeatherService? = nil) async {
            let pending = target ?? service
            for _ in 0..<100 {
                if !pending.isFetching && !pending.isSearching { return }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }
        func requestStarted(after count: Int) async -> Bool {
            for _ in 0..<100 {
                if WeatherValidationURLProtocol.requests > count { return true }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            return false
        }

        service.configure(enabled: false, city: city, fallback: .autumn)
        service.refresh(force: true); service.search("서울")
        await waitForReply()
        checks["disabledMakesNoRequests"] = WeatherValidationURLProtocol.requests == 0 && modes.isEmpty

        service.configure(enabled: true, city: city, fallback: .autumn)
        await finishRequest()
        checks["validRainApplied"] = modes.last == .rain && service.lastUpdated == time && !service.isFetching
        checks["localizedRainStatus"] = service.status.hasPrefix(korean ? "비" : "Rain")
        let count = WeatherValidationURLProtocol.requests
        checks["weatherExtrasOptInOnly"] = service.summary == nil && service.adjustments == .init()
        var options = LiveWeatherOptions()
        options.followPrecipitation = true
        options.followWindSpeed = true
        options.followWindDirection = true
        options.showSummary = true
        options.useDayNight = true
        options.nightMode = .stardust
        service.updateOptions(options)
        let rainSummary = service.summary
        let rainValues = service.adjustments
        checks["weatherOptionsReuseReading"] = WeatherValidationURLProtocol.requests == count
            && modes.last == .rain && rainValues.wind == -1 && rainValues.windStrength == 0.5
            && abs((rainValues.intensity ?? 0) - 0.6) < 0.0001
        checks["summaryUsesActualWeather"] = rainSummary?.hasPrefix(korean ? "서울 · 비 · 12°C · " : "서울 · Rain · 12°C · ") == true
        service.updateOptions(.init())
        checks["disablingOptionsClearsSummaryAndValues"] = service.summary == nil && service.adjustments == .init()
        service.updateOptions(options)
        service.refresh()
        await waitForReply()
        checks["automaticRefreshIsThrottled"] = WeatherValidationURLProtocol.requests == count

        service.manuallySelected(.bubbles)
        let modeCount = modes.count
        service.refresh(force: true)
        await finishRequest()
        checks["networkResponsePreservesManualChoice"] = modes.count == modeCount && service.manualUntil != nil
        checks["manualChoiceSuspendsAdjustmentsOnly"] = service.adjustments == .init() && service.summary == rainSummary
        time = time.addingTimeInterval(1_800)
        service.configure(enabled: true, city: city, fallback: .autumn)
        checks["manualChoiceExpires"] = modes.last == .rain && service.manualUntil == nil
        checks["manualExpiryRestoresWeatherValues"] = service.adjustments == rainValues

        time = time.addingTimeInterval(1_801)
        service.configure(enabled: true, city: city, fallback: .autumn)
        checks["oldObservationFallsBack"] = modes.last == .autumn && service.status.contains(korean ? "1시간" : "an hour")
        checks["staleObservationClearsValuesAndTemperature"] = service.adjustments == .init()
            && service.summary?.contains(korean ? "날씨 정보 없음" : "Weather unavailable") == true
            && service.summary?.contains("12°C") == false

        let beforeDisable = WeatherValidationURLProtocol.requests
        service.configure(enabled: true, city: nextCity, fallback: .confetti)
        let pendingWeatherStarted = await requestStarted(after: beforeDisable)
        service.configure(enabled: false, city: nextCity, fallback: .confetti)
        let disabledCount = modes.count
        await waitForReply()
        checks["disableCancelsPendingWeather"] = pendingWeatherStarted && modes.count == disabledCount && service.lastUpdated == nil && !service.isFetching
        checks["disableClearsWeatherSummary"] = service.summary == nil && service.adjustments == .init()

        time = Date(timeIntervalSince1970: WeatherValidationURLProtocol.timestamp)
        let dryCity = WeatherCity(id: 3, name: "도시 C", latitude: 42, longitude: 127)
        service.configure(enabled: true, city: dryCity, fallback: .autumn)
        await finishRequest()
        checks["dryNightSummaryDiffersFromEffect"] = modes.last == .stardust && service.adjustments.intensity == nil
            && service.summary?.contains(korean ? "맑음" : "Clear") == true
        let beforeCityChange = WeatherValidationURLProtocol.requests
        service.configure(enabled: true, city: city, fallback: .autumn)
        checks["cityChangeClearsOldWeather"] = service.summary?.hasPrefix("서울 · ") == true && service.adjustments == .init()
        let oldCityStarted = await requestStarted(after: beforeCityChange)
        service.configure(enabled: true, city: nextCity, fallback: .autumn)
        await finishRequest()
        checks["oldCityResponseCannotOverrideNewCity"] = oldCityStarted && modes.last == .snow && service.lastUpdated == time

        service.search("서울")
        await finishRequest()
        checks["geocodingReturnsValidatedCity"] = service.searchResults.count == 1 && service.searchResults[0].isValid
        checks["geocodingMatchesAppLanguage"] = service.searchResults.first?.name == (korean ? "서울" : "Seoul")
        let beforeSearchDisable = WeatherValidationURLProtocol.requests
        service.search("서울")
        let pendingSearchStarted = await requestStarted(after: beforeSearchDisable)
        service.configure(enabled: false, city: nextCity, fallback: .autumn)
        await waitForReply()
        checks["disableCancelsSearch"] = pendingSearchStarted && service.searchResults.isEmpty && !service.isSearching

        WeatherValidationURLProtocol.failRequests()
        service.configure(enabled: true, city: city, fallback: .confetti)
        await finishRequest()
        checks["HTTPFailureUsesFallbackAndExplains"] = modes.last == .confetti && !service.isFetching
            && service.status.contains(korean ? "기본 효과" : "default effect")
            && service.status.hasPrefix(LiveWeatherError.invalidResponse.localizedDescription)

        func automaticRequests(after seconds: TimeInterval) async -> Int {
            let previous = WeatherValidationURLProtocol.requests
            time.addTimeInterval(seconds)
            service.refresh()
            service.refresh() // Simulate a wake notification alongside the timer.
            await finishRequest()
            return WeatherValidationURLProtocol.requests - previous
        }
        var retries: [Int] = []
        for delay: TimeInterval in [30, 60, 120, 240, 480, 900, 900] {
            retries.append(await automaticRequests(after: delay - 1))
            retries.append(await automaticRequests(after: 1))
        }
        checks["temporaryFailureRetriesAtIncreasingIntervals"] = retries == Array(repeating: [0, 1], count: 7).flatMap { $0 }
        let beforeRecovery = WeatherValidationURLProtocol.requests
        service.networkChanged(connected: true)
        checks["initialNetworkPathIsNotRecovery"] = !service.isFetching
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        await finishRequest()
        let afterRecovery = WeatherValidationURLProtocol.requests
        service.networkChanged(connected: true)
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        checks["reconnectionRetriesOnceDespiteFlapping"] = !service.isFetching && afterRecovery == beforeRecovery + 1
        time.addTimeInterval(31)
        service.refresh(force: true)
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        await finishRequest()
        checks["recoveryDuringFailingRequestRetriesOnce"] = WeatherValidationURLProtocol.requests == afterRecovery + 2

        WeatherValidationURLProtocol.reset()
        time = Date(timeIntervalSince1970: WeatherValidationURLProtocol.timestamp)
        service.refresh(force: true)
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        await finishRequest()
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        let healthy = !service.isFetching && modes.last == .rain && WeatherValidationURLProtocol.requests == 1
        let early = await automaticRequests(after: 899)
        WeatherValidationURLProtocol.failRequests()
        let due = await automaticRequests(after: 1)
        checks["successRestoresRegularInterval"] = healthy && early == 0 && due == 1
        checks["retryKeepsFreshObservation"] = modes.last == .rain && service.lastUpdated != nil
        checks["summaryLabelsCachedWeather"] = service.summary?.contains(korean ? "최근 정보" : "Last known") == true
            && service.adjustments == rainValues
        let firstRetry = await automaticRequests(after: 30)
        checks["successResetsBackoff"] = firstRetry == 1
        service.configure(enabled: false, city: nil, fallback: .snow)
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        checks["disableStopsRetries"] = await automaticRequests(after: 900) == 0

        WeatherValidationURLProtocol.failRequests(status: 429, retryAfter: "120")
        service.configure(enabled: true, city: city, fallback: .confetti)
        await finishRequest()
        service.networkChanged(connected: false)
        service.networkChanged(connected: true)
        service.refresh(force: true)
        let blocked = !service.isFetching
        service.configure(enabled: true, city: nextCity, fallback: .confetti)
        let changedCity = !service.isFetching
        service.configure(enabled: false, city: nil, fallback: .snow)
        service.configure(enabled: true, city: city, fallback: .confetti)
        checks["serverRetryAfterSurvivesReconfiguration"] = changedCity && !service.isFetching
        let quotaEarly = await automaticRequests(after: 119)
        let quotaDue = await automaticRequests(after: 1)
        checks["serverRetryAfterRespected"] = blocked && quotaEarly == 0 && quotaDue == 1

        let before = WeatherValidationURLProtocol.requests
        var appliedInValidation = false
        let offline = LiveWeatherService(networkEnabled: false, session: session, automaticallyPolls: false) { _ in appliedInValidation = true }
        offline.configure(enabled: true, city: city, fallback: .snow)
        offline.search("서울"); offline.refresh(force: true)
        await waitForReply()
        checks["validationMakesNoRequests"] = before == WeatherValidationURLProtocol.requests && !appliedInValidation
        service.configure(enabled: false, city: nil, fallback: .snow)

        let suite = "org.windowweather.weather-relaunch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func launch(_ preferences: Preferences) -> LiveWeatherService {
            let weather = LiveWeatherService(session: session, now: { time }, automaticallyPolls: false, defaults: defaults) {
                preferences.mode = $0
            }
            weather.configure(enabled: preferences.liveWeatherEnabled, city: preferences.weatherCity, fallback: .autumn)
            return weather
        }
        let initial = Preferences(defaults: defaults)
        initial.liveWeatherEnabled = true
        initial.weatherCity = city
        WeatherValidationURLProtocol.reset()
        time = Date(timeIntervalSince1970: WeatherValidationURLProtocol.timestamp)
        initial.mode = .stardust
        var instance: LiveWeatherService? = launch(initial)
        let held = initial.mode == .stardust && instance?.status.contains(korean ? "이전 효과" : "last effect") == true
        await finishRequest(instance)
        checks["relaunchHoldsLastEffectUntilWeatherArrives"] = held && initial.mode == .rain
        WeatherValidationURLProtocol.failRequests()
        instance = launch(initial)
        let heldBeforeFailure = initial.mode == .rain
        await finishRequest(instance)
        checks["relaunchFallsBackOnlyAfterFailure"] = heldBeforeFailure && initial.mode == .autumn
        initial.mode = .bubbles
        instance?.manuallySelected(.bubbles)
        let originalEnd = instance?.manualUntil
        instance = nil
        time = time.addingTimeInterval(600)
        let restored = Preferences(defaults: defaults)
        instance = launch(restored)
        checks["manualModeAndOriginalDeadlineSurviveRelaunch"] = originalEnd != nil
            && instance?.manualUntil == originalEnd && restored.mode == .bubbles
        instance = nil
        time = time.addingTimeInterval(LiveWeatherPolicy.manualOverrideDuration)
        instance = launch(restored)
        checks["expiredOverrideIsDiscardedOnRelaunch"] = instance?.manualUntil == nil && restored.mode == .autumn
            && defaults.object(forKey: "manualWeatherOverride") == nil
        restored.mode = .bubbles
        instance?.manuallySelected(.bubbles)
        instance?.resumeAutomatic()
        instance = nil
        instance = launch(restored)
        checks["automaticResumeSurvivesRelaunch"] = instance?.manualUntil == nil && restored.mode == .autumn
        instance?.manuallySelected(.bubbles)
        instance?.configure(enabled: true, city: nextCity, fallback: .autumn)
        checks["cityChangeClearsSavedOverride"] = instance?.manualUntil == nil && defaults.object(forKey: "manualWeatherOverride") == nil
        instance?.manuallySelected(.bubbles)
        instance?.configure(enabled: false, city: nextCity, fallback: .autumn)
        checks["disablingClearsSavedOverride"] = instance?.manualUntil == nil && defaults.object(forKey: "manualWeatherOverride") == nil

        // A restored override must expire independently of the next weather request.
        let clock = Date()
        var clockOffset = 0.0
        let clockService = LiveWeatherService(session: session, now: { Date().addingTimeInterval(clockOffset) },
                                              defaults: defaults) { restored.mode = $0 }
        defaults.set(["cityID": city.id, "until": clock.addingTimeInterval(0.2)], forKey: "manualWeatherOverride")
        restored.mode = .bubbles
        clockService.configure(enabled: true, city: city, fallback: .autumn)
        let initiallyManual = clockService.manualUntil != nil && restored.mode == .bubbles
        for _ in 0..<100 where clockService.manualUntil != nil { try? await Task.sleep(nanoseconds: 20_000_000) }
        checks["restoredOverrideEndsWithoutWaitingForPoll"] = initiallyManual && clockService.manualUntil == nil
            && restored.mode == .autumn && defaults.object(forKey: "manualWeatherOverride") == nil
        restored.mode = .bubbles
        clockService.manuallySelected(.bubbles)
        clockOffset = LiveWeatherPolicy.manualOverrideDuration + 1
        NotificationCenter.default.post(name: .NSSystemClockDidChange, object: nil)
        for _ in 0..<100 where clockService.manualUntil != nil { try? await Task.sleep(nanoseconds: 20_000_000) }
        checks["clockChangeResumesExpiredOverride"] = clockService.manualUntil == nil && restored.mode == .autumn
        clockService.configure(enabled: false, city: nil, fallback: .autumn)

        WeatherValidationURLProtocol.reset()
        time = Date(timeIntervalSince1970: WeatherValidationURLProtocol.timestamp)
        let user = Preferences(defaults: defaults)
        user.liveWeatherEnabled = false
        user.weatherCity = city
        user.mode = .fireflies
        user.intensity = 0.84
        user.wind = 1
        user.windStrength = 0.33
        user.accumulation = false
        user.showSnowman = false
        user.movementReactionEnabled = false
        user.snowmanAppearance.hat = .red
        user.saveScene(named: "  Summer  ")
        user.saveScene(named: "summer")
        user.saveScene(named: " ")
        if let preset = user.presets.first {
            checks["sceneNamesAreUniqueAndTrimmed"] = preset.name == "Summer" && user.presets.count == 1
            user.saveScene(named: "Night", editing: preset.id)
            user.intensity = 0.45
            user.accumulation = true
            user.showSnowman = true
            user.snowmanAppearance.hat = .navy
            user.setDisplayScale(0.5, for: "main")
            user.excludedApplications = ["test.editor": "Editor"]
            user.weatherOptions = options
            user.liveWeatherEnabled = true
            func router(_ prefs: Preferences) -> WeatherActions {
                let live = LiveWeatherService(session: session, now: { time }, automaticallyPolls: false, defaults: defaults) {
                    prefs.mode = $0
                }
                let actions = WeatherActions(preferences: prefs, weather: live, systemActivities: false)
                actions.start()
                return actions
            }
            let controls = router(user)
            await finishRequest(controls.weather)
            checks["automaticValuesDoNotOverwriteManual"] = user.scene.mode == .rain && user.intensity == 0.45
                && abs(user.displayIntensity(for: "main") - 0.3) < 0.0001 && user.scene.effectiveWind == -0.5
            controls.apply(preset)
            checks["temporarySceneHasAllSettings"] = user.scene == preset.scene && user.intensity == 0.45
                && user.weatherCity == city && user.displayScales["main"] == 0.5 && user.excludedApplications.count == 1
                && controls.weather.manualUntil == time.addingTimeInterval(1800)
            await controls.stop()
            let relaunched = Preferences(defaults: defaults)
            let resumed = router(relaunched)
            await finishRequest(resumed.weather)
            checks["sceneSurvivesRelaunch"] = relaunched.scene == preset.scene && relaunched.presets.first?.name == "Night"
                && relaunched.weatherOptions == options && resumed.weather.manualUntil == time.addingTimeInterval(1800)
            relaunched.scene.intensity = 0.81
            time.addTimeInterval(1801)
            resumed.weather.updateOptions(.init())
            checks["expiredSceneRestoresUnderlyingPreferences"] = relaunched.temporaryScene == nil && relaunched.mode == .rain
                && relaunched.scene.intensity == 0.45 && relaunched.scene.accumulation && relaunched.scene.showSnowman
                && relaunched.scene.snowmanAppearance.hat == .navy && relaunched.presets.first?.scene == preset.scene
            resumed.apply(preset)
            relaunched.weatherCity = nextCity
            checks["cityChangeCancelsScene"] = relaunched.temporaryScene == nil && resumed.weather.manualUntil == nil
            let previous = relaunched.scene
            resumed.apply(preset)
            checks["temporaryModeMatchesSystemControls"] = resumed.status.mode == preset.scene.mode.choice
            relaunched.liveWeatherEnabled = false
            checks["disableCancelsTemporaryScene"] = relaunched.temporaryScene == nil && relaunched.scene == previous
                && Preferences(defaults: defaults).scene == previous
            resumed.apply(preset)
            relaunched.presets.removeAll()
            let saved = Preferences(defaults: defaults)
            checks["offlineSceneAndDeletionPersist"] = saved.scene == preset.scene && saved.presets.isEmpty
            await resumed.stop()
        } else { checks["canSaveScene"] = false }

        let report: [String: Any] = ["checks": checks, "passed": checks.values.allSatisfy { $0 },
                                   "appLanguage": korean ? "ko" : "en",
                                   "network": "Session-scoped URLProtocol fixtures only; no live API requests."]
        do {
            let destination = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: destination)
        } catch {
            fputs("Weather service validation report failed: \(error)\n", stderr)
        }
    }
}
