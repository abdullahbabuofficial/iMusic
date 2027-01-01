import iMusicCore
import SwiftUI

struct AlbumsView: View {
    var title: LocalizedStringResource = "Albums"
    @State var sort = AlbumSort.title

    var body: some View {
        LiveContent(key: AnyHashable(sort), loading: .cards(columns: 2), isEmpty: { $0.isEmpty }) { [sort] store in
            try await store.albums(sort: sort)
        } content: { albums in
            ScrollView {
                CoverGrid(items: albums) { AlbumLink(album: $0) }.padding(Spacing.s20)
            }
        } empty: {
            EmptyState(title: "No albums", message: "Songs with an album in their tags appear here.", systemImage: "opticaldisc")
        }
        .navigationTitle(Text(title))
        .toolbar {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort", selection: $sort) {
                    Text("Title").tag(AlbumSort.title)
                    Text("Artist").tag(AlbumSort.artist)
                    Text("Year").tag(AlbumSort.year)
                    Text("Recently Added").tag(AlbumSort.recentlyAdded)
                }
            }
        }
    }
}

/// Figma 11.
struct AlbumView: View {
    let id: UUID
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent(isEmpty: { $0 == nil }) { [id] store in
            try await store.album(id)
        } content: { album in
            if let album { list(album) }
        } empty: {
            EmptyState(title: "This album is gone", message: "Its songs were removed or moved to another album.", systemImage: "opticaldisc")
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func list(_ detail: AlbumDetail) -> some View {
        let songs = detail.discs.flatMap { $0.songs.map(\.row) }
        return List {
            CoverHeader(title: detail.album.title, subtitle: subtitle(detail.album), detail: facts(detail, songs),
                        badge: songs.allSatisfy { $0.badge == songs.first?.badge } ? songs.first?.badge : nil,
                        artworkKeys: detail.album.artworkKey.map { [$0] } ?? [],
                        openSubtitle: detail.album.artistID.map { artist in { model.open(.artist(artist)) } },
                        songs: songs)
            ForEach(detail.discs) { disc in
                if detail.discs.count > 1 {
                    SectionHeader("Disc \(disc.number)").padding(.top, Spacing.s16).libraryListRow()
                }
                ForEach(disc.songs) { song in
                    NumberedSongRow(number: song.number, song: song.row) { model.play(songs, from: song.row) }
                }
            }
            Text("\(CountText.songs(detail.album.songCount)), \(CountText.length(detail.album.duration))")
                .typeStyle(.footnote)
                .foregroundStyle(Color.labelSecondary)
                .frame(minHeight: 52)
                .listRowSeparator(.hidden)
                .libraryListRow()
        }
        .coverLight(detail.album.artworkKey, title: detail.album.title)
        .libraryList()
        .navigationTitle(detail.album.title)
    }

    private func subtitle(_ album: AlbumRow) -> String {
        album.isCompilation && album.artist.isEmpty ? String(localized: "Various Artists") : CountText.artist(album.artist)
    }

    private func facts(_ detail: AlbumDetail, _ songs: [TrackRow]) -> String {
        [detail.album.year.map { String($0) } ?? "", detail.genre].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The top of an album or playlist: cover in its own light, name, and Play and Shuffle.
struct CoverHeader: View {
    let title: String
    let subtitle: String
    let detail: String
    var badge: FormatBadge?
    let artworkKeys: [String]
    var openSubtitle: (() -> Void)?
    let songs: [TrackRow]

    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 224

    var body: some View {
        VStack(spacing: Spacing.s16) {
            PlaylistCover(artworkKeys: artworkKeys, title: title, cornerRadius: Radius.lg)
                .elevation(.artwork)
                .frame(maxWidth: min(side, 280))
                .accessibilityHidden(true)
            VStack(spacing: Spacing.s4) {
                Text(title).typeStyle(.title1).foregroundStyle(Color.labelPrimary).accessibilityAddTraits(.isHeader)
                if let openSubtitle {
                    Button(action: openSubtitle) { Text(subtitle).typeStyle(.title3Regular).foregroundStyle(Color.labelSecondary) }
                        .buttonStyle(.pressable)
                        .accessibilityHint("Opens the artist")
                } else if !subtitle.isEmpty {
                    Text(subtitle).typeStyle(.title3Regular).foregroundStyle(Color.labelSecondary)
                }
                HStack(spacing: Spacing.s8) {
                    if let badge { FormatBadgeView(badge: badge) }
                    if !detail.isEmpty { Text(detail).typeStyle(.footnote).foregroundStyle(Color.labelSecondary) }
                }
            }
            .multilineTextAlignment(.center)
            PlayShuffleButtonsFor(songs: songs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.s16)
        .listRowSeparator(.hidden)
        .libraryListRow()
    }
}

extension View {
    /// For a list that starts with a `CoverHeader`. Put it before `libraryList()`.
    func coverLight(_ artworkKey: String?, title: String) -> some View { modifier(CoverLight(artworkKey: artworkKey, title: title)) }
}

/// The light of the cover behind the top of the list and the bar. It moves with the list.
/// The name appears in the bar when the big one has gone.
private struct CoverLight: ViewModifier {
    let artworkKey: String?
    let title: String

    @State private var light: RGBA?
    @State private var scrolled: CGFloat = 0
    @Environment(\.artworkLoader) private var loader
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// The height of the light, and about where the name is.
    private let height: CGFloat = 520, nameEnds: CGFloat = 290

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { [height] in
                min(max($0.contentOffset.y + $0.contentInsets.top, 0), height)
            } action: { _, now in scrolled = now }
            .background(alignment: .top) {
                if let light, !reduceTransparency {
                    LinearGradient(colors: [light.color.opacity(0.36), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: height)
                        .offset(y: -scrolled)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).typeStyle(.headline).lineLimit(1)
                        .opacity(scrolled > nameEnds ? 1 : 0)
                        .motion(.quick, value: scrolled > nameEnds)
                        .accessibilityHidden(true) // the header says it
                }
            }
            .task(id: artworkKey) {
                light = if let artworkKey { await loader.mainColor(artworkKey) } else { nil }
            }
    }
}

private struct PlayShuffleButtonsFor: View {
    let songs: [TrackRow]
    @Environment(AppModel.self) private var model

    var body: some View {
        PlayShuffleButtons {
            model.player.play(songs, shuffled: false)
        } onShuffle: {
            model.player.play(songs, shuffled: true)
        }
        .disabled(songs.isEmpty)
        .frame(maxWidth: 480)
    }
}

/// A song on its album: number, name and length. The cover is already at the top.
struct NumberedSongRow: View {
    let number: Int?
    let song: TrackRow
    let play: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let playback = model.playback(of: song.id)
        HStack(spacing: Spacing.s12) {
            Button(action: play) {
                HStack(spacing: Spacing.s12) {
                    Group {
                        if playback != .none {
                            PlayingSymbol(isPlaying: playback == .playing).foregroundStyle(Color.accentDefault)
                        } else {
                            Text(number.map { String($0) } ?? "–").foregroundStyle(Color.labelSecondary)
                        }
                    }
                    .typeStyle(.body)
                    .frame(minWidth: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(song.title)
                            .typeStyle(playback == .none ? .bodyMedium : .bodyStrong)
                            .foregroundStyle(playback == .none ? Color.labelPrimary : .accentDefault)
                            .lineLimit(2)
                        if let problem = song.availability.problem {
                            Text(problem).typeStyle(.footnote).foregroundStyle(Color.statusWarning)
                        }
                    }
                    Spacer(minLength: Spacing.s8)
                    Text(CountText.time(song.duration)).typeStyle(.subhead).monospacedDigit().foregroundStyle(Color.labelSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            MoreMenu(actions: SongActions(song: song))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SpokenText.label(number.map { String($0) }, song.title, CountText.length(song.duration)))
        .accessibilityValue(SpokenText.state(SongRowContent(song, playback: playback)))
        .accessibilityAddTraits([.isButton, .startsMediaSession])
        .accessibilityAction { play() }
        .accessibilityActions { SongActions(song: song) }
        .accessibilityIdentifier(AccessibilityID.songRow(song.fileName))
        .contextMenu { SongActions(song: song) }
        .libraryListRow()
        .swipeActions(edge: .trailing) {
            Button("Remove", systemImage: "trash", role: .destructive) { model.remove(song) }
        }
    }
}
