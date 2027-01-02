import Foundation
import iMusicCore
import MediaPlayer

/// Reads the Music app's library. It never changes it.
struct MusicAppLibrary: MediaLibraryProviding {
    var permission: MediaLibraryPermission { Self.permission(MPMediaLibrary.authorizationStatus()) }

    func askPermission() async -> MediaLibraryPermission {
        Self.permission(await MPMediaLibrary.requestAuthorization())
    }

    @concurrent
    func songs() async throws(SourceProblem) -> [MediaLibrarySong] {
        guard permission == .allowed else { throw .accessDenied }
        guard let items = MPMediaQuery.songs().items else { throw .interrupted }
        return items.map(Self.song)
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            MPMediaLibrary.default().beginGeneratingLibraryChangeNotifications()
            let task = Task {
                for await _ in NotificationCenter.default.notifications(named: .MPMediaLibraryDidChange).map({ _ in }) {
                    continuation.yield()
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                MPMediaLibrary.default().endGeneratingLibraryChangeNotifications()
            }
        }
    }

    @concurrent
    func assetURL(for persistentID: UInt64) async -> URL? {
        guard let item = item(persistentID), !item.hasProtectedAsset else { return nil }
        return item.assetURL
    }

    @concurrent
    func artwork(for persistentID: UInt64, side: Int) async -> Data? {
        item(persistentID)?.artwork?.image(at: CGSize(width: side, height: side))?.jpegData(compressionQuality: 0.85)
    }

    private func item(_ persistentID: UInt64) -> MPMediaItem? {
        guard permission == .allowed else { return nil }
        let match = MPMediaPropertyPredicate(value: NSNumber(value: persistentID), forProperty: MPMediaItemPropertyPersistentID)
        return MPMediaQuery(filterPredicates: [match]).items?.first
    }

    private static func permission(_ status: MPMediaLibraryAuthorizationStatus) -> MediaLibraryPermission {
        switch status {
        case .notDetermined: .notAsked
        case .authorized: .allowed
        case .restricted: .restricted
        case .denied: .denied
        @unknown default: .denied
        }
    }

    private static func song(_ item: MPMediaItem) -> MediaLibrarySong {
        // The Music app uses 0 for "no number".
        func number(_ value: Int) -> Int? { value > 0 ? value : nil }
        return MediaLibrarySong(
            persistentID: item.persistentID,
            tags: TrackTags(
                title: item.title ?? "", artist: item.artist ?? "", album: item.albumTitle ?? "",
                albumArtist: item.albumArtist ?? "", genre: item.genre ?? "",
                track: number(item.albumTrackNumber), disc: number(item.discNumber),
                year: item.releaseDate.map { Calendar(identifier: .gregorian).component(.year, from: $0) },
                isCompilation: item.isCompilation
            ),
            duration: item.playbackDuration.isFinite ? item.playbackDuration : 0,
            availability: MediaLibrarySong.availability(
                hasAddress: item.assetURL != nil, isCloudItem: item.isCloudItem, isProtected: item.hasProtectedAsset
            )
        )
    }
}
