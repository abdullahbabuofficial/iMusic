import Foundation
import iMusicCore

/// Everything a song had, kept while it is removed, so Restore brings back favorites, plays and edits.
/// Saved as JSON. New fields must be optional.
struct RemovedTrack: Codable {
    var id: UUID
    var locationKey: String
    var sourceID: UUID
    var fileSize: Int64?
    var modifiedAt: Date?
    var fingerprint: String?
    var fileTagsData: Data
    var editsData: Data?
    var title: String
    var artist: String
    var duration: Double
    var format: AudioFormat
    var loudness: Double?
    var truePeak: Double?
    var artworkKey: String?
    var lyrics: String?
    var isFavorite: Bool
    var playCount: Int
    var lastPlayedAt: Date?
    var addedAt: Date
    var availabilityRaw: String

    /// Nil for a song without a source: no scan can bring it back, and Restore has no file to return to.
    init?(_ track: Track) {
        guard let sourceID = track.sourceID else { return nil }
        id = track.id
        locationKey = track.locationKey
        self.sourceID = sourceID
        fileSize = track.fileSize
        modifiedAt = track.modifiedAt
        fingerprint = track.fingerprint
        fileTagsData = track.fileTagsData
        editsData = track.editsData
        title = track.title
        artist = track.artistName
        duration = track.duration
        format = track.format
        loudness = track.loudness
        truePeak = track.truePeak
        artworkKey = track.artworkKey
        lyrics = track.detail?.lyrics
        isFavorite = track.isFavorite
        playCount = track.playCount
        lastPlayedAt = track.lastPlayedAt
        addedAt = track.addedAt
        availabilityRaw = track.availabilityRaw
    }

    /// Call it after the song is inserted. The effective tags, album and artist come next, as after a scan.
    func fill(_ track: Track) {
        track.sourceID = sourceID
        track.fileSize = fileSize
        track.modifiedAt = modifiedAt
        track.fingerprint = fingerprint
        track.fileTagsData = fileTagsData
        track.editsData = editsData
        track.duration = duration
        track.setFormat(format)
        track.loudness = loudness
        track.truePeak = truePeak
        track.artworkKey = artworkKey
        track.isFavorite = isFavorite
        track.playCount = playCount
        track.lastPlayedAt = lastPlayedAt
        track.availabilityRaw = availabilityRaw
        if let lyrics { track.detail = TrackDetail(lyrics: lyrics) }
    }
}
