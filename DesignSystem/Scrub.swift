import Foundation

/// Seeking by drag and by VoiceOver, without any view.
struct Scrub: Equatable, Sendable {
    private(set) var seconds: Double
    private var lastX = 0.0

    init(from seconds: Double) { self.seconds = seconds }

    /// Pulling the finger down makes the same movement seek less, as in Apple's own players.
    static func speed(distanceDown: Double) -> Double {
        switch distanceDown {
        case ..<50: 1
        case ..<100: 0.5
        case ..<150: 0.25
        default: 0.1
        }
    }

    /// - Parameters:
    ///   - x, y: how far the finger is from where it started.
    mutating func move(x: Double, y: Double, width: Double, duration: Double) {
        defer { lastX = x }
        guard width > 0, duration > 0 else { return }
        seconds = Self.clamp(seconds + (x - lastX) / width * duration * Self.speed(distanceDown: y), duration)
    }

    /// 15 seconds. Less in a song under a minute, where 15 seconds would skip most of it.
    static func step(duration: Double) -> Double { duration >= 60 ? 15 : max(1, duration / 10) }

    static func stepped(_ seconds: Double, forward: Bool, duration: Double) -> Double {
        clamp(seconds + (forward ? 1 : -1) * step(duration: duration), duration)
    }

    static func clamp(_ seconds: Double, _ duration: Double) -> Double {
        seconds.isFinite ? min(max(seconds, 0), max(duration, 0)) : 0
    }
}

/// Song times as people read and hear them.
enum SongTime {
    /// 1:38, or 1:02:05 from one hour on. `--:--` when it is not known.
    static func shown(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--:--" }
        let whole = Duration.seconds(Int(seconds))
        return seconds >= 3_600 ? whole.formatted(.time(pattern: .hourMinuteSecond))
            : whole.formatted(.time(pattern: .minuteSecond))
    }

    /// Time left, with a minus sign: −2:41.
    static func left(elapsed: Double, duration: Double?) -> String {
        guard let duration, duration.isFinite, duration > 0 else { return "--:--" }
        // Counted from the whole seconds on the left, so the two times always add up.
        return "\u{2212}" + shown(max(0, duration.rounded(.down) - elapsed.rounded(.down)))
    }

    /// 1 minute, 38 seconds.
    static func spoken(_ seconds: Double) -> String {
        Duration.seconds(Int(max(0, seconds.isFinite ? seconds : 0)))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
