import Foundation
import iMusicCore

/// Turns a track ID into a file that can be opened. The result keeps its folder readable
/// for as long as it is held.
protocol TrackURLProviding: Sendable {
    func song(for trackID: UUID) async throws(TrackProblem) -> PlayableSong
}

/// What the player reads from the library, and the one thing it writes.
protocol PlaybackLibrary: Sendable {
    func rows(_ ids: [UUID]) async -> [UUID: TrackRow]
    /// Nil when the library cannot be read. Nothing may be dropped then.
    func existing(_ ids: Set<UUID>) async -> Set<UUID>?
    func countPlay(of id: UUID) async
    func changes() async -> AsyncStream<LibraryChange>
}

/// What happened to the sound outside the player. The rules for it are in PlaybackController.
enum SessionEvent: Equatable, Sendable {
    /// A call, an alarm or another app took over.
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    /// Headphones were unplugged, or a speaker went away.
    case outputRemoved
    case mediaServicesReset
}
