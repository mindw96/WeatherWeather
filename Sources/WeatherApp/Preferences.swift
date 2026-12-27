#if os(macOS)
import AppKit
#else
import UIKit
#endif
import Combine
import WeatherCore

final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    @Published var editingSnowmanDisplayID: String?
    @Published var showsLiveActivity: Bool {
        didSet { defaults.set(showsLiveActivity, forKey: "showsLiveActivity") }
    }
    @Published private(set) var snowmanPositions: [String: SnowmanPosition]
    @Published var mode: WeatherMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    @Published var intensity: Double { didSet { defaults.set(intensity, forKey: "intensity") } }
    @Published var wind: Double { didSet { saveWind() } }
    @Published var windStrength: Double { didSet { saveWind() } }
    var effectiveWind: Double { wind * windStrength }
    @Published var movementReactionEnabled: Bool { didSet { defaults.set(movementReactionEnabled, forKey: "movementReactionEnabled") } }
    @Published var excludedApplications: [String: String] { didSet { defaults.set(excludedApplications, forKey: "excludedApplications") } }
    @Published var snowmanAppearance: SnowmanAppearance {
        didSet { if let data = try? JSONEncoder().encode(snowmanAppearance) { defaults.set(data, forKey: "snowmanAppearance") } }
    }
#if os(macOS)
    @Published var effectContrast: EffectContrast { didSet { defaults.set(effectContrast.rawValue, forKey: "effectContrast") } }
    @Published var batteryBehavior: BatteryBehavior { didSet { defaults.set(batteryBehavior.rawValue, forKey: "batteryBehavior") } }
    @Published var onBattery = false
    var activeBatteryBehavior: BatteryBehavior { onBattery ? batteryBehavior : .unchanged }
    @Published private(set) var displayScales: [String: Double] {
        didSet { defaults.set(displayScales, forKey: "displayScales") }
    }
    @Published var hiddenSnowmanIDs: Set<String> {
        didSet { defaults.set(hiddenSnowmanIDs.sorted(), forKey: "hiddenSnowmanIDs") }
    }
    @Published var hideDockIcon: Bool { didSet { defaults.set(hideDockIcon, forKey: "hideDockIcon") } }
    @Published var shortcutBindings: [String: ShortcutBinding] {
        didSet { if let data = try? JSONEncoder().encode(shortcutBindings) { defaults.set(data, forKey: "shortcutBindings") } }
    }
    @Published var globalShortcutEnabled: Bool { didSet { defaults.set(globalShortcutEnabled, forKey: "globalShortcutEnabled") } }
    @Published var globalShortcut: GlobalShortcut { didSet { defaults.set(globalShortcut.rawValue, forKey: "globalShortcut") } }
    @Published var showSettingsOnLaunch: Bool { didSet { defaults.set(showSettingsOnLaunch, forKey: "showSettingsOnLaunch") } }
#endif
    @Published var presets: [ScenePreset] {
        didSet { if let data = try? JSONEncoder().encode(presets) { defaults.set(data, forKey: "scenes") } }
    }
    @Published var temporaryScene: WeatherScene? {
        didSet {
            if let temporaryScene, let data = try? JSONEncoder().encode(temporaryScene) {
                defaults.set(data, forKey: "temporaryScene")
            } else { defaults.removeObject(forKey: "temporaryScene") }
        }
    }
    @Published var adjustments = LiveWeatherAdjustments()
    @Published var weatherOptions: LiveWeatherOptions {
        didSet { if let data = try? JSONEncoder().encode(weatherOptions) { defaults.set(data, forKey: "weatherOptions") } }
    }
    @Published var liveWeatherEnabled: Bool { didSet { defaults.set(liveWeatherEnabled, forKey: "liveWeatherEnabled") } }
    @Published var weatherCity: WeatherCity? {
        didSet {
            if let weatherCity, let data = try? JSONEncoder().encode(weatherCity) { defaults.set(data, forKey: "weatherCity") }
            else { defaults.removeObject(forKey: "weatherCity") }
        }
    }
    @Published var fairWeatherMode: WeatherMode { didSet { defaults.set(fairWeatherMode.rawValue, forKey: "fairWeatherMode") } }
    @Published var accumulation: Bool { didSet { defaults.set(accumulation, forKey: "accumulation") } }
    @Published var accumulateOnFullScreen: Bool { didSet { defaults.set(accumulateOnFullScreen, forKey: "accumulateOnFullScreen") } }
    @Published var showEffectsOnFocusedWindow: Bool { didSet { defaults.set(showEffectsOnFocusedWindow, forKey: "showEffectsOnFocusedWindow") } }
    @Published var showSnowman: Bool { didSet { defaults.set(showSnowman, forKey: "showSnowman") } }
    @Published var disabledDisplayIDs: Set<String> {
        didSet { defaults.set(disabledDisplayIDs.sorted(), forKey: "disabledDisplayIDs") }
    }
    @Published var paused = false {
        didSet {
            if !paused {
                pauseTimer?.invalidate()
                pauseTimer = nil
                pauseUntil = nil
                defaults.removeObject(forKey: "pauseIndefinitely")
            }
        }
    }
    @Published private(set) var pauseUntil: Date? {
        didSet { defaults.set(pauseUntil, forKey: "pauseUntil") }
    }
    private var pauseTimer: Timer?
    private var clockObserver: AnyCancellable?
    @Published var detectedWindows = 0
    @Published var clearVersion = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showsLiveActivity = defaults.bool(forKey: "showsLiveActivity")
        snowmanPositions = defaults.data(forKey: "snowmanPositions")
            .flatMap { try? JSONDecoder().decode([String: SnowmanPosition].self, from: $0) } ?? [:]
        mode = WeatherMode(rawValue: defaults.string(forKey: "mode") ?? "snow") ?? .snow
        intensity = defaults.object(forKey: "intensity") == nil ? 0.55 : min(1, max(0, defaults.double(forKey: "intensity")))
        let oldWind = Self.finite(defaults.object(forKey: "wind") as? Double ?? 0.12, range: -1...1, fallback: 0.12)
        let direction = Self.finite(defaults.object(forKey: "windDirection") as? Double ?? oldWind,
                                    range: -1...1, fallback: oldWind)
        wind = direction == 0 ? 0 : (direction < 0 ? -1 : 1)
        windStrength = Self.finite(defaults.object(forKey: "windStrength") as? Double ?? abs(oldWind), range: 0...1, fallback: 0.12)
        movementReactionEnabled = defaults.object(forKey: "movementReactionEnabled") as? Bool ?? true
        excludedApplications = defaults.dictionary(forKey: "excludedApplications") as? [String: String] ?? [:]
        snowmanAppearance = defaults.data(forKey: "snowmanAppearance").flatMap { try? JSONDecoder().decode(SnowmanAppearance.self, from: $0) } ?? .init()
#if os(macOS)
        effectContrast = EffectContrast(rawValue: defaults.string(forKey: "effectContrast") ?? "") ?? .standard
        batteryBehavior = BatteryBehavior(rawValue: defaults.string(forKey: "batteryBehavior") ?? "") ?? .unchanged
        displayScales = (defaults.dictionary(forKey: "displayScales") as? [String: Double] ?? [:])
            .mapValues { Self.finite($0, range: 0...1, fallback: 1) }
        hiddenSnowmanIDs = Set(defaults.stringArray(forKey: "hiddenSnowmanIDs") ?? [])
        hideDockIcon = defaults.bool(forKey: "hideDockIcon")
        shortcutBindings = defaults.data(forKey: "shortcutBindings").flatMap {
            try? JSONDecoder().decode([String: ShortcutBinding].self, from: $0)
        }?.filter { ShortcutAction(rawValue: $0.key) != nil && $0.value.valid } ?? [:]
        globalShortcutEnabled = defaults.bool(forKey: "globalShortcutEnabled")
        globalShortcut = GlobalShortcut(rawValue: defaults.string(forKey: "globalShortcut") ?? "") ?? .p
        showSettingsOnLaunch = defaults.object(forKey: "showSettingsOnLaunch") as? Bool ?? true
#endif
        weatherOptions = defaults.data(forKey: "weatherOptions").flatMap {
            try? JSONDecoder().decode(LiveWeatherOptions.self, from: $0)
        } ?? .init()
        presets = defaults.data(forKey: "scenes").flatMap {
            try? JSONDecoder().decode([ScenePreset].self, from: $0)
        }?.filter { $0.scene.valid && !$0.name.isEmpty && $0.name.count <= 48 } ?? []
        temporaryScene = defaults.data(forKey: "temporaryScene").flatMap {
            try? JSONDecoder().decode(WeatherScene.self, from: $0)
        }.flatMap { $0.valid ? $0 : nil }
        liveWeatherEnabled = defaults.bool(forKey: "liveWeatherEnabled")
        weatherCity = defaults.data(forKey: "weatherCity").flatMap { try? JSONDecoder().decode(WeatherCity.self, from: $0) }
            .flatMap { $0.isValid ? $0 : nil }
        fairWeatherMode = WeatherMode(rawValue: defaults.string(forKey: "fairWeatherMode") ?? "") ?? .snow
        accumulation = defaults.object(forKey: "accumulation") == nil ? true : defaults.bool(forKey: "accumulation")
        accumulateOnFullScreen = defaults.bool(forKey: "accumulateOnFullScreen")
        showEffectsOnFocusedWindow = defaults.object(forKey: "showEffectsOnFocusedWindow") == nil ? true : defaults.bool(forKey: "showEffectsOnFocusedWindow")
        showSnowman = defaults.object(forKey: "showSnowman") == nil ? true : defaults.bool(forKey: "showSnowman")
        disabledDisplayIDs = Set(defaults.stringArray(forKey: "disabledDisplayIDs") ?? [])
#if os(macOS)
        let wake = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
#else
        let wake = NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))
#endif
        clockObserver = wake
            .merge(with: NotificationCenter.default.publisher(for: .NSSystemClockDidChange))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.schedulePauseEnd() }
        if let end = defaults.object(forKey: "pauseUntil") as? Date, end.timeIntervalSinceNow > 0 {
            pauseUntil = end
            paused = true
            schedulePauseEnd()
        } else {
            defaults.removeObject(forKey: "pauseUntil")
            paused = defaults.bool(forKey: "pauseIndefinitely")
        }
    }

    private static func finite(_ value: Double, range: ClosedRange<Double>, fallback: Double) -> Double {
        value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : fallback
    }

    private func saveWind() {
        defaults.set(wind, forKey: "windDirection")
        defaults.set(windStrength, forKey: "windStrength")
        defaults.set(effectiveWind, forKey: "wind") // Preserve the effective setting if an older app is reopened.
    }

    func pause(for seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0 else { return }
        pause(until: Date().addingTimeInterval(seconds))
    }

    func pause(_ length: PauseLength) {
        pause(until: length.deadline(from: Date()))
    }

    private func pause(until deadline: Date?) {
        pauseTimer?.invalidate()
        defaults.set(deadline == nil, forKey: "pauseIndefinitely")
        pauseUntil = deadline
        paused = true
        schedulePauseEnd()
    }

    private func schedulePauseEnd() {
        guard let end = pauseUntil else { return }
        pauseTimer?.invalidate()
        guard end > Date() else { paused = false; return }
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.schedulePauseEnd() }
        RunLoop.main.add(timer, forMode: .common)
        pauseTimer = timer
    }

    deinit { pauseTimer?.invalidate() }

    func setDisplayScale(_ scale: Double, for id: String) {
        guard !id.isEmpty, scale.isFinite else { return }
        displayScales[id] = scale >= 1 ? nil : max(0, scale)
    }

    func displayIntensity(for id: String) -> Double {
        scene.intensity * (displayScales[id] ?? 1) * (activeBatteryBehavior == .economical ? 0.5 : 1)
    }

    func allowsSnowman(on id: String) -> Bool {
        isDisplayEnabled(id) && !hiddenSnowmanIDs.contains(id)
    }

    func isDisplayEnabled(_ id: String) -> Bool { !disabledDisplayIDs.contains(id) }

    func setDisplayEnabled(_ enabled: Bool, for id: String) {
        guard !id.isEmpty else { return }
        if enabled { disabledDisplayIDs.remove(id) }
        else { disabledDisplayIDs.insert(id) }
    }

    func snowmanPosition(for displayID: String) -> SnowmanPosition? {
        snowmanPositions[displayID].map { SnowmanPosition(x: $0.x, y: $0.y) }
    }

    func setSnowmanPosition(_ position: SnowmanPosition, for displayID: String) {
        guard !displayID.isEmpty else { return }
        snowmanPositions[displayID] = SnowmanPosition(x: position.x, y: position.y)
        if let data = try? JSONEncoder().encode(snowmanPositions) {
            defaults.set(data, forKey: "snowmanPositions")
        }
    }
}
