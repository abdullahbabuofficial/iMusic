import Foundation
import iMusicCore

/// What VoiceOver says. Kept apart from the views so tests can read it.
enum SpokenText {
    /// "Undertow, Nora Vale, Lossless". Empty parts are left out.
    static func label(_ parts: String?...) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func song(_ song: SongRowContent) -> String {
        label(song.title, song.artist, song.badge?.name)
    }

    static func state(_ song: SongRowContent) -> String {
        let playback: String? = switch song.playback {
        case .none: nil
        case .playing: String(localized: "Playing")
        case .paused: String(localized: "Paused")
        }
        return label(song.problem, playback, song.isFavorite ? String(localized: "Favorite") : nil)
    }
}

extension FormatBadge {
    /// Hi-Res, Lossless, AAC. Empty for a format without a name people know.
    var name: String {
        switch self {
        case .hiRes: String(localized: "Hi-Res")
        case .lossless: String(localized: "Lossless")
        case .compressed(.other): ""
        case .compressed(let codec): codec.rawValue.uppercased()
        }
    }
}

extension Availability {
    /// Why a song can't play, in a few words. Nil when it can.
    var problem: String? {
        switch self {
        case .ready: nil
        case .notDownloaded: String(localized: "In iCloud, not on this iPhone")
        case .sourceMissing: String(localized: "Folder not connected")
        case .damaged: String(localized: "This file is damaged")
        case .unsupported: String(localized: "iPhone can’t play this format")
        case .copyProtected: String(localized: "Copy protected")
        }
    }
}

/// Everything a song row shows.
struct SongRowContent: Hashable, Sendable {
    enum Playback: Hashable, Sendable { case none, playing, paused }

    var title: String
    var artist: String
    var badge: FormatBadge?
    var artworkKey: String?
    var isFavorite = false
    var playback = Playback.none
    /// Shown in place of the artist when the song can't play.
    var problem: String?

    init(title: String, artist: String, badge: FormatBadge? = nil, artworkKey: String? = nil,
         isFavorite: Bool = false, playback: Playback = .none, problem: String? = nil) {
        self.title = title
        self.artist = artist
        self.badge = badge
        self.artworkKey = artworkKey
        self.isFavorite = isFavorite
        self.playback = playback
        self.problem = problem
    }

    init(_ track: TrackRow, playback: Playback = .none) {
        self.init(title: track.title, artist: track.artist, badge: track.badge, artworkKey: track.artworkKey,
                  isFavorite: track.isFavorite, playback: playback, problem: track.availability.problem)
    }
}
