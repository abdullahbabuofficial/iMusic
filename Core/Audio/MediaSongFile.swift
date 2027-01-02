import Foundation
import iMusicCore
import MediaPlayer

/// Songs of the Music app. Only songs that are on this iPhone and not copy protected give a file.
enum MediaSongFile {
    static func url(for persistentID: UInt64) throws(TrackProblem) -> URL {
        guard MPMediaLibrary.authorizationStatus() == .authorized else { throw .sourceMissing }
        let query = MPMediaQuery(filterPredicates: [
            MPMediaPropertyPredicate(value: NSNumber(value: persistentID), forProperty: MPMediaItemPropertyPersistentID),
        ])
        guard let song = query.items?.first else { throw .sourceMissing }
        if let url = song.assetURL { return url }
        throw song.hasProtectedAsset ? .copyProtected : .notDownloaded
    }
}
