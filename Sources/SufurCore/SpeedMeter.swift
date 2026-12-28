import Foundation

/// Average speed over the last few seconds, so brief stalls do not make the estimate jump.
public struct SpeedMeter: Sendable {
    private var samples: [(time: TimeInterval, bytes: Int64)] = []
    private let window: TimeInterval

    public init(window: TimeInterval = 20) { self.window = window }

    public mutating func add(bytes: Int64, at time: TimeInterval) {
        samples.append((time, bytes))
        while samples.count > 2, time - samples[1].time >= window { samples.removeFirst() }
    }

    /// Bytes per second; nil until there are a few seconds of data.
    public var speed: Double? {
        guard let first = samples.first, let last = samples.last,
              last.time - first.time >= 3, last.bytes > first.bytes else { return nil }
        return Double(last.bytes - first.bytes) / (last.time - first.time)
    }

    public func secondsLeft(total: Int64) -> Double? {
        guard let speed, let last = samples.last else { return nil }
        return Double(max(0, total - last.bytes)) / speed
    }
}
