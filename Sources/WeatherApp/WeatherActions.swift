import Combine
import Foundation
import WeatherCore

/// Routes app controls, Shortcuts and paired devices through the same state transitions.
@MainActor
final class WeatherActions {
    let preferences: Preferences
    let weather: LiveWeatherService
    private let activities: WeatherActivityController?
    private var subscriptions = Set<AnyCancellable>()
    var statusChanged: ((WeatherStatus) -> Void)?

    init(preferences: Preferences, weather: LiveWeatherService, systemActivities: Bool = true) {
        activities = systemActivities ? WeatherActivityController() : nil
        self.preferences = preferences
        self.weather = weather
    }

    var status: WeatherStatus {
        WeatherStatus(mode: preferences.mode.choice, paused: preferences.paused, pauseUntil: preferences.pauseUntil,
                      manualUntil: weather.manualUntil,
                      automatic: preferences.liveWeatherEnabled && preferences.weatherCity?.isValid == true)
    }

    var countdown: WeatherCountdown? {
        WeatherCountdown(paused: preferences.paused, pauseUntil: preferences.pauseUntil,
                         manualUntil: weather.manualUntil, mode: preferences.mode, now: Date())
    }

    func start() {
        guard subscriptions.isEmpty else { return }
        preferences.$weatherOptions.sink { [weak self] in self?.weather.updateOptions($0) }
            .store(in: &subscriptions)
        Publishers.CombineLatest3(preferences.$liveWeatherEnabled, preferences.$weatherCity, preferences.$fairWeatherMode)
            .sink { [weak self] enabled, city, fallback in
                self?.weather.configure(enabled: enabled, city: city, fallback: fallback)
            }.store(in: &subscriptions)
        weather.$adjustments.sink { [weak self] in self?.preferences.adjustments = $0 }.store(in: &subscriptions)
        weather.$manualUntil.sink { [weak self] deadline in
            if deadline == nil, self?.preferences.temporaryScene != nil { self?.preferences.temporaryScene = nil }
        }.store(in: &subscriptions)
        // @Published emits before didSet. Coalesce the mode, pause and override writes in this run loop.
        let effects = Publishers.CombineLatest4(preferences.$mode, preferences.$paused,
                                               preferences.$pauseUntil, weather.$manualUntil)
        effects.combineLatest(preferences.$showsLiveActivity, preferences.$liveWeatherEnabled, preferences.$weatherCity)
            .debounce(for: .milliseconds(35), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.synchronize() }
            .store(in: &subscriptions)
    }

    func synchronize() {
        activities?.reconcile(preferences.showsLiveActivity ? countdown : nil)
        statusChanged?(status)
    }

    func apply(_ preset: ScenePreset) {
        guard preset.scene.valid else { return }
        if status.automatic {
            preferences.temporaryScene = preset.scene
            preferences.mode = preset.scene.mode
            weather.manuallySelected(preset.scene.mode)
        } else {
            preferences.scene = preset.scene
        }
        synchronize()
    }

    @discardableResult
    func perform(_ command: WeatherCommand) throws -> WeatherStatus {
        switch command {
        case .choose(let choice):
            guard let mode = WeatherMode(rawValue: choice.rawValue) else { throw WeatherCommandError.unavailable }
            preferences.temporaryScene = nil
            preferences.mode = mode
            weather.manuallySelected(mode)
        case .hide:
            preferences.pause(for: 30 * 60)
        case .show:
            if preferences.paused { preferences.paused = false }
        case .automatic:
            guard status.automatic else { throw WeatherCommandError.automaticUnavailable }
            if weather.manualUntil != nil { weather.resumeAutomatic() }
        case .status:
            return status
        }
        synchronize()
        return status
    }

    func flush() async { await activities?.flush() }

    func stop() async {
        subscriptions.removeAll()
        activities?.reconcile(nil)
        await activities?.flush()
    }
}
