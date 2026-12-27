import ActivityKit
import SwiftUI
import WidgetKit

@main
struct WeatherWidgets: WidgetBundle {
    var body: some Widget {
        WeatherLiveActivity()
        #if os(macOS)
        HideWeatherControl()
        ShowWeatherControl()
        ChooseWeatherControl()
        ResumeAutomaticWeatherControl()
        #endif
    }
}

private struct WeatherLiveActivity: Widget {
    var body: some WidgetConfiguration {
        let configuration = ActivityConfiguration(for: WeatherActivityAttributes.self) { context in
            let status = ActivityPresentation(context: context)
            #if os(iOS)
            if #available(iOS 18.0, *) {
                AdaptiveWeatherCard(status: status)
            } else {
                status.card
            }
            #else
            status.card
            #endif
        } dynamicIsland: { context in
            let status = ActivityPresentation(context: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { status.label }
                DynamicIslandExpandedRegion(.trailing) { status.countdown }
                DynamicIslandExpandedRegion(.bottom) { status.details }
            } compactLeading: {
                status.icon
            } compactTrailing: {
                status.countdown.font(.caption).frame(minWidth: 30, idealWidth: 44, maxWidth: 44, alignment: .trailing)
            } minimal: {
                status.icon
            }
        }
        #if os(iOS)
        if #available(iOS 18.0, *) {
            return configuration.supplementalActivityFamilies([.small])
        }
        #endif
        return configuration
    }
}

// Each presentation uses the same deadline as the host. WidgetKit renders the
// countdown between state changes without requiring per-second host updates.
private struct ActivityPresentation {
    let context: ActivityViewContext<WeatherActivityAttributes>
    private var state: WeatherActivityAttributes.ContentState { context.state }
    private var choice: WeatherChoice? { WeatherChoice(rawValue: state.mode) }
    private var title: String {
        if context.isStale { return String(localized: "Timer Ended") }
        if state.isHidden { return String(localized: "Effects Hidden") }
        let effect = choice?.title ?? String(localized: "Effect")
        return String(localized: "Showing \(effect)")
    }
    private var symbol: String {
        if context.isStale { return "checkmark.circle.fill" }
        return state.isHidden ? "pause.circle.fill" : choice?.symbol ?? "sparkles"
    }
    private var deadline: Text {
        state.isHidden ? Text("Effects return at \(state.end, style: .time)")
            : Text("Live Weather resumes at \(state.end, style: .time)")
    }
    private var description: Text {
        context.isStale ? Text(title) : Text("\(title), \(deadline)")
    }

    var icon: some View {
        Image(systemName: symbol).foregroundStyle(.cyan).accessibilityLabel(description)
    }

    var label: some View {
        Label { Text(title) } icon: { icon }
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(description)
    }

    @ViewBuilder var countdown: some View {
        if !context.isStale && state.start < state.end {
            Text(timerInterval: state.start...state.end, countsDown: true, showsHours: state.end.timeIntervalSince(state.start) >= 3600)
                .monospacedDigit()
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.trailing)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder var action: some View {
        if !context.isStale {
            if state.isHidden {
                Button("Show Now", intent: ShowWeatherIntent())
            } else {
                Button("Resume Weather", intent: ResumeAutomaticWeatherIntent())
            }
        }
    }

    @ViewBuilder var details: some View {
        if !context.isStale {
            ViewThatFits(in: .horizontal) {
                HStack {
                    deadline.fixedSize()
                    Spacer(minLength: 8)
                    action.fixedSize()
                }
                VStack {
                    deadline
                    action
                }
            }
            .font(.subheadline)
            .buttonStyle(.bordered)
        }
    }

    var card: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                label
                Spacer()
                countdown.font(.title3).frame(width: 70)
            }
            details
        }
        .padding()
    }
}

#if os(iOS)
@available(iOS 18.0, *)
private struct AdaptiveWeatherCard: View {
    @Environment(\.activityFamily) private var family
    let status: ActivityPresentation

    var body: some View {
        if family == .small {
            VStack(alignment: .leading, spacing: 4) {
                status.label
                HStack {
                    status.countdown.frame(width: 48)
                    Spacer(minLength: 4)
                    status.action.buttonStyle(.bordered).controlSize(.small)
                }
                .font(.caption)
            }
        } else {
            status.card
        }
    }
}
#endif
