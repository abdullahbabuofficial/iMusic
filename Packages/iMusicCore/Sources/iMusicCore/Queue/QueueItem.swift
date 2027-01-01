import Foundation

public enum RepeatMode: String, Codable, Sendable, CaseIterable {
    case off, all, one
}

public enum AdvanceReason: Sendable {
    case songFinished, userSkipped, songFailed
}

/// One place in the queue. The same song can be queued twice, so the place
/// has its own identity, separate from the track.
public struct QueueItem: Identifiable, Hashable, Codable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// Part of the album, playlist or list the user started.
        case context
        /// Added with Play Next.
        case playNext
        /// Added with Add to Queue.
        case addedToEnd
    }

    public let id: UUID
    public let trackID: UUID
    public let origin: Origin
    /// Where the song sits in the started list. `nil` for songs the user added.
    let position: Int?

    init(trackID: UUID, origin: Origin, position: Int? = nil) {
        id = UUID()
        self.trackID = trackID
        self.origin = origin
        self.position = position
    }

    /// The same song with a new identity, for another round.
    func again() -> QueueItem {
        QueueItem(trackID: trackID, origin: origin, position: position)
    }
}
