import Foundation
import iMusicCore

enum AppTab: String, Hashable, CaseIterable { case listenNow, library, smart, search }

/// A screen that can be opened on top of a tab.
enum Route: Hashable {
    case playlists, favorites, artists, albums, songs, folders, genres, formats
    case recentlyAdded, onRepeat
    case album(UUID), artist(UUID), playlist(UUID), genre(String)
    case folder(source: UUID, path: String, name: String)
    case format(TrackCodec), smart(SmartCollection)
    case settings, sources, removedSongs, about
}

/// A sheet over the tabs or over the player.
enum AppSheet: Hashable, Identifiable {
    case info(UUID), editTags(UUID), addToPlaylist([UUID]), newPlaylist([UUID]), newSmartPlaylist, editRules(UUID)
    var id: Self { self }
}
