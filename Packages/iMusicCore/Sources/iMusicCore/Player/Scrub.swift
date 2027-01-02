import Foundation

/// Seeking by drag and by VoiceOver, without any view.
public struct Scrub: Equatable, Sendable {
    public private(set) var seconds: Double
    private var lastX = 0.0

    public init(from seconds: Double) { self.seconds = seconds }

    /// Pulling the finger down makes the same movement seek less, as in Apple's own players.
    public static func speed(distanceDown: Double) -> Double {
        switch distanceDown {
        case ..<50: 1
        case ..<100: 0.5
        case ..<150: 0.25
        default: 0.1
        }
    }

    /// - Parameters:
    ///   - x, y: how far the finger is from where it started.
    public mutating func move(x: Double, y: Double, width: Double, duration: Double) {
        defer { lastX = x }
        guard width > 0, duration > 0 else { return }
        seconds = Self.clamp(seconds + (x - lastX) / width * duration * Self.speed(distanceDown: y), duration)
    }

    /// 15 seconds. Less in a song under a minute, where 15 seconds would skip most of it.
    public static func step(duration: Double) -> Double { duration >= 60 ? 15 : max(1, duration / 10) }

    public static func stepped(_ seconds: Double, forward: Bool, duration: Double) -> Double {
        clamp(seconds + (forward ? 1 : -1) * step(duration: duration), duration)
    }

    public static func clamp(_ seconds: Double, _ duration: Double) -> Double {
        seconds.isFinite ? min(max(seconds, 0), max(duration, 0)) : 0
    }
}
