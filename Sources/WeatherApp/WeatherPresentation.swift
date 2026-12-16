#if os(macOS)
import AppKit
#endif
import WeatherCore

extension WeatherMode {
    var choice: WeatherChoice { WeatherChoice(rawValue: rawValue) ?? .snow }
    var title: String { choice.title }
    var symbol: String { choice.symbol }

#if os(macOS)
    var accent: NSColor {
        switch self {
        case .snow, .rain: return .systemCyan
        case .autumn: return .systemOrange
        case .cherryBlossom: return .systemPink
        case .bubbles: return .systemMint
        case .confetti: return .systemPurple
        case .fireflies: return .systemYellow
        case .stardust: return .systemOrange
        }
    }

#endif
    var accumulationLabel: String {
        switch self {
        case .rain: return "창 위에 빗물 고이기"
        case .bubbles: return "창 위에 비눗방울 머무르기"
        case .fireflies: return "창 위에 반딧불 머무르기"
        case .stardust: return "창 위에 별가루 반짝이기"
        default: return "창 위에 \(title) 쌓기"
        }
    }

}
