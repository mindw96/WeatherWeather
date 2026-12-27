import Foundation
import IOKit.ps

enum PauseLength: Int, CaseIterable {
    case fifteen = 15, thirty = 30, hour = 60, twoHours = 120, today = -1, indefinite = 0

    var title: String {
        switch self {
        case .fifteen: String(localized: "15 minutes")
        case .thirty: String(localized: "30 minutes")
        case .hour: String(localized: "1 hour")
        case .twoHours: String(localized: "2 hours")
        case .today: String(localized: "Until midnight")
        case .indefinite: String(localized: "Until I resume")
        }
    }

    func deadline(from now: Date, calendar: Calendar = .current) -> Date? {
        switch self {
        case .today: calendar.dateInterval(of: .day, for: now)?.end
        case .indefinite: nil
        default: now.addingTimeInterval(Double(rawValue * 60))
        }
    }
}

enum BatteryBehavior: String, CaseIterable {
    case unchanged, economical, still, pause

    var title: String {
        switch self {
        case .unchanged: String(localized: "No change")
        case .economical: String(localized: "Half intensity · 20 fps")
        case .still: String(localized: "Still effects")
        case .pause: String(localized: "Pause")
        }
    }

    func frameRate(reduceMotion: Bool, lowPower: Bool) -> Double {
        if self == .pause { return 0 }
        if reduceMotion || self == .still { return 5 }
        return lowPower || self == .economical ? 20 : 30
    }
}

/// Low Power Mode can also be enabled while plugged in.
final class PowerSourceMonitor {
    private var source: CFRunLoopSource?
    private let changed: (Bool) -> Void

    init(changed: @escaping (Bool) -> Void) {
        self.changed = changed
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<PowerSourceMonitor>.fromOpaque(context).takeUnretainedValue().refresh()
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        refresh()
    }

    func refresh() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return }
        changed(type as String == kIOPSBatteryPowerValue)
    }

    deinit { if let source { CFRunLoopSourceInvalidate(source) } }
}
