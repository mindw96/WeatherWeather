#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Combine
import Network
import WeatherCore

@MainActor
final class LiveWeatherService: ObservableObject {
    @Published private(set) var status = String(localized: "Live Weather is off.", table: "LiveWeather")
    @Published private(set) var isFetching = false
    @Published private(set) var isSearching = false
    @Published private(set) var searchResults: [WeatherCity] = []
    @Published private(set) var searchError: String?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var manualUntil: Date?
    @Published private(set) var adjustments = LiveWeatherAdjustments()
    @Published private(set) var summary: String?

    private let networkEnabled: Bool
    private let session: URLSession
    private let defaults: UserDefaults?
    private let now: () -> Date
    private let automaticallyPolls: Bool
    private let onMode: (WeatherMode) -> Void
    private var enabled = false
    private var city: WeatherCity?
    private var fallback: WeatherMode = .snow
    private var options = LiveWeatherOptions()
    private var snapshot: LiveWeatherSnapshot?
    private var lastError: String?
    private var lastCompletion: Date?
    private var retryInterval: TimeInterval = 0
    private var retryAfter: Date?
    private var pathMonitor: NWPathMonitor?
    private var wasConnected: Bool?
    private var recoveredDuringRequest = false
    private var lastRecovery: Date?
    private var holdingRestoredMode = false
    private var lastAppliedMode: WeatherMode?
    private var generation = 0
    private var searchGeneration = 0
    private var weatherTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var timer: Timer?
    private var manualTimer: Timer?
    private var clockObserver: AnyCancellable?

    init(networkEnabled: Bool = true, session: URLSession? = nil,
         now: @escaping () -> Date = Date.init, automaticallyPolls: Bool = true,
         defaults: UserDefaults? = nil,
         onMode: @escaping (WeatherMode) -> Void) {
        self.networkEnabled = networkEnabled
        self.defaults = defaults
        if let session { self.session = session }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 15
            configuration.timeoutIntervalForResource = 20
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.httpCookieStorage = nil
            self.session = URLSession(configuration: configuration)
        }
        self.now = now
        self.automaticallyPolls = automaticallyPolls
        self.onMode = onMode
#if os(macOS)
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
#else
        let wake = NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))
#endif
        clockObserver = wake
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.tick(); self?.scheduleManualEnd() }
            }
    }

    func updateOptions(_ options: LiveWeatherOptions) {
        guard self.options != options else { return }
        self.options = options
        evaluate()
    }

    func configure(enabled: Bool, city: WeatherCity?, fallback: WeatherMode) {
        let validCity = city.flatMap { $0.isValid ? $0 : nil }
        let firstConfiguration = generation == 0
        let changed = firstConfiguration || self.enabled != enabled || self.city != validCity
        self.fallback = fallback
        guard changed else { evaluate(); return }
        generation += 1
        searchGeneration += 1
        weatherTask?.cancel(); weatherTask = nil
        searchTask?.cancel(); searchTask = nil
        timer?.invalidate(); timer = nil
        pathMonitor?.cancel(); pathMonitor = nil
        wasConnected = nil; lastRecovery = nil; recoveredDuringRequest = false
        self.enabled = enabled
        self.city = validCity
        snapshot = nil; lastUpdated = nil; lastCompletion = nil; lastError = nil
        // A server's Retry-After still applies to the same endpoint after a city change.
        retryInterval = 0
        searchResults = []; searchError = nil
        lastAppliedMode = nil
        let saved = defaults?.dictionary(forKey: "manualWeatherOverride")
        // Only the first configuration comes from the saved city. Expired overrides must fall back.
        holdingRestoredMode = firstConfiguration && enabled && validCity != nil && saved == nil
            && WeatherMode(rawValue: defaults?.string(forKey: "mode") ?? "") != nil
        if firstConfiguration, enabled, let validCity, saved?["cityID"] as? Int == validCity.id,
           let end = saved?["until"] as? Date, end > now() {
            // Preferences already restored the manually selected effect.
            manualUntil = end
            scheduleManualEnd()
        } else {
            clearManualOverride()
        }
        isFetching = false; isSearching = false
        evaluate()
        guard enabled, validCity != nil, networkEnabled else { return }
        if automaticallyPolls {
            let monitor = NWPathMonitor()
            let token = generation
            monitor.pathUpdateHandler = { [weak self] path in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.networkChanged(connected: path.status == .satisfied)
                }
            }
            monitor.start(queue: .main)
            pathMonitor = monitor
        }
        refresh()
        scheduleNextCheck()
    }

    func networkChanged(connected: Bool) {
        defer { wasConnected = connected }
        guard connected else { recoveredDuringRequest = false; return }
        guard wasConnected == false else { return }
        if weatherTask != nil {
            recoveredDuringRequest = true
        } else {
            retryAfterRecovery()
        }
    }

    private func retryAfterRecovery() {
        guard retryInterval > 0 else { return }
        let time = now()
        if let lastRecovery, time >= lastRecovery,
           time.timeIntervalSince(lastRecovery) < LiveWeatherPolicy.firstRetryInterval { return }
        lastRecovery = time
        refresh(force: true)
    }

    /// Call after applying a choice from the weather buttons or menu.
    func manuallySelected(_ mode: WeatherMode) {
        guard enabled, let city else { return }
        holdingRestoredMode = false
        let end = now().addingTimeInterval(LiveWeatherPolicy.manualOverrideDuration)
        manualUntil = end
        defaults?.set(["cityID": city.id, "until": end], forKey: "manualWeatherOverride")
        scheduleManualEnd()
        lastAppliedMode = mode
        evaluate()
    }

    func resumeAutomatic() {
        clearManualOverride()
        evaluate()
        refresh(force: true)
    }

    private func clearManualOverride() {
        manualTimer?.invalidate()
        manualTimer = nil
        lastAppliedMode = nil
        manualUntil = nil
        defaults?.removeObject(forKey: "manualWeatherOverride")
    }

    private func scheduleManualEnd() {
        manualTimer?.invalidate()
        guard automaticallyPolls, let end = manualUntil else { return }
        let timer = Timer(timeInterval: max(0, end.timeIntervalSince(now())), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.evaluate(); self?.scheduleManualEnd() }
        }
        RunLoop.main.add(timer, forMode: .common)
        manualTimer = timer
    }

    func refresh(force: Bool = false) {
        guard enabled, networkEnabled, let city, city.isValid, weatherTask == nil else { return }
        let time = now()
        if let retryAfter, time < retryAfter { return }
        if !force, let lastCompletion, time >= lastCompletion,
           time.timeIntervalSince(lastCompletion) < refreshDelay { return }
        timer?.invalidate(); timer = nil
        isFetching = true
        let token = generation
        let url = Self.weatherURL(for: city)
        weatherTask = Task { [weak self, session] in
            do {
                let data = try await Self.fetch(url, session: session)
                try Task.checkCancellation()
                guard let self, self.generation == token, self.enabled, self.city == city else { return }
                let observation = try LiveWeatherSnapshot.decode(data, for: city, now: self.now())
                self.snapshot = observation
                self.lastUpdated = observation.observedAt
                self.lastError = nil
                self.retryInterval = 0
                self.retryAfter = nil
                self.lastRecovery = nil
            } catch {
                guard !Task.isCancelled, let self, self.generation == token, self.enabled else { return }
                let http = (error as? HTTPFailure)?.response
                self.retryAfter = http.flatMap { Self.retryDate(for: $0, now: self.now()) }
                let temporary = error is URLError || http?.statusCode == 408 || (http?.statusCode ?? 0) >= 500
                    || (http?.statusCode == 429 && self.retryAfter != nil)
                self.retryInterval = temporary ? LiveWeatherPolicy.retryInterval(after: self.retryInterval) : 0
                self.lastError = http != nil ? LiveWeatherError.invalidResponse.localizedDescription
                    : (error as? LiveWeatherError)?.errorDescription
                        ?? String(localized: "Couldn’t reach the weather service.", table: "LiveWeather")
            }
            guard let self else { return }
            self.lastCompletion = self.now()
            self.holdingRestoredMode = false
            self.isFetching = false
            self.weatherTask = nil
            self.evaluate()
            if self.recoveredDuringRequest {
                self.recoveredDuringRequest = false
                self.retryAfterRecovery()
            }
            self.scheduleNextCheck()
        }
    }

    private var refreshDelay: TimeInterval {
        retryInterval > 0 ? retryInterval : LiveWeatherPolicy.refreshInterval
    }

    func search(_ query: String) {
        searchGeneration += 1
        searchTask?.cancel(); searchTask = nil
        isSearching = false; searchResults = []; searchError = nil
        guard enabled, networkEnabled else { return }
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...80).contains(query.count) else {
            searchError = String(localized: "Enter a city name with 2 to 80 characters.", table: "LiveWeather")
            return
        }
        let token = generation, searchToken = searchGeneration
        // Match the app language even when the user has a different system language.
        let language = Bundle.main.preferredLocalizations.first == "ko" ? "ko" : "en"
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [URLQueryItem(name: "name", value: query),
                                 URLQueryItem(name: "count", value: "8"),
                                 URLQueryItem(name: "language", value: language),
                                 URLQueryItem(name: "format", value: "json")]
        let url = components.url!
        isSearching = true
        searchTask = Task { [weak self, session] in
            do {
                let data = try await Self.fetch(url, session: session)
                try Task.checkCancellation()
                struct Response: Decodable { let results: [WeatherCity]? }
                let decoded = try JSONDecoder().decode(Response.self, from: data).results ?? []
                guard let self, self.enabled, self.generation == token, self.searchGeneration == searchToken else { return }
                var seen = Set<Int>()
                self.searchResults = Array(decoded.filter { $0.isValid && seen.insert($0.id).inserted }.prefix(8))
                self.searchError = self.searchResults.isEmpty
                    ? String(localized: "No cities found. Try another spelling.", table: "LiveWeather") : nil
                self.isSearching = false
                self.searchTask = nil
            } catch {
                guard !Task.isCancelled, let self, self.enabled,
                      self.generation == token, self.searchGeneration == searchToken else { return }
                self.searchError = String(localized: "City search failed. Try again in a moment.", table: "LiveWeather")
                self.isSearching = false
                self.searchTask = nil
            }
        }
    }

    func cancelSearch() {
        searchGeneration += 1
        searchTask?.cancel(); searchTask = nil
        isSearching = false; searchResults = []; searchError = nil
    }

    private func tick() {
        evaluate()
        refresh()
        scheduleNextCheck()
    }

    private func scheduleNextCheck() {
        guard automaticallyPolls, enabled, city != nil, weatherTask == nil,
              var next = lastCompletion?.addingTimeInterval(refreshDelay) ?? retryAfter else { return }
        // Recheck at the actual retry deadline, or earlier if cached weather is about to expire.
        if let retryAfter { next = max(next, retryAfter) }
        let time = now()
        if let snapshot, snapshot.isFresh(at: time) {
            next = min(next, snapshot.observedAt.addingTimeInterval(LiveWeatherPolicy.maximumAge + 1))
        }
        timer?.invalidate()
        let token = generation
        let timer = Timer(timeInterval: max(0, next.timeIntervalSince(time)), repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                self.tick()
            }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func menuSummary(_ current: LiveWeatherSnapshot?) -> String? {
        guard options.showSummary, enabled, networkEnabled, let city else { return nil }
        var parts = [city.name]
        if let current {
            parts.append(current.conditionDescription)
            if let value = current.temperature { parts.append("\(Int(value.rounded()))°C") }
            if lastError != nil { parts.append(String(localized: "Last known", table: "LiveWeather")) }
            parts.append(current.observedAt.formatted(date: .omitted, time: .shortened))
        } else {
            parts.append(lastError == nil && snapshot == nil
                         ? String(localized: "Checking weather…", table: "LiveWeather")
                         : String(localized: "Weather unavailable", table: "LiveWeather"))
        }
        return parts.joined(separator: " · ")
    }

    private func evaluate() {
        let time = now()
        if let until = manualUntil, until <= time { clearManualOverride() }
        let current = snapshot.flatMap { $0.isFresh(at: time) ? $0 : nil }
        let values = manualUntil == nil ? current?.adjustments(for: options) ?? .init() : LiveWeatherAdjustments()
        if adjustments != values { adjustments = values }
        let line = menuSummary(current)
        if summary != line { summary = line }
        guard enabled else {
            status = String(localized: "Live Weather is off.", table: "LiveWeather")
            return
        }
        guard city != nil else {
            status = String(localized: "Choose a city for Live Weather.", table: "LiveWeather")
            return
        }
        guard networkEnabled else {
            status = String(localized: "Weather requests are disabled during testing.", table: "LiveWeather")
            return
        }
        if holdingRestoredMode {
            status = String(localized: "Checking the weather. Keeping your last effect for now.", table: "LiveWeather")
            return
        }
        if let mode = LiveWeatherPolicy.mode(snapshot: current, fallback: fallback, now: time, manualUntil: manualUntil,
                                             options: options),
           mode != lastAppliedMode {
            lastAppliedMode = mode
            onMode(mode)
        }
        if manualUntil != nil {
            status = String(localized: "Your chosen effect stays on for 30 minutes.", table: "LiveWeather")
        } else if let current {
            status = lastError == nil
                ? String(localized: "\(current.conditionDescription) · Live Weather is on.", table: "LiveWeather")
                : String(localized: "Connection delayed. Using the last known weather.", table: "LiveWeather")
        } else if let lastError {
            status = String(localized: "\(lastError) Using the default effect.", table: "LiveWeather")
        } else if snapshot != nil {
            status = String(localized: "Weather data is over an hour old. Using the default effect.", table: "LiveWeather")
        } else {
            status = String(localized: "Using the default effect until weather data arrives.", table: "LiveWeather")
        }
    }

    private static func weatherURL(for city: WeatherCity) -> URL {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [URLQueryItem(name: "latitude", value: String(city.latitude)),
                                 URLQueryItem(name: "longitude", value: String(city.longitude)),
                                 URLQueryItem(name: "current", value: "weather_code,rain,showers,snowfall,is_day,temperature_2m,wind_speed_10m,wind_direction_10m"),
                                 URLQueryItem(name: "wind_speed_unit", value: "ms"),
                                 URLQueryItem(name: "timeformat", value: "unixtime"),
                                 URLQueryItem(name: "timezone", value: "auto"),
                                 URLQueryItem(name: "forecast_days", value: "1")]
        return components.url!
    }

    private struct HTTPFailure: Error {
        let response: HTTPURLResponse
    }

    private static func retryDate(for response: HTTPURLResponse, now: Date) -> Date? {
        guard response.statusCode == 429 || response.statusCode == 503,
              let value = response.value(forHTTPHeaderField: "Retry-After") else { return nil }
        if let seconds = Int(value), seconds >= 0 {
            return now.addingTimeInterval(TimeInterval(seconds))
        }
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        return date.date(from: value)
    }

    private static func fetch(_ url: URL, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse,
              http.url?.scheme == "https", http.url?.host == url.host,
              data.count <= 512_000 else { throw LiveWeatherError.invalidResponse }
        guard http.statusCode == 200 else { throw HTTPFailure(response: http) }
        return data
    }

    deinit {
        pathMonitor?.cancel()
        timer?.invalidate()
        manualTimer?.invalidate()
        weatherTask?.cancel()
        searchTask?.cancel()
    }
}
