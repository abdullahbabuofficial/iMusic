import iMusicCore
import SwiftUI

/// Figma 22 to 24. Searches the library on this iPhone, also in Bangla and without accents.
struct SearchView: View {
    @State private var text = ""
    @State private var state = ScreenState<SearchResults>.loading
    @State private var attempt = 0
    @AppStorage(SettingKey.recentSearches) private var saved = ""
    @Environment(AppModel.self) private var model

    private var recent: [String] { saved.split(separator: "\n").map(String.init) }
    private var wanted: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if wanted.isEmpty {
                if !recent.isEmpty {
                    HStack {
                        SectionHeader("Recent searches")
                        Button("Clear") { saved = "" }.typeStyle(.subhead).foregroundStyle(Color.accentDefault).buttonStyle(.borderless)
                    }
                    .listRowSeparator(.hidden)
                    .libraryListRow()
                    ForEach(recent, id: \.self) { word in
                        Button { text = word } label: {
                            Label(word, systemImage: "clock").typeStyle(.body).foregroundStyle(Color.labelPrimary)
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        }
                        .libraryListRow()
                    }
                }
            } else if case .ready(let results) = state {
                list(results)
            }
        }
        .libraryList()
        .overlay {
            if wanted.isEmpty && recent.isEmpty {
                EmptyState(title: "Search your library", message: "Find songs, albums, artists and playlists.", systemImage: "magnifyingglass")
            } else if !wanted.isEmpty {
                switch state {
                case .loading: ProgressView().accessibilityLabel("Searching")
                case .empty: EmptyState(title: "No results for “\(wanted)”", message: "Check the spelling, or try part of the name.", systemImage: "magnifyingglass")
                case .failed: ErrorState(title: "The search didn’t work", message: "Your music is safe.") { attempt += 1 }
                case .ready: EmptyView()
                }
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, prompt: "Songs, albums, artists")
        .autocorrectionDisabled()
        .onSubmit(of: .search, remember)
        .task(id: Request(words: wanted, attempt: attempt)) { await follow(wanted) }
    }

    private struct Request: Equatable {
        var words: String
        var attempt: Int
    }

    /// Searches, and again when the library changes: a favorite, an edit, or a song that was removed here.
    private func follow(_ words: String) async {
        guard !words.isEmpty else { return state = .loading }
        if case .failed = state { state = .loading }
        try? await Task.sleep(for: .milliseconds(120)) // while the person is still typing
        guard !Task.isCancelled else { return }
        let changes = await model.store.changes(latestOnly: true)
        await search(words)
        for await _ in changes {
            if Task.isCancelled { return }
            await search(words)
            try? await Task.sleep(for: .milliseconds(500)) // a scan sends many changes
        }
    }

    private func search(_ words: String) async {
        do {
            let found = try await model.store.search(words)
            if !Task.isCancelled { state = found.isEmpty ? .empty : .ready(found) }
        } catch {
            if !Task.isCancelled { state = .failed(.interrupted) }
        }
    }

    @ViewBuilder private func list(_ results: SearchResults) -> some View {
        switch results.best {
        case .artist(let artist): header("Best Match"); ArtistLink(artist: artist)
        case .album(let album): header("Best Match"); albumLine(album)
        case .playlist(let playlist): header("Best Match"); NavigationLink(value: Route.playlist(playlist.id)) { PlaylistLine(playlist: playlist) }.libraryListRow()
        case .song(let song): header("Best Match"); LibrarySongRow(song: song) { play(results.songs, song) }
        case nil: EmptyView()
        }
        // The best match is not shown a second time.
        let songs = results.songs.filter { results.best != .song($0) }
        if !songs.isEmpty {
            header("Songs")
            ForEach(songs) { song in LibrarySongRow(song: song) { play(results.songs, song) } }
        }
        let albums = results.albums.filter { results.best != .album($0) }
        if !albums.isEmpty {
            header("Albums")
            ForEach(albums) { albumLine($0) }
        }
        let artists = results.artists.filter { results.best != .artist($0) }
        if !artists.isEmpty {
            header("Artists")
            ForEach(artists) { ArtistLink(artist: $0) }
        }
        let playlists = results.playlists.filter { results.best != .playlist($0) }
        if !playlists.isEmpty {
            header("Playlists")
            ForEach(playlists) { playlist in NavigationLink(value: Route.playlist(playlist.id)) { PlaylistLine(playlist: playlist) }.libraryListRow() }
        }
    }

    private func header(_ title: LocalizedStringResource) -> some View {
        SectionHeader(title).padding(.top, Spacing.s16).listRowSeparator(.hidden).libraryListRow()
    }

    private func albumLine(_ album: AlbumRow) -> some View {
        NavigationLink(value: Route.album(album.id)) {
            HStack(spacing: Spacing.s12) {
                ArtworkView(key: album.artworkKey, title: album.title, cornerRadius: Radius.sm).frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 0) {
                    Text(album.title).typeStyle(.bodyMedium).foregroundStyle(Color.labelPrimary)
                    Text(CountText.artist(album.artist)).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
                }
            }
            .frame(minHeight: 68)
            .accessibilityElement(children: .combine)
        }
        .libraryListRow()
    }

    private func play(_ songs: [TrackRow], _ song: TrackRow) {
        remember()
        model.play(songs.contains(song) ? songs : [song], from: song)
    }

    private func remember() {
        guard !wanted.isEmpty else { return }
        saved = ([wanted] + recent.filter { $0.caseInsensitiveCompare(wanted) != .orderedSame }).prefix(8).joined(separator: "\n")
    }
}
