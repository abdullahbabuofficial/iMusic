import Foundation
import iMusicCore
import SwiftData

// The only place where models become plain values. Called only inside LibraryDatabase.

extension Track {
    var fileTags: TrackTags {
        (try? JSONDecoder().decode(TrackTags.self, from: fileTagsData)) ?? TrackTags(title: title)
    }

    var edits: TagEdits? { editsData.flatMap { try? JSONDecoder().decode(TagEdits.self, from: $0) } }

    var effectiveTags: TrackTags { fileTags.applying(edits) }

    /// Writes the tags that lists sort, filter and search by.
    func setEffective(_ tags: TrackTags) {
        title = tags.title.isEmpty ? fileName : tags.title
        artistName = tags.artist
        albumTitle = tags.album
        albumArtistName = tags.albumArtist
        genre = tags.genre
        year = tags.year
        trackNumber = tags.track
        discNumber = tags.disc
        isCompilation = tags.isCompilation
        sortTitle = TextKey.sort(title)
        sortArtist = Self.sortKey(tags.artist)
        sortAlbum = Self.sortKey(tags.album)
    }

    /// Unknown names come after every letter of every script.
    private static func sortKey(_ name: String) -> String {
        let key = TextKey.sort(name)
        return key.isEmpty ? "\u{10FFFD}" : key
    }

    func setFormat(_ format: AudioFormat) {
        codecRaw = format.codec.rawValue
        sampleRate = format.sampleRate
        bitDepth = format.bitDepth
        bitRate = format.bitRate
        quality = switch format.badge {
        case .hiRes: 2
        case .lossless: 1
        case .compressed: 0
        }
    }

    /// Without its ending. Shown when a file has no title.
    var fileName: String { LocationKey.fileName(in: locationKey) }

    // A value written by a newer version of the app must not crash this one.
    var format: AudioFormat {
        AudioFormat(codec: TrackCodec(rawValue: codecRaw) ?? .other, sampleRate: sampleRate,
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

    var catalogSong: CatalogSong {
        CatalogSong(facts: facts, locationKey: locationKey, sourceID: sourceID, albumID: albumID, artistID: artistID,
                    isCompilation: isCompilation, artworkKey: artworkKey, fileSize: fileSize, sortTitle: sortTitle,
                    duplicateKey: duplicateKey, isPreferredCopy: isPreferredCopy, isRemoved: removalRequestedAt != nil)
    }

    static var rowProperties: [PartialKeyPath<Track>] {
        [\.id, \.title, \.artistName, \.albumTitle, \.locationKey, \.duration, \.codecRaw, \.sampleRate, \.bitDepth,
         \.bitRate, \.artworkKey, \.availabilityRaw, \.isFavorite]
    }

    /// Everything but the two tag records, the fingerprint and the measurements.
    static var catalogProperties: [PartialKeyPath<Track>] {
        rowProperties + [\.sourceID, \.albumID, \.artistID, \.albumArtistName, \.genre, \.year, \.trackNumber, \.discNumber,
                         \.isCompilation, \.sortTitle, \.fileSize, \.playCount, \.lastPlayedAt, \.addedAt,
                         \.duplicateKey, \.isPreferredCopy, \.removalRequestedAt]
    }
}

extension Playlist {
    /// - Parameter links: in order.
    func catalogPlaylist(links: [CatalogPlaylist.Link]) -> CatalogPlaylist {
        CatalogPlaylist(id: id, name: name, createdAt: createdAt, isPinned: isPinned,
                        rules: rulesData.map { data in
                            // Rules from a newer version show no songs, and stay stored.
                            (try? JSONDecoder().decode(SmartRules.self, from: data)) ?? SmartRules(conditions: [], limit: 0)
                        },
                        links: links, isRemoved: removalRequestedAt != nil)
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
