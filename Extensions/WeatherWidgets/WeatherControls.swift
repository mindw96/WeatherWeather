#if os(macOS)
import AppIntents
import SwiftUI
import WidgetKit

struct HideWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "org.windowweather.app.hide30") {
            ControlWidgetButton(action: HideWeatherIntent()) {
                Label("Hide for 30 Min", systemImage: "timer")
            }
        }
        .displayName("Hide for 30 Minutes")
        .description("Hide effects on every display for 30 minutes.")
    }
}

struct ShowWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "org.windowweather.app.show") {
            ControlWidgetButton(action: ShowWeatherIntent()) {
                Label("Show Effects", systemImage: "eye")
            }
        }
        .displayName("Show Now")
        .description("Show effects on the selected displays again.")
    }
}

struct ChooseWeatherConfiguration: ControlConfigurationIntent {
    static var title: LocalizedStringResource { "Choose Effect" }
    @Parameter(title: "Effect", default: .snow) var mode: WeatherChoice
}

struct ChooseWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "org.windowweather.app.effect",
                                      intent: ChooseWeatherConfiguration.self) { selection in
            ControlWidgetButton(action: ChooseWeatherIntent(mode: selection.mode)) {
                Label(selection.mode.title, systemImage: selection.mode.symbol)
            }
        }
        .displayName("Change Effect")
        .description("Switch to a preset effect. With Live Weather on, it lasts 30 minutes.")
        .promptsForUserConfiguration()
    }
}

struct ResumeAutomaticWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "org.windowweather.app.automatic") {
            ControlWidgetButton(action: ResumeAutomaticWeatherIntent()) {
                Label("Resume Weather", systemImage: "cloud.sun")
            }
        }
        .displayName("Resume Live Weather")
        .description("Switch back to the weather in your selected city.")
    }
}
#endif
