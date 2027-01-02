import iMusicCore
import SwiftUI

/// A song of the library in a list: tap to play, swipe to queue or remove, and a menu with everything else.
struct LibrarySongRow: View {
    /// What the swipe to the left does. The menu can always remove from the library.
    enum Removal {
        case library, none
        case playlist(() -> Void)
    }

    let song: TrackRow
    var removal = Removal.library
    let play: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        SongRow(SongRowContent(song, playback: model.playback(of: song.id)), play: play) { SongActions(song: song, removeFromPlaylist: removeFromPlaylist) }
            .accessibilityIdentifier(AccessibilityID.songRow(song.fileName))
            .libraryListRow()
            .swipeActions(edge: .leading) {
                Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.playNext([song.id]) }
                    .tint(.accentFill)
            }
            .swipeActions(edge: .trailing) {
                switch removal {
                case .library:
                    Button("Remove", systemImage: "trash", role: .destructive) { model.remove(song) }
                        .accessibilityIdentifier(AccessibilityID.removeSong)
                case .playlist(let remove):
                    Button("Remove", systemImage: "minus.circle", role: .destructive, action: remove)
                        .accessibilityIdentifier(AccessibilityID.removeFromPlaylist)
                case .none: EmptyView()
                }
            }
    }

    private var removeFromPlaylist: (() -> Void)? { if case .playlist(let remove) = removal { remove } else { nil } }
}

/// Songs that play one after the other.
struct SongRows: View {
    let songs: [TrackRow]
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(songs) { song in LibrarySongRow(song: song) { model.play(songs, from: song) } }
    }
}

/// Play and Shuffle, above a list.
struct ListHeader: View {
    let songs: [TrackRow]
    @Environment(AppModel.self) private var model

    var body: some View {
        PlayShuffleButtons {
            model.player.play(songs, shuffled: false)
        } onShuffle: {
            model.player.play(songs, shuffled: true)
        }
        .padding(.vertical, Spacing.s8)
        .listRowSeparator(.hidden)
        .libraryListRow()
    }
}

/// The song menu of Figma 20, the same in every list and in the player.
struct SongActions: View {
    let song: TrackRow
    var inPlayer = false
    var removeFromPlaylist: (() -> Void)?
    @Environment(AppModel.self) private var model

    var body: some View {
        if !inPlayer {
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { model.playNext([song.id]) }
            Button("Add to Up Next", systemImage: "text.append") { model.addToEnd([song.id]) }
        }
        Button("Add to Playlist…", systemImage: "music.note.list") { model.sheet = .addToPlaylist([song.id]) }
            .accessibilityIdentifier(AccessibilityID.addToPlaylist)
        Button(song.isFavorite ? "Remove from Favorites" : "Favorite", systemImage: song.isFavorite ? "heart.slash" : "heart") {
            model.setFavorite(!song.isFavorite, song.id)
        }
        Divider()
        Button("Go to Album", systemImage: "opticaldisc") { model.openAlbum(of: song.id) }
        Button("Go to Artist", systemImage: "music.microphone") { model.openArtist(of: song.id) }
        Button("Song Info", systemImage: "info.circle") { model.sheet = .info(song.id) }
        Button("Edit Tags", systemImage: "pencil") { model.sheet = .editTags(song.id) }
        if !inPlayer {
            Divider()
            if let removeFromPlaylist { Button("Remove from Playlist", systemImage: "minus.circle", action: removeFromPlaylist) }
            Button("Remove from Library", systemImage: "trash", role: .destructive) { model.remove(song) }
        }
    }
}

extension View {
    /// The look of every plain list of the library.
    func libraryList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).background(Color.bgPrimary)
    }
}

/// Texts that count things.
enum CountText {
    static func songs(_ count: Int) -> String { plain("^[\(count) song](inflect: true)") }
    static func albums(_ count: Int) -> String { plain("^[\(count) album](inflect: true)") }
    /// Lets the system choose "1 song" or "2 songs".
    private static func plain(_ text: String.LocalizationValue) -> String {
        String(AttributedString(localized: text).characters)
    }

    /// "1 hr 12 min".
    static func length(_ seconds: Double) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.hours, .minutes]
        return Duration.seconds(seconds.rounded()).formatted(.units(allowed: units, width: .abbreviated))
    }
    /// "3:48".
    static func time(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.time(pattern: seconds < 3_600 ? .minuteSecond : .hourMinuteSecond))
    }
    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
    static func artist(_ name: String) -> String { name.isEmpty ? String(localized: "Unknown Artist") : name }
}

/// Covers in columns that follow the width, never the device.
struct CoverGrid<Items: RandomAccessCollection, Cell: View>: View where Items.Element: Identifiable {
    let items: Items
    @ViewBuilder let cell: (Items.Element) -> Cell
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let count = LibraryGrid.columns(width: width, isLargeText: typeSize.isAccessibilitySize)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s16, alignment: .top), count: count), spacing: Spacing.s20) {
            ForEach(items) { cell($0) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// An album that opens when it is tapped.
struct AlbumLink: View {
    let album: AlbumRow
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink(value: Route.album(album.id)) {
            AlbumCard(title: album.title, subtitle: album.isCompilation && album.artist.isEmpty ? String(localized: "Various Artists") : CountText.artist(album.artist),
                      artworkKey: album.artworkKey, spokenDetail: CountText.songs(album.songCount))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(AccessibilityID.album(album.title))
        .navigationLinkIndicatorVisibility(.hidden) // a list adds an arrow beside every cover
        .contextMenu {
            Button("Play", systemImage: "play") { run { model.player.play($0, shuffled: false) } }
            Button("Shuffle", systemImage: "shuffle") { run { model.player.play($0, shuffled: true) } }
            Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { run { model.playNext($0) } }
            Button("Add to Up Next", systemImage: "text.append") { run { model.addToEnd($0) } }
            Button("Add to Playlist…", systemImage: "music.note.list") { run { model.sheet = .addToPlaylist($0) } }
        }
    }

    private func run(_ action: @escaping ([UUID]) -> Void) {
        Task {
            guard let songs = try? await model.store.album(album.id)?.songIDs, !songs.isEmpty else { return }
            action(songs)
        }
    }
}
