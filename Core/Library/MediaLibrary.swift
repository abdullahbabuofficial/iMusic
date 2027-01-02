import Foundation
import iMusicCore

enum MediaLibraryPermission: Sendable { case notAsked, allowed, denied, restricted }

/// One song of the Music app, as a plain value.
struct MediaLibrarySong: Hashable, Codable, Sendable {
    var persistentID: UInt64
    var tags: TrackTags
    /// Seconds.
    var duration: Double
    var availability: Availability

    var song: MediaSong {
        MediaSong(persistentID: persistentID, title: tags.title, artist: tags.artist, album: tags.album, duration: duration)
    }

    /// Only a song with an address can be played by another app. Apple Music songs never have one,
    /// and a song that is only in iCloud gets one when the Music app downloads it.
    static func availability(hasAddress: Bool, isCloudItem: Bool, isProtected: Bool) -> Availability {
        if isProtected { return .copyProtected }
        if hasAddress { return .ready }
        return isCloudItem ? .notDownloaded : .copyProtected
    }
}

/// The songs of the Music app. Real: `MusicAppLibrary`.
protocol MediaLibraryProviding: Sendable {
    var permission: MediaLibraryPermission { get }
    /// Shows the system's question the first time. Later it only returns the answer.
    func askPermission() async -> MediaLibraryPermission
    /// Throws without permission. An empty list means an empty library, never "not allowed".
    func songs() async throws(SourceProblem) -> [MediaLibrarySong]
    /// Something changed in the Music app.
    func changes() -> AsyncStream<Void>
    /// Nil when the song is gone, protected or only in iCloud.
    func assetURL(for persistentID: UInt64) async -> URL?
    /// A picture file of about `side` pixels.
    func artwork(for persistentID: UInt64, side: Int) async -> Data?
}
