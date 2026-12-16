import AppIntents
import Foundation

enum WeatherChoice: String, AppEnum, CaseIterable, Codable {
    case snow, rain, autumn, cherryBlossom, bubbles, confetti, fireflies, stardust

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "날씨 효과" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.snow: "눈", .rain: "비", .autumn: "낙엽", .cherryBlossom: "벚꽃",
         .bubbles: "비눗방울", .confetti: "색종이", .fireflies: "반딧불", .stardust: "별가루"]
    }
    var title: String {
        switch self {
        case .snow: return "눈"
        case .rain: return "비"
        case .autumn: return "낙엽"
        case .cherryBlossom: return "벚꽃"
        case .bubbles: return "비눗방울"
        case .confetti: return "색종이"
        case .fireflies: return "반딧불"
        case .stardust: return "별가루"
        }
    }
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
        case .automaticUnavailable: return "쌓임쌓임에서 실제 날씨 연동을 켜고 도시를 먼저 선택해 주세요."
        case .unavailable: return "쌓임쌓임을 열고 다시 시도해 주세요."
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
    static var title: LocalizedStringResource = "날씨 효과 바꾸기"
    static var description = IntentDescription("원하는 효과를 선택합니다. 실제 날씨 연동 중에는 30분 동안 유지합니다.")
    @Parameter(title: "효과") var mode: WeatherChoice
    static var parameterSummary: some ParameterSummary { Summary("\(\.$mode) 효과로 바꾸기") }
    init() {}
    init(mode: WeatherChoice) { self.mode = mode }

    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.choose(mode))
        return .result()
    }
}

struct HideWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "30분 동안 숨기기"
    static var description = IntentDescription("쌓임쌓임의 효과를 30분간 숨겼다가 다시 표시합니다.")
    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.hide)
        return .result()
    }
}

struct ShowWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "지금 다시 표시"
    static var description = IntentDescription("숨김을 해제하고 선택한 효과를 다시 표시합니다.")
    func perform() async throws -> some IntentResult {
        try await runWeatherCommand(.show)
        return .result()
    }
}

struct ResumeAutomaticWeatherIntent: AppIntent {
    static var title: LocalizedStringResource = "자동 날씨 연동 재개"
    static var description = IntentDescription("직접 선택한 효과를 해제하고 이미 설정한 도시의 실제 날씨로 돌아갑니다.")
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
                    phrases: ["\(.applicationName)에서 \(\.$mode) 효과로 바꿔 줘", "\(.applicationName) 효과 바꾸기"],
                    shortTitle: "효과 바꾸기", systemImageName: "cloud.sun.fill")
        AppShortcut(intent: HideWeatherIntent(), phrases: ["\(.applicationName) 30분 동안 숨겨 줘"],
                    shortTitle: "30분 숨기기", systemImageName: "pause.circle")
        AppShortcut(intent: ShowWeatherIntent(), phrases: ["\(.applicationName) 다시 표시해 줘"],
                    shortTitle: "지금 다시 표시", systemImageName: "play.circle")
        AppShortcut(intent: ResumeAutomaticWeatherIntent(), phrases: ["\(.applicationName) 자동 날씨로 돌아가 줘"],
                    shortTitle: "자동 연동 재개", systemImageName: "arrow.clockwise")
    }
}
#endif
#endif
