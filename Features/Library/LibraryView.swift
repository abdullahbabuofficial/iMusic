import iMusicCore
import SwiftUI

/// Figma 08: the parts of the library with their counts, and what was added last.
struct LibraryView: View {
    private struct Contents: Sendable {
        var totals: LibraryTotals
        var folders: Int
        var recent: [AlbumRow]
    }

    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent<Contents, _, _>(isEmpty: { $0.totals.songs == 0 && $0.totals.playlists == 0 }) { store in
            Contents(totals: try await store.totals(), folders: try await store.sources().count { $0.kind != .mediaLibrary },
                     recent: Array(try await store.albums(sort: .recentlyAdded).prefix(8)))
        } content: { contents in
            List {
                let totals = contents.totals
                // Playlists without a song are still the person's own, so the way to them stays.
                if totals.songs == 0 { NoMusic().listRowSeparator(.hidden).libraryListRow() }
                line("Playlists", "music.note.list", totals.playlists, .playlists, "playlists")
                line("Favorites", "heart", totals.favorites, .favorites, "favorites")
                line("Artists", "music.microphone", totals.artists, .artists, "artists")
                line("Albums", "opticaldisc", totals.albums, .albums, "albums")
                line("Songs", "music.note", totals.songs, .songs, "songs")
                line("Folders", "folder", contents.folders, .folders, "folders")
                line("Genres", "tag", totals.genres, .genres, "genres")
                line("Formats", "waveform", totals.formats, .formats, "formats")
                if !contents.recent.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.s12) {
                        SectionHeader("Recently Added") { model.open(.recentlyAdded) }
                        CoverGrid(items: contents.recent) { AlbumLink(album: $0) }
                    }
                    .padding(.vertical, Spacing.s16)
                    .listRowSeparator(.hidden)
                    .libraryListRow()
                }
            }
            .libraryList()
        } empty: {
            NoMusic()
        }
        .navigationTitle("Library")
        .toolbar { AddMusicMenu() }
    }

    private func line(_ title: LocalizedStringResource, _ symbol: String, _ count: Int, _ route: Route, _ id: String) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: Spacing.s12) {
                Image(systemName: symbol).foregroundStyle(Color.accentDefault).frame(minWidth: 28).accessibilityHidden(true)
                Text(title).foregroundStyle(Color.labelPrimary)
                Spacer(minLength: Spacing.s8)
                Text(count, format: .number).foregroundStyle(Color.labelSecondary)
            }
            .typeStyle(.title3Regular)
            .frame(minHeight: 52)
        }
        .accessibilityIdentifier(AccessibilityID.library(id))
        .libraryListRow()
    }
}

/// The first thing a new person sees. Every way to add music starts here.
struct NoMusic: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        EmptyState(title: "No music yet", message: "Add files or link a folder to start. iMusic never changes or uploads your files.",
                   action: StateAction(title: "Add Files", systemImage: "plus", identifier: AccessibilityID.addFiles) { model.isPickingFiles = true },
                   second: StateAction(title: "Link a Folder", systemImage: "folder.badge.plus", identifier: AccessibilityID.linkFolder) { model.isPickingFolder = true })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(AccessibilityID.libraryEmpty)
    }
}

/// Figma 42.
struct AddMusicMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu("Add Music", systemImage: "plus") {
            Button("Add Files", systemImage: "doc.badge.plus") { model.isPickingFiles = true }
            Button("Link a Folder", systemImage: "folder.badge.plus") { model.isPickingFolder = true }
            Button("Songs from the Music App", systemImage: "music.note.house") { model.connectMusicApp() }
            Divider()
            Button("New Playlist", systemImage: "music.note.list") { model.sheet = .newPlaylist([]) }
            Button("Scan for New Songs", systemImage: "arrow.clockwise") { Task { await model.rescanAll() } }
        }
        .accessibilityIdentifier(AccessibilityID.addMusic)
    }
}
