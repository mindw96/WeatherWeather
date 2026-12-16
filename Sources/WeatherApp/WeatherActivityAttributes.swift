import ActivityKit
import Foundation

@available(macOS 27.3, iOS 17.0, *)
struct WeatherActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isHidden: Bool
        var mode: String
        var end: Date
        var start: Date
    }
}
