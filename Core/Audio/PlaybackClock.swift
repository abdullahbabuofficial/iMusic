import Foundation
import Synchronization

/// Time for the player, as seconds from any fixed point. Tests move it by hand.
struct PlayerTime: Sendable {
    var now: @Sendable () -> Double
    var sleepUntil: @Sendable (Double) async throws -> Void

    static let system: PlayerTime = {
        let start = ContinuousClock.now
        return PlayerTime(
            now: { (ContinuousClock.now - start) / .seconds(1) },
            sleepUntil: { try await Task.sleep(until: start + .seconds($0), clock: .continuous) }
        )
    }()
}

/// Which load is heard, and where in the song. The renderer writes a point now and then, and
/// readers work out the rest, so no screen needs 60 updates a second.
final class PlaybackClock: Sendable {
    struct Position: Equatable, Sendable {
        var load: LoadID
        var seconds: Double
    }

    private struct Anchor {
        var position: Position
        /// The position never runs past this, even when the renderer is late.
        var limit: Double
        /// When `position` is or was heard. Nil while paused.
        var runningSince: Double?

        func seconds(at now: Double) -> Double {
            guard let runningSince else { return position.seconds }
            return min(position.seconds + max(0, now - runningSince), max(limit, position.seconds))
        }
    }

    private let time: PlayerTime
    private let anchor = Mutex<Anchor?>(nil)

    init(time: PlayerTime = .system) { self.time = time }

    func position() -> Position? {
        let now = time.now()
        return anchor.withLock { anchor in
            anchor.map { Position(load: $0.position.load, seconds: $0.seconds(at: now)) }
        }
    }

    // MARK: For the renderer

    func set(_ load: LoadID, seconds: Double, limit: Double, isRunning: Bool) {
        let now = time.now()
        anchor.withLock {
            $0 = Anchor(position: Position(load: load, seconds: seconds), limit: limit, runningSince: isRunning ? now : nil)
        }
    }

    /// - Parameter latency: seconds until the speaker makes the first sound.
    func run(latency: Double = 0) {
        let now = time.now()
        anchor.withLock { $0?.runningSince = now + latency }
    }

    func freeze() {
        let now = time.now()
        anchor.withLock { anchor in
            guard let seconds = anchor?.seconds(at: now) else { return }
            anchor?.position.seconds = seconds
            anchor?.runningSince = nil
        }
    }

    func clear() { anchor.withLock { $0 = nil } }
}
