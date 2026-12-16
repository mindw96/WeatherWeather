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
        case .rain: return String(localized: "Let rain pool on windows")
        case .bubbles: return String(localized: "Let bubbles rest on windows")
        case .fireflies: return String(localized: "Let fireflies land on windows")
        case .stardust: return String(localized: "Let stardust sparkle on windows")
        case .snow: return String(localized: "Let snow settle on windows")
        case .autumn: return String(localized: "Let leaves gather on windows")
        case .cherryBlossom: return String(localized: "Let petals settle on windows")
        case .confetti: return String(localized: "Let confetti collect on windows")
        }
    }

}
