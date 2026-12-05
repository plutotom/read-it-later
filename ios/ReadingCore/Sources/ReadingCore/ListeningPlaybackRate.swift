import Foundation

/// Local playback tempo. Speech is always synthesized at its natural rate.
public struct ListeningPlaybackRate: Equatable, Sendable {
    public static let minimum = 0.5
    public static let maximum = 3.0
    public static let unity = 1.0
    public static let sourceSampleRate: Double = 24_000

    public let value: Double

    public init(_ value: Double) {
        guard value.isFinite else { self.value = Self.unity; return }
        self.value = min(Self.maximum, max(Self.minimum, value))
    }
}
