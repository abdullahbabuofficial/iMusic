import Foundation

public enum Availability: String, Codable, Sendable, CaseIterable {
    case ready, notDownloaded, sourceMissing, damaged, unsupported, copyProtected
}

/// What the app knows about a song, as a plain value that can cross between actors.
public struct TrackFacts: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var title: String
    public var artist: String
    public var album: String
    public var albumArtist: String
    public var genre: String
    public var year: Int?
    public var trackNumber: Int?
    public var discNumber: Int?
    /// Seconds.
    public var duration: Double
    public var format: AudioFormat
    public var availability: Availability
    public var isFavorite: Bool
    public var playCount: Int
    public var lastPlayedAt: Date?
    public var addedAt: Date

    public init(
        id: UUID = UUID(), title: String, artist: String = "", album: String = "",
        albumArtist: String = "", genre: String = "", year: Int? = nil,
        trackNumber: Int? = nil, discNumber: Int? = nil, duration: Double,
        format: AudioFormat, availability: Availability = .ready, isFavorite: Bool = false,
        playCount: Int = 0, lastPlayedAt: Date? = nil, addedAt: Date
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.year = year
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = duration
        self.format = format
        self.availability = availability
        self.isFavorite = isFavorite
        self.playCount = playCount
        self.lastPlayedAt = lastPlayedAt
        self.addedAt = addedAt
    }
}
