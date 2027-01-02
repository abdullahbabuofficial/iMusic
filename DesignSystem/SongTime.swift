import Foundation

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
