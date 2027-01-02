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
    @State private var choice = Choice.all
    @State private var isSelecting = false
    @State private var selection = SongSelection()
    @Environment(AppModel.self) private var model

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
                if !songs.isEmpty && !isSelecting { ListHeader(songs: songs) }
                if isMain { chips.listRowSeparator(.hidden).libraryListRow() }
                if isSelecting {
                    ForEach(songs) { song in
                        SelectableSongRow(song: SongRowContent(song, playback: model.playback(of: song.id)), isSelected: selection.contains(song.id)) {
                            selection.toggle(song.id)
                        }
                        .accessibilityIdentifier(AccessibilityID.songRow(song.fileName))
                        .libraryListRow()
                    }
                } else {
                    SongRows(songs: songs)
                }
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
            .safeAreaInset(edge: .bottom) { if isSelecting { bar(songs).padding(.horizontal, Spacing.s20).padding(.bottom, Spacing.s8) } }
            .toolbar { if isSelecting { selectingTools(songs) } else { tools(canSelect: !songs.isEmpty) } }
            // A filter or a scan can take marked songs out of the list.
            .onChange(of: isSelecting ? songs.map(\.id) : []) { _, shown in if isSelecting { selection.keep(only: shown) } }
        } empty: {
            EmptyView()
        }
        // Outside the list: when the songs can't be read, this is the only way back.
        .toolbar {
            if isSelecting {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isSelecting = false }.accessibilityIdentifier(AccessibilityID.selectDone)
                }
            }
        }
        .navigationTitle(isSelecting ? Text(selection.isEmpty ? "Select Songs" : "\(selection.count) selected") : title)
        .toolbarTitleDisplayMode(isSelecting ? .inline : .automatic)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbarVisibility(isSelecting ? .hidden : .automatic, for: .tabBar)
        .motion(.standard, value: isSelecting)
        .sensoryFeedback(.selection, trigger: selection)
    }

    @ToolbarContentBuilder private func tools(canSelect: Bool) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Select", systemImage: "checkmark.circle") {
                selection = SongSelection()
                isSelecting = true
            }
            .disabled(!canSelect)
            .accessibilityIdentifier(AccessibilityID.select)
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

    @ToolbarContentBuilder private func selectingTools(_ songs: [TrackRow]) -> some ToolbarContent {
        let shown = songs.map(\.id)
        ToolbarItem(placement: .topBarLeading) {
            Button(selection.hasAll(of: shown) ? "Deselect All" : "Select All") { selection.toggleAll(of: shown) }
                .disabled(songs.isEmpty)
                .accessibilityIdentifier(AccessibilityID.selectAll)
        }
    }

    /// Every action ends the selection: the marks have done their work.
    private func bar(_ songs: [TrackRow]) -> some View {
        let marked = songs.filter { selection.contains($0.id) }, ids = marked.map(\.id)
        let areFavorites = !marked.isEmpty && marked.allSatisfy(\.isFavorite)
        func action(_ id: String, _ title: LocalizedStringResource, _ image: String, isDestructive: Bool = false, _ work: @escaping () -> Void) -> SelectionBar.Action {
            SelectionBar.Action(id: id, title: title, systemImage: image, isDestructive: isDestructive) {
                isSelecting = false
                work()
            }
        }
        return SelectionBar(actions: [
            action(AccessibilityID.selectedPlayNext, "Play Next", "text.line.first.and.arrowtriangle.forward") { model.playNext(ids) },
            action(AccessibilityID.selectedAddToPlaylist, "Add to Playlist", "music.note.list") { model.sheet = .addToPlaylist(ids) },
            action(AccessibilityID.selectedFavorite, areFavorites ? "Unfavorite" : "Favorite", areFavorites ? "heart.slash" : "heart") { model.setFavorite(!areFavorites, ids) },
            action(AccessibilityID.selectedRemove, "Remove", "trash", isDestructive: true) { model.remove(marked) },
        ])
        .disabled(marked.isEmpty)
    }

    private var chips: some View {
        FilterChips(options: [
            .init(id: Choice.all, title: "All"), .init(id: .hiRes, title: "Hi-Res"), .init(id: .lossless, title: "Lossless"),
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
