import iMusicCore
import SwiftUI

/// Figma 05: go on where you stopped, what is new, and what you play most.
struct ListenNowView: View {
    private struct Contents: Sendable {
        var hasMusic: Bool
        var last: TrackRow?
        var recent: [AlbumRow]
        var onRepeat: [TrackRow]
        var pinned: [PlaylistRow]
        var newSongs: [TrackRow]
    }

    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent<Contents, _, _>(isEmpty: { !$0.hasMusic }) { store in
            let newest = try await store.songs(SongQuery(order: .recentlyAdded, limit: 6))
            return Contents(
                hasMusic: !newest.isEmpty, last: try await store.songs(SongQuery(order: .recentlyPlayed, limit: 1)).first,
                recent: Array(try await store.albums(sort: .recentlyAdded).prefix(12)),
                onRepeat: try await store.onRepeat(limit: 6).map(\.song),
                pinned: try await store.playlists().filter(\.isPinned), newSongs: newest
            )
        } content: { contents in
            List {
                ContinueCard(last: contents.last ?? contents.newSongs.first)
                    .padding(.vertical, Spacing.s8)
                    .listRowSeparator(.hidden)
                    .libraryListRow()
                if !contents.recent.isEmpty {
                    shelf("Recently Added", open: .recentlyAdded) {
                        ForEach(contents.recent) { AlbumLink(album: $0).modifier(ShelfCard()) }
                    }
                }
                if !contents.pinned.isEmpty {
                    shelf("Pinned Playlists", open: .playlists) {
                        ForEach(contents.pinned) { playlist in
                            NavigationLink(value: Route.playlist(playlist.id)) {
                                AlbumCard(title: playlist.name, subtitle: CountText.songs(playlist.songCount), mosaic: playlist.coverKeys)
                            }
                            .buttonStyle(.pressable)
                            .modifier(ShelfCard())
                        }
                    }
                }
                if contents.onRepeat.isEmpty {
                    header("New Songs", open: .songs)
                    SongRows(songs: contents.newSongs)
                } else {
                    header("On Repeat", open: .onRepeat)
                    SongRows(songs: contents.onRepeat)
                }
            }
            .libraryList()
            .accessibilityIdentifier(AccessibilityID.libraryList)
        } empty: {
            NoMusic()
        }
        .navigationTitle("Listen Now")
        .toolbar {
            Button("Settings", systemImage: "gearshape") { model.open(.settings) }
                .accessibilityIdentifier(AccessibilityID.settings)
        }
    }

    private func header(_ title: LocalizedStringResource, open route: Route) -> some View {
        SectionHeader(title) { model.open(route) }.padding(.top, Spacing.s16).listRowSeparator(.hidden).libraryListRow()
    }

    private func shelf<Cards: View>(_ title: LocalizedStringResource, open route: Route, @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s12) {
            SectionHeader(title) { model.open(route) }.padding(.horizontal, Spacing.s20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.s12, content: cards).scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, Spacing.s20, for: .scrollContent)
        }
        .padding(.top, Spacing.s16)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// A cover in a row that scrolls sideways. One card fills most of the width at the largest text sizes.
private struct ShelfCard: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View { content.frame(width: typeSize.isAccessibilitySize ? 300 : 156) }
}

/// The playing song, or the last one. Dark in both modes, in the light of its cover.
private struct ContinueCard: View {
    let last: TrackRow?
    @State private var light: RGBA?
    @Environment(AppModel.self) private var model
    @Environment(\.artworkLoader) private var loader
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let player = model.player
        if let song = player.current ?? last {
            let isCurrent = player.current != nil
            VStack(alignment: .leading, spacing: Spacing.s16) {
                HStack(spacing: Spacing.s16) {
                    if !typeSize.stacksRows {
                        ArtworkView(key: song.artworkKey, title: song.title).frame(width: 104, height: 104)
                    }
                    VStack(alignment: .leading, spacing: Spacing.s4) {
                        Text(isCurrent ? "Continue listening" : "Start with").typeStyle(.footnote).foregroundStyle(Color.labelOnArt.opacity(0.8))
                        Text(song.title).typeStyle(.title2).foregroundStyle(Color.labelOnArt).lineLimit(3)
                        Text(CountText.artist(song.artist)).typeStyle(.subhead).foregroundStyle(Color.labelOnArt.opacity(0.8)).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                HStack(alignment: .top, spacing: Spacing.s12) {
                    Button {
                        if isCurrent { player.toggle() } else { player.play([song], startingAt: 0, shuffled: false) }
                    } label: {
                        Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .foregroundStyle(.black)
                            .frame(width: 48, height: 48)
                            .background(.white, in: .circle)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(isCurrent && player.isPlaying ? "Pause" : "Play")
                    .accessibilityAddTraits(.startsMediaSession)
                    if isCurrent { LiveScrubber(song: song) }
                }
            }
            .padding(Spacing.s16)
            .background {
                let glow = light.map(GlowColors.init) ?? .neutral
                LinearGradient(colors: [glow.top.color, glow.bottom.color], startPoint: .topLeading, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: Radius.xl, style: .continuous))
            .elevation(.card)
            .environment(\.colorScheme, .dark)
            .task(id: song.artworkKey) { light = if let key = song.artworkKey { await loader.mainColor(key) } else { nil } }
        }
    }
}
