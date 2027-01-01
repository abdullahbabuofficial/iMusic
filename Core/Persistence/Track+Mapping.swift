import Foundation
import iMusicCore

// The only place where models become plain values. Called only inside LibraryDatabase.

extension Track {
    var fileTags: TrackTags {
        (try? JSONDecoder().decode(TrackTags.self, from: fileTagsData)) ?? TrackTags(title: title)
    }

    var edits: TagEdits? { editsData.flatMap { try? JSONDecoder().decode(TagEdits.self, from: $0) } }

    var effectiveTags: TrackTags { fileTags.applying(edits) }

    func refreshEffectiveTags() {
        let tags = effectiveTags
        title = tags.title.isEmpty ? fileName : tags.title
        artistName = tags.artist
        albumTitle = tags.album
        albumArtistName = tags.albumArtist
        genre = tags.genre
        year = tags.year
        trackNumber = tags.track
        discNumber = tags.disc
        sortTitle = TextKey.sort(title)
    }

    /// Without its ending. Shown when a file has no title.
    var fileName: String {
        guard let path = LocationKey.path(in: locationKey) else { return "" }
        return URL(filePath: path).deletingPathExtension().lastPathComponent
    }

    // A value written by a newer version of the app must not crash this one.
    var format: AudioFormat {
        AudioFormat(codec: AudioCodec(rawValue: codecRaw) ?? .other, sampleRate: sampleRate,
                    bitDepth: bitDepth, bitRate: bitRate)
    }
    var availability: Availability { Availability(rawValue: availabilityRaw) ?? .unsupported }

    var row: TrackRow {
        TrackRow(id: id, title: title, artist: artistName, album: albumTitle, fileName: fileName,
                 duration: duration, badge: format.badge, artworkKey: artworkKey,
                 availability: availability, isFavorite: isFavorite)
    }

    var facts: TrackFacts {
        TrackFacts(id: id, title: title, artist: artistName, album: albumTitle, albumArtist: albumArtistName,
                   genre: genre, year: year, trackNumber: trackNumber, discNumber: discNumber,
                   duration: duration, format: format, availability: availability, isFavorite: isFavorite,
                   playCount: playCount, lastPlayedAt: lastPlayedAt, addedAt: addedAt)
    }
}

extension MusicSource {
    var info: SourceInfo {
        SourceInfo(id: id, kind: SourceKind(rawValue: kindRaw) ?? .imported, name: name,
                   bookmark: bookmark, isConnected: isConnected)
    }
}

extension Array {
    func batches(of size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
