#if os(macOS)
import AppIntents
import SwiftUI
import WidgetKit

struct HideWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "org.windowweather.app.hide30") {
            ControlWidgetButton(action: HideWeatherIntent()) {
                Label("30분 숨기기", systemImage: "timer")
            }
        }
        .displayName("30분 동안 숨기기")
        .description("모든 화면에서 효과를 30분 동안 숨긴 뒤 다시 표시합니다.")
    }
}

struct ShowWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "org.windowweather.app.show") {
            ControlWidgetButton(action: ShowWeatherIntent()) {
                Label("다시 표시", systemImage: "eye")
            }
        }
        .displayName("지금 다시 표시")
        .description("숨김을 해제하고 선택한 화면에 효과를 다시 표시합니다.")
    }
}

struct ChooseWeatherConfiguration: ControlConfigurationIntent {
    static var title: LocalizedStringResource { "효과 선택" }
    @Parameter(title: "효과", default: .snow) var mode: WeatherChoice
}

struct ChooseWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "org.windowweather.app.effect",
                                      intent: ChooseWeatherConfiguration.self) { selection in
            ControlWidgetButton(action: ChooseWeatherIntent(mode: selection.mode)) {
                Label(selection.mode.title, systemImage: selection.mode.symbol)
            }
        }
        .displayName("효과 바꾸기")
        .description("미리 고른 효과로 바꿉니다. 자동 날씨 연동 중에는 30분 동안 유지합니다.")
        .promptsForUserConfiguration()
    }
}

struct ResumeAutomaticWeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "org.windowweather.app.automatic") {
            ControlWidgetButton(action: ResumeAutomaticWeatherIntent()) {
                Label("자동 연동 재개", systemImage: "cloud.sun")
            }
        }
        .displayName("자동 날씨 연동 재개")
        .description("직접 고른 효과를 해제하고 설정한 도시의 날씨를 다시 반영합니다.")
    }
}
#endif
