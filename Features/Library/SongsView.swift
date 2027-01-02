import iMusicCore
import SwiftUI

/// Every song, or the songs that fit one filter. Used for Songs, Favorites and each format.
struct SongsView: View {
    private enum Choice: Hashable, CaseIterable { case all, hiRes, lossless, favorites, onThisPhone }

    private let title: Text
    private let isMain: Bool
    private let fixed: SongFilter
    private let emptyText: LocalizedStringResource
    @State private var order = SongQuery.Order.title
    @State private var choice = ProcessInfo.processInfo.environment["CHIP"] == "other" ? Choice.lossless : .all

    init(title: LocalizedStringResource, fixed: SongFilter = SongFilter(), emptyText: LocalizedStringResource) {
        self.title = Text(title)
        self.fixed = fixed
        self.emptyText = emptyText
        isMain = fixed == SongFilter()
    }

    init(verbatim title: String, fixed: SongFilter, emptyText: LocalizedStringResource) {
        self.title = Text(verbatim: title)
        self.fixed = fixed
        self.emptyText = emptyText
        isMain = false
    }

    private var query: SongQuery {
        var filter = fixed
        switch choice {
        case .all: break
        case .hiRes: filter.isHiRes = true
        case .lossless: filter.isLossless = true
        case .favorites: filter.isFavorite = true
        case .onThisPhone: filter.isAvailable = true
        }
        // A format lists every copy, as the Formats screen counts them: also the MP3 of a song that is there as FLAC.
        return SongQuery(order: order, mergesDuplicates: fixed.codec == nil, filter: filter)
    }

    var body: some View {
        LiveContent(key: AnyHashable([AnyHashable(order), AnyHashable(choice)])) { [query] store in
            try await store.songs(query)
        } content: { songs in
            List {
                if !songs.isEmpty { ListHeader(songs: songs) }
                if isMain { chips.listRowSeparator(.hidden).libraryListRow() }
                SongRows(songs: songs)
                if songs.isEmpty {
                    EmptyState(title: "No songs here", message: choice == .all ? emptyText : "No song fits this filter.")
                        .listRowSeparator(.hidden)
                        .libraryListRow()
                } else {
                    Text("\(CountText.songs(songs.count)), \(CountText.length(songs.reduce(0) { $0 + $1.duration }))")
                        .typeStyle(.footnote)
                        .foregroundStyle(Color.labelSecondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .listRowSeparator(.hidden)
                        .libraryListRow()
                }
            }
            .libraryList()
            .accessibilityIdentifier(AccessibilityID.libraryList)
        } empty: {
            EmptyView()
        }
        .navigationTitle(title)
        .toolbar {
            Menu("Sort", systemImage: "arrow.up.arrow.down") {
                Picker("Sort", selection: $order) {
                    Text("Title").tag(SongQuery.Order.title)
                    Text("Artist").tag(SongQuery.Order.artist)
                    Text("Album").tag(SongQuery.Order.album)
                    Text("Recently Added").tag(SongQuery.Order.recentlyAdded)
                    Text("Most Played").tag(SongQuery.Order.mostPlayed)
                }
            }
        }
    }

    private var chips: some View {
        FilterChips(options: [
            .init(id: Choice.all, title: ProcessInfo.processInfo.environment["CHIP"] == "long" ? "All of them" : "All"), .init(id: .hiRes, title: "Hi-Res"), .init(id: .lossless, title: "Lossless"),
            .init(id: .favorites, title: "Favorites"), .init(id: .onThisPhone, title: "Can play now"),
        ], selection: $choice)
        .padding(.vertical, Spacing.s8)
    }
}

/// Figma 66: what was played most in the last month.
struct OnRepeatView: View {
    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.onRepeat().map(\.song)
        } content: { songs in
            List {
                ListHeader(songs: songs)
                SongRows(songs: songs)
            }
            .libraryList()
        } empty: {
            EmptyState(title: "Nothing on repeat yet", message: "Songs you play often in the last 30 days appear here.", systemImage: "repeat")
        }
        .navigationTitle("On Repeat")
    }
}
