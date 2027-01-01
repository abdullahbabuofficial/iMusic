import Foundation
@testable import iMusicCore

func song(
    _ title: String, artist: String = "Nora Vale", album: String = "Tidal Memory", genre: String = "Ambient",
    number: Int? = nil, duration: Double = 240, codec: AudioCodec = .flac, rate: Double = 44_100,
    plays: Int = 0, lastPlayed: Date? = nil, added: Date = .base, year: Int? = nil,
    favorite: Bool = false, availability: Availability = .ready
) -> TrackFacts {
    TrackFacts(title: title, artist: artist, album: album, genre: genre, year: year, trackNumber: number,
               duration: duration, format: AudioFormat(codec: codec, sampleRate: rate),
               availability: availability, isFavorite: favorite, playCount: plays,
               lastPlayedAt: lastPlayed, addedAt: added)
}
