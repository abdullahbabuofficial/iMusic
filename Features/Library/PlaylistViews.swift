import iMusicCore
import SwiftUI

struct PlaylistsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.playlists()
        } content: { playlists in
            List(playlists) { playlist in
                NavigationLink(value: Route.playlist(playlist.id)) { PlaylistLine(playlist: playlist) }
                    .contextMenu { PlaylistActions(playlist: playlist) }
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash", role: .destructive) { model.deletePlaylist(playlist) }
                    }
                    .libraryListRow()
            }
            .libraryList()
        } empty: {
            EmptyState(title: "No playlists yet", message: "Put songs together in the order you like.", systemImage: "music.note.list",
                       action: StateAction(title: "New Playlist", systemImage: "plus") { model.sheet = .newPlaylist([]) })
        }
        .navigationTitle("Playlists")
        .toolbar { Button("New Playlist", systemImage: "plus") { model.sheet = .newPlaylist([]) } }
    }
}

struct PlaylistLine: View {
    let playlist: PlaylistRow

    var body: some View {
        HStack(spacing: Spacing.s12) {
            PlaylistCover(artworkKeys: playlist.coverKeys, title: playlist.name, cornerRadius: Radius.sm).frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: Spacing.s2) {
                HStack(spacing: Spacing.s4) {
                    Text(playlist.name).typeStyle(.bodyMedium).foregroundStyle(Color.labelPrimary)
                    if playlist.isPinned { Image(systemName: "pin.fill").typeStyle(.caption).foregroundStyle(Color.labelTertiary).accessibilityLabel("Pinned") }
                }
                Text(playlist.isSmart ? String(localized: "Smart · \(CountText.songs(playlist.songCount))") : CountText.songs(playlist.songCount))
                    .typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
            }
        }
        .frame(minHeight: 68)
        .accessibilityElement(children: .combine)
    }
}

/// Figma 49.
struct PlaylistActions: View {
    let playlist: PlaylistRow
    var rename: (() -> Void)?
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { withSongs { model.playNext($0) } }
        Button("Add to Up Next", systemImage: "text.append") { withSongs { model.addToEnd($0) } }
        Divider()
        Button(playlist.isPinned ? "Unpin" : "Pin to Top", systemImage: playlist.isPinned ? "pin.slash" : "pin") {
            Task { await model.attempt("This couldn’t be saved. Try again.") { try await $0.setPinned(!playlist.isPinned, playlist: playlist.id) } }
        }
        if playlist.isSmart { Button("Edit Rules", systemImage: "slider.horizontal.3") { model.sheet = .editRules(playlist.id) } }
        if let rename { Button("Rename", systemImage: "pencil", action: rename) }
        Button("Duplicate", systemImage: "plus.square.on.square") {
            Task {
                await model.attempt("The playlist couldn’t be copied. Try again.") {
                    _ = try await $0.duplicatePlaylist(playlist.id, named: String(localized: "\(playlist.name) copy"))
                }
            }
        }
        Divider()
        Button("Delete Playlist", systemImage: "trash", role: .destructive) { model.deletePlaylist(playlist) }
    }

    private func withSongs(_ action: @escaping ([UUID]) -> Void) {
        Task {
            guard let items = try? await model.store.playlist(playlist.id)?.items, !items.isEmpty else { return }
            action(items.map(\.song.id))
        }
    }
}

/// Figma 15 and 51. Drag a song to move it, swipe to take it out.
struct PlaylistView: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @State private var isRenaming = false
    @State private var name = ""

    var body: some View {
        LiveContent(isEmpty: { $0 == nil }) { [id] store in
            try await store.playlist(id)
        } content: { playlist in
            if let playlist { list(playlist) }
        } empty: {
            EmptyState(title: "This playlist was deleted", message: "Its songs are still in your library.", systemImage: "music.note.list")
        }
        .navigationBarTitleDisplayMode(.inline)
        .alert("Rename Playlist", isPresented: $isRenaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { save() }
        }
    }

    private func list(_ detail: PlaylistDetail) -> some View {
        let songs = detail.items.map(\.song), canEdit = !detail.playlist.isSmart
        return List {
            CoverHeader(title: detail.playlist.name, subtitle: detail.playlist.isSmart ? String(localized: "Smart playlist") : "",
                        detail: songs.isEmpty ? "" : "\(CountText.songs(songs.count)) · \(CountText.length(detail.playlist.duration))",
                        artworkKeys: detail.playlist.coverKeys, songs: songs)
            ForEach(detail.items) { item in
                // Out of this playlist only. A smart playlist fills itself, so there is nothing to take out.
                LibrarySongRow(song: item.song, removal: canEdit ? .playlist { remove([item.id]) } : .none) { model.play(songs, from: item.song) }
                    .deleteDisabled(!canEdit)
                    .moveDisabled(!canEdit)
            }
            .onDelete { places in
                remove(places.map { detail.items[$0].id })
            }
            .onMove { places, target in
                let items = places.map { detail.items[$0].id }
                let before = target < detail.items.count ? detail.items[target].id : nil
                Task { await model.attempt("The song couldn’t be moved. Try again.") { try await $0.moveItems(items, before: before, inPlaylist: id) } }
            }
            if songs.isEmpty {
                EmptyState(title: "No songs yet", message: "Use “Add to Playlist” in the menu of any song or album.", systemImage: "music.note.list")
                    .listRowSeparator(.hidden)
                    .libraryListRow()
            }
        }
        .coverLight(detail.playlist.coverKeys.first, title: detail.playlist.name)
        .libraryList()
        .navigationTitle(detail.playlist.name)
        .toolbar {
            if canEdit && !songs.isEmpty { EditButton() }
            Menu("More", systemImage: "ellipsis") {
                PlaylistActions(playlist: detail.playlist) {
                    name = detail.playlist.name
                    isRenaming = true
                }
            }
        }
    }

    private func save() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        Task { await model.attempt("The playlist couldn’t be renamed. Try again.") { try await $0.renamePlaylist(id, to: name) } }
    }

    private func remove(_ items: [PlaylistItem.ID]) {
        Task { await model.attempt("The song couldn’t be taken out. Try again.") { try await $0.removeItems(items, fromPlaylist: id) } }
    }
}

/// Figma 50.
struct NewPlaylistView: View {
    let songs: [UUID]
    @State private var name = ""
    @State private var isSaving = false
    @FocusState private var isFocused: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            TextField("Playlist name", text: $name)
                .focused($isFocused)
                .submitLabel(.done)
                .onSubmit(save)
                .accessibilityIdentifier(AccessibilityID.newPlaylistName)
            if !songs.isEmpty { Text("With \(CountText.songs(songs.count))").foregroundStyle(Color.labelSecondary) }
        }
        .navigationTitle("New Playlist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create", action: save).disabled(trimmed.isEmpty || isSaving).accessibilityIdentifier(AccessibilityID.newPlaylistSave)
            }
        }
        .onAppear { isFocused = true }
        .presentationDetents([.medium])
    }

    private func save() {
        guard !trimmed.isEmpty, !isSaving else { return }
        isSaving = true // a second tap, or Done and then Create, must not make a second playlist
        Task {
            defer { isSaving = false }
            do {
                let id = try await model.store.createPlaylist(trimmed, songs: songs)
                model.sheet = nil // also when this screen was opened from Add to Playlist
                if songs.isEmpty { model.open(.playlist(id)) } else { model.show(.init(title: "Added to \(trimmed)")) }
            } catch {
                model.notice = "The playlist couldn’t be saved. Try again."
            }
        }
    }
}

/// Figma 16.
struct AddToPlaylistView: View {
    let songs: [UUID]
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LiveContent { store in
            try await store.playlists().filter { !$0.isSmart }
        } content: { playlists in
            List {
                NavigationLink { NewPlaylistView(songs: songs) } label: {
                    Label("New Playlist", systemImage: "plus").typeStyle(.bodyMedium).foregroundStyle(Color.accentDefault).frame(minHeight: 52)
                }
                .accessibilityIdentifier(AccessibilityID.newPlaylist)
                .libraryListRow()
                ForEach(playlists) { playlist in
                    Button { add(to: playlist) } label: { PlaylistLine(playlist: playlist).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
                        .buttonStyle(.pressable)
                        .libraryListRow()
                }
            }
            .libraryList()
        } empty: {
            EmptyView()
        }
        .navigationTitle("Add to Playlist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }

    private func add(to playlist: PlaylistRow) {
        Task {
            guard let result = try? await model.store.addSongs(songs, toPlaylist: playlist.id) else {
                model.notice = "The songs couldn’t be added. Try again."
                return
            }
            dismiss()
            model.show(.init(title: result.added == 0 ? "Already in \(playlist.name)" : "Added to \(playlist.name)"))
        }
    }
}
