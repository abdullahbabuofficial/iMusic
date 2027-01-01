import iMusicCore
import SwiftUI

struct ArtistsView: View {
    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.artists()
        } content: { artists in
            List(artists) { ArtistLink(artist: $0) }.libraryList()
        } empty: {
            EmptyState(title: "No artists", message: "Songs with an artist in their tags appear here.", systemImage: "music.microphone")
        }
        .navigationTitle("Artists")
    }
}

struct ArtistLink: View {
    let artist: iMusicCore.ArtistRow

    var body: some View {
        NavigationLink(value: Route.artist(artist.id)) {
            ArtistCell(name: artist.name, detail: "\(CountText.albums(artist.albumCount)), \(CountText.songs(artist.songCount))", artworkKey: artist.artworkKey)
                .frame(minHeight: 60)
        }
        .libraryListRow()
    }
}

/// Figma 13.
struct ArtistView: View {
    let id: UUID
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent(isEmpty: { $0 == nil }) { [id] store in
            try await store.artist(id)
        } content: { artist in
            if let artist { list(artist) }
        } empty: {
            EmptyState(title: "This artist is gone", message: "Their songs were removed from the library.", systemImage: "music.microphone")
        }
    }

    private func list(_ detail: ArtistDetail) -> some View {
        List {
            PlayShuffleButtons {
                model.player.play(detail.songIDs, shuffled: false)
            } onShuffle: {
                model.player.play(detail.songIDs, shuffled: true)
            }
            .padding(.vertical, Spacing.s8)
            .listRowSeparator(.hidden)
            .libraryListRow()
            if !detail.mostPlayed.isEmpty {
                header("Most Played")
                SongRows(songs: detail.mostPlayed)
            }
            grid("Albums", detail.albums)
            grid("Appears On", detail.appearsOn)
            if !detail.looseSongs.isEmpty {
                header("Songs")
                SongRows(songs: detail.looseSongs)
            }
        }
        .libraryList()
        .navigationTitle(detail.artist.name)
    }

    private func header(_ title: LocalizedStringResource) -> some View {
        SectionHeader(title).padding(.top, Spacing.s16).listRowSeparator(.hidden).libraryListRow()
    }

    @ViewBuilder private func grid(_ title: LocalizedStringResource, _ albums: [AlbumRow]) -> some View {
        if !albums.isEmpty {
            header(title)
            CoverGrid(items: albums) { AlbumLink(album: $0) }
                .padding(.vertical, Spacing.s8)
                .listRowSeparator(.hidden)
                .libraryListRow()
        }
    }
}

struct GenresView: View {
    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.genres()
        } content: { genres in
            List(genres) { genre in
                NavigationLink(value: Route.genre(genre.id)) {
                    ArtistCell(name: genre.name.isEmpty ? String(localized: "No Genre") : genre.name,
                               detail: "\(CountText.songs(genre.songCount)), \(CountText.albums(genre.albumCount))", artworkKey: genre.artworkKey)
                        .frame(minHeight: 60)
                }
                .libraryListRow()
            }
            .libraryList()
        } empty: {
            EmptyState(title: "No genres", message: "Songs with a genre in their tags appear here.", systemImage: "tag")
        }
        .navigationTitle("Genres")
    }
}

/// Figma 46.
struct GenreView: View {
    let id: String

    var body: some View {
        LiveContent(isEmpty: { $0 == nil }) { [id] store in
            try await store.genre(id)
        } content: { genre in
            if let genre {
                List {
                    ListHeader(songs: genre.songs)
                    if !genre.albums.isEmpty {
                        SectionHeader("Albums").padding(.top, Spacing.s8).listRowSeparator(.hidden).libraryListRow()
                        CoverGrid(items: genre.albums) { AlbumLink(album: $0) }
                            .padding(.vertical, Spacing.s8).listRowSeparator(.hidden).libraryListRow()
                    }
                    SectionHeader("Songs").padding(.top, Spacing.s16).listRowSeparator(.hidden).libraryListRow()
                    SongRows(songs: genre.songs)
                }
                .libraryList()
                .navigationTitle(genre.genre.name.isEmpty ? String(localized: "No Genre") : genre.genre.name)
            }
        } empty: {
            EmptyState(title: "This genre is gone", message: "Its songs were removed or have another genre now.", systemImage: "tag")
        }
    }
}
