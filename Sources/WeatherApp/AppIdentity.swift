import Foundation

enum AppIdentity {
    static let usesKorean = Bundle.main.preferredLocalizations.first == "ko"

    static func documentURL(_ document: String) -> URL {
        let filename = document + (usesKorean ? ".md" : ".en.md")
        return URL(string: "https://github.com/mindw96/WeatherWeather/blob/main/docs/")!.appendingPathComponent(filename)
    }

    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? "Window Weather"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        ?? "—"
}
