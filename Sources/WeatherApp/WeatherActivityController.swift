import ActivityKit
import Foundation
import WeatherCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Serializes updates so rapid toggles cannot create competing Live Activities.
@MainActor
final class WeatherActivityController {
    private var pending: Task<Void, Never>?
    private var observed: Task<Void, Never>?
    private var trackedID: String?
    private var dismissedUntil: Date?
    private var last: WeatherCountdown?
    private var didReconcile = false

    func reconcile(_ countdown: WeatherCountdown?) {
        guard #available(macOS 27.3, iOS 17, *) else { return }
        guard !didReconcile || last != countdown else { return }
        didReconcile = true
        last = countdown
        let previous = pending
        pending = Task { [weak self] in
            await previous?.value
            guard let self, self.last == countdown else { return }
            await self.apply(countdown)
        }
    }

    func flush() async { await pending?.value }

    @available(macOS 27.3, iOS 17, *)
    private func apply(_ countdown: WeatherCountdown?) async {
        let activities = Activity<WeatherActivityAttributes>.activities
        let current = activities.first { $0.id == trackedID } ?? activities.first
        for item in activities where item.id != current?.id {
            await item.end(nil, dismissalPolicy: .immediate)
        }
        guard let countdown, countdown.end > Date(), ActivityAuthorizationInfo().areActivitiesEnabled else {
            observed?.cancel()
            trackedID = nil
            await current?.end(nil, dismissalPolicy: .immediate)
            return
        }
        guard dismissedUntil != countdown.end else { return }
        typealias State = WeatherActivityAttributes.ContentState
        let mode: String
        switch countdown.kind {
        case .hidden: mode = ""
        case .manual(let choice): mode = choice.rawValue
        }
        let state = State(isHidden: mode.isEmpty, mode: mode, end: countdown.end,
                          start: min(Date(), countdown.end.addingTimeInterval(-1800)))
        let content = ActivityContent(state: state, staleDate: countdown.end)
        let activity: Activity<WeatherActivityAttributes>
        if let current {
            activity = current
            if current.content.state != state { await current.update(content) }
        } else {
#if os(macOS)
            guard NSApp.isActive else { didReconcile = false; return }
#else
            guard UIApplication.shared.applicationState == .active else { didReconcile = false; return }
#endif
            do {
                activity = try Activity.request(attributes: WeatherActivityAttributes(), content: content, pushType: nil)
            } catch {
                // A full system slot or disabled activity must not prevent the underlying command.
                didReconcile = false
                return
            }
        }
        if trackedID == activity.id { return }
        trackedID = activity.id
        observed?.cancel()
        observed = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled else { return }
                if state == .dismissed || state == .ended {
                    guard let self, self.trackedID == activity.id else { return }
                    if state == .dismissed { self.dismissedUntil = activity.content.state.end }
                    self.trackedID = nil
                    break
                }
            }
        }
    }

    deinit { observed?.cancel() }
}
