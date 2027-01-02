import iMusicCore
import SwiftUI

extension SmartCollection {
    var title: LocalizedStringResource {
        switch self {
        case .hiResOnly: "Hi-Res Only"
        case .neverPlayed: "Never Played"
        case .addedThisMonth: "Added This Month"
        case .forgottenFavorites: "Forgotten Favorites"
        case .overTenMinutes: "Over 10 Minutes"
        case .missingArtwork: "Missing Artwork"
        }
    }
    var symbol: String {
        switch self {
        case .hiResOnly: "waveform"
        case .neverPlayed: "music.note"
        case .addedThisMonth: "square.and.arrow.down"
        case .forgottenFavorites: "heart"
        case .overTenMinutes: "clock"
        case .missingArtwork: "photo"
        }
    }
}

/// Figma 25: stations and collections made from the files on this iPhone.
struct SmartView: View {
    private struct Contents: Sendable {
        var hasMusic: Bool
        var stations: [StationRow]
        var collections: [SmartCollectionRow]
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    var body: some View {
        LiveContent<Contents, _, _>(loading: .cards(columns: 2), isEmpty: { !$0.hasMusic }) { store in
            Contents(hasMusic: try await store.songCount() > 0, stations: try await store.stations(), collections: try await store.smartCollections())
        } content: { contents in
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s24) {
                    VStack(alignment: .leading, spacing: Spacing.s12) {
                        SectionHeader("Stations from your files").padding(.horizontal, Spacing.s20)
                        if contents.stations.isEmpty {
                            Text("A station needs 25 songs by one artist or in one style. Add more music to start one.")
                                .typeStyle(.body).foregroundStyle(Color.labelSecondary).padding(.horizontal, Spacing.s20)
                        } else {
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: Spacing.s12) { ForEach(contents.stations) { StationCard(station: $0) } }
                            }
                            .scrollIndicators(.hidden)
                            .contentMargins(.horizontal, Spacing.s20, for: .scrollContent)
                        }
                    }
                    VStack(alignment: .leading, spacing: Spacing.s12) {
                        SectionHeader("Smart collections")
                        let columns = LibraryGrid.columns(width: width, isLargeText: typeSize.isAccessibilitySize)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.s12), count: columns), spacing: Spacing.s12) {
                            ForEach(contents.collections) { CollectionCard(row: $0) }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    }
                    .padding(.horizontal, Spacing.s20)
                }
                .padding(.vertical, Spacing.s16)
            }
        } empty: {
            NoMusic()
        }
        .navigationTitle("Smart")
        .toolbar {
            Button("New Smart Playlist", systemImage: "plus") { model.sheet = .newSmartPlaylist }
                .accessibilityIdentifier(AccessibilityID.newSmartPlaylist)
        }
    }
}

private struct StationCard: View {
    let station: StationRow
    @State private var light: RGBA?
    @Environment(AppModel.self) private var model
    @Environment(\.artworkLoader) private var loader

    private var kind: LocalizedStringResource {
        switch station.seed {
        case .artist: "Artist station"
        case .genres: "Style station"
        }
    }

    var body: some View {
        Button(action: play) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: Spacing.s2) {
                    Text(station.name).typeStyle(.title3).lineLimit(2)
                    Text(kind).typeStyle(.footnote).opacity(0.85)
                }
                Spacer()
                Image(systemName: "play.fill").foregroundStyle(.black).frame(width: 40, height: 40).background(.white, in: .circle).accessibilityHidden(true)
            }
            .foregroundStyle(Color.labelOnArt)
            .multilineTextAlignment(.leading)
            .padding(Spacing.s16)
            .frame(width: 236, alignment: .bottom)
            .frame(minHeight: 180, alignment: .bottom)
            .background {
                let glow = light.map(GlowColors.init) ?? .neutral
                LinearGradient(colors: [glow.top.color, glow.bottom.color], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: Radius.lg, style: .continuous))
            .elevation(.card)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isButton, .startsMediaSession])
        .task(id: station.coverKeys.first) { light = if let key = station.coverKeys.first { await loader.mainColor(key) } else { nil } }
    }

    private func play() {
        Task {
            switch try? await model.store.station(station.seed) {
            case .ready(let songs): model.player.play(songs, shuffled: false)
            case .notEnough(let have, let need): model.notice = "This station needs \(need) songs. You have \(have)."
            case nil: model.notice = "The station couldn’t be started. Try again."
            }
        }
    }
}

private struct CollectionCard: View {
    let row: SmartCollectionRow

    var body: some View {
        NavigationLink(value: Route.smart(row.collection)) {
            VStack(alignment: .leading, spacing: Spacing.s4) {
                Text(row.collection.title).typeStyle(.subheadStrong).foregroundStyle(Color.labelPrimary)
                Text(CountText.songs(row.songCount)).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
                Spacer(minLength: Spacing.s12)
                HStack(alignment: .bottom) {
                    Image(systemName: row.collection.symbol).foregroundStyle(Color.labelSecondary)
                    Spacer()
                    HStack(spacing: -Spacing.s12) {
                        ForEach(row.coverKeys.prefix(2), id: \.self) { ArtworkView(key: $0, title: "", cornerRadius: Radius.sm).frame(width: 46, height: 46) }
                    }
                }
                .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(Spacing.s12)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(Color.bgCard, in: .rect(cornerRadius: Radius.lg, style: .continuous))
            .elevation(.card)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
    }
}

/// Figma 67.
struct SmartCollectionView: View {
    let collection: SmartCollection

    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { [collection] store in
            try await store.songs(in: collection)
        } content: { songs in
            List {
                ListHeader(songs: songs)
                SongRows(songs: songs)
            }
            .libraryList()
        } empty: {
            EmptyState(title: "Nothing here now", message: "Songs appear here by themselves when they fit.", systemImage: collection.symbol)
        }
        .navigationTitle(Text(collection.title))
    }
}
