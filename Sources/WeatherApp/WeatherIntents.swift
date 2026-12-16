import AppIntents
import Foundation

enum WeatherChoice: String, AppEnum, CaseIterable, Codable {
    case snow, rain, autumn, cherryBlossom, bubbles, confetti, fireflies, stardust

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Weather Effect" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.snow: "Snow", .rain: "Rain", .autumn: "Autumn Leaves", .cherryBlossom: "Cherry Blossoms",
         .bubbles: "Bubbles", .confetti: "Confetti", .fireflies: "Fireflies", .stardust: "Stardust"]
    }

    var title: String { String(localized: localizedStringResource) }

    var symbol: String {
        switch self {
        case .snow: return "cloud.snow.fill"
        case .rain: return "cloud.rain.fill"
        case .autumn: return "leaf.fill"
        case .cherryBlossom: return "camera.macro"
        case .bubbles: return "bubbles.and.sparkles"
        case .confetti: return "party.popper.fill"
        case .fireflies: return "lightbulb.fill"
        case .stardust: return "sparkles"
        }
    }
}

/// The complete command vocabulary. No URLs, application names or arbitrary preferences.
enum WeatherCommand: Codable, Equatable, Sendable {
    case choose(WeatherChoice), hide, show, automatic, status
}

struct WeatherStatus: Codable, Equatable, Sendable {
    var mode: WeatherChoice
    var paused: Bool
    var pauseUntil: Date?
    var manualUntil: Date?
    var automatic: Bool
}

enum WeatherCommandError: LocalizedError {
    case automaticUnavailable, unavailable
    var errorDescription: String? {
        switch self {
        case .automaticUnavailable:
            return String(localized: "Turn on Live Weather in Window Weather and choose a city first.")
        case .unavailable:
            return String(localized: "Open Window Weather and try again.")
        }
    }
}

#if !os(watchOS)
@MainActor
private func runWeatherCommand(_ command: WeatherCommand) async throws {
#if WEATHER_WIDGET
    // LiveActivityIntent is dispatched to the containing app. Don't change extension-local defaults.
    throw WeatherCommandError.unavailable
#elseif os(macOS)
    guard let delegate = NSApp.delegate as? AppDelegate else { throw WeatherCommandError.unavailable }
    try await delegate.runSystemCommand(command)
#else
    try await MobileWeather.shared.perform(command)
#endif
}

#if os(macOS) && !WEATHER_WIDGET
import AppKit
#endif

struct ChooseWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "Change Effect"
    static var description = IntentDescription("Choose an effect. If Live Weather is on, your choice lasts for 30 minutes.")
    @Parameter(title: "Effect") var mode: WeatherChoice
    static var parameterSummary: some ParameterSummary { Summary("Change effect to \(\.$mode)") }
    init() {}
    init(mode: WeatherChoice) { self.mode = mode }

    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.choose(mode))
        return .result()
    }
}

struct HideWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "Hide for 30 Minutes"
    static var description = IntentDescription("Hide effects for 30 minutes, then show them again.")
    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.hide)
        return .result()
    }
}

struct ShowWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Now"
    static var description = IntentDescription("Show the selected effect again.")
    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.show)
        return .result()
    }
}

struct ResumeAutomaticWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "Resume Live Weather"
    static var description = IntentDescription("Stop the manual effect and use the weather in your selected city again.")
    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.automatic)
        return .result()
    }
}

@available(macOS 27.3, iOS 17, *)
extension ChooseWeatherIntent: LiveActivityIntent {}
@available(macOS 27.3, iOS 17, *)
extension HideWeatherIntent: LiveActivityIntent {}
@available(macOS 27.3, iOS 17, *)
extension ShowWeatherIntent: LiveActivityIntent {}
@available(macOS 27.3, iOS 17, *)
extension ResumeAutomaticWeatherIntent: LiveActivityIntent {}

#if !WEATHER_WIDGET
@available(macOS 27.3, iOS 27.3, *)
extension ChooseWeatherIntent: ToolIntent {}
@available(macOS 27.3, iOS 27.3, *)
extension HideWeatherIntent: ToolIntent {}
@available(macOS 27.3, iOS 27.3, *)
extension ShowWeatherIntent: ToolIntent {}
@available(macOS 27.3, iOS 27.3, *)
extension ResumeAutomaticWeatherIntent: ToolIntent {}

struct WeatherShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ChooseWeatherIntent(),
                    phrases: ["Switch \(.applicationName) to \(\.$mode)", "Change the effect in \(.applicationName)"],
                    shortTitle: "Change Effect", systemImageName: "cloud.sun.fill")
        AppShortcut(intent: HideWeatherIntent(), phrases: ["Hide \(.applicationName) for 30 minutes"],
                    shortTitle: "Hide for 30 Min", systemImageName: "pause.circle")
        AppShortcut(intent: ShowWeatherIntent(), phrases: ["Show \(.applicationName) again"],
                    shortTitle: "Show Now", systemImageName: "play.circle")
        AppShortcut(intent: ResumeAutomaticWeatherIntent(), phrases: ["Resume live weather in \(.applicationName)"],
                    shortTitle: "Resume Weather", systemImageName: "arrow.clockwise")
    }
}
#endif
#endif
