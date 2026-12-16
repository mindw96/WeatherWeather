import Foundation

/// A projection of the existing deadlines, never a second source of time.
public struct WeatherCountdown: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case hidden, manual(WeatherMode) }
    public let kind: Kind
    public let end: Date

    public init?(paused: Bool, pauseUntil: Date?, manualUntil: Date?, mode: WeatherMode, now: Date) {
        if paused {
            guard let pauseUntil else { return nil } // An indefinite pause takes precedence.
            if pauseUntil > now {
                kind = .hidden
                end = pauseUntil
                return
            }
        }
        guard let manualUntil, manualUntil > now else { return nil }
        kind = .manual(mode)
        end = manualUntil
    }
}
