import iMusicCore
import SwiftUI

/// Figma 17: every place the music comes from.
struct FoldersView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.storage().filter { $0.kind != .mediaLibrary }
        } content: { sources in
            List(sources) { source in
                NavigationLink(value: Route.folder(source: source.id, path: "", name: source.displayName)) {
                    FolderLine(name: source.displayName, detail: source.detail,
                               symbol: source.kind == .imported ? "iphone" : source.isConnected ? "folder" : "folder.badge.questionmark",
                               isWarning: !source.isConnected)
                }
                .libraryListRow()
            }
            .libraryList()
        } empty: {
            EmptyState(title: "No folders", message: "Link a folder from Files, a drive or iCloud. Its songs stay where they are.", systemImage: "folder",
                       action: StateAction(title: "Link a Folder", systemImage: "folder.badge.plus") { model.isPickingFolder = true })
        }
        .navigationTitle("Folders")
        .toolbar { Button("Link a Folder", systemImage: "folder.badge.plus") { model.isPickingFolder = true } }
    }
}

extension SourceUsage {
    var displayName: String {
        switch kind {
        case .imported: String(localized: "On My iPhone")
        case .mediaLibrary: String(localized: "Music App")
        case .linkedFolder: name
        }
    }
    var detail: String {
        guard isConnected else { return String(localized: "Not connected. Songs stay in your library.") }
        let size = size > 0 ? CountText.size(size) : ""
        return [CountText.songs(songCount), size].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct FolderLine: View {
    let name: String
    let detail: String
    var symbol = "folder"
    var isWarning = false

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Image(systemName: symbol)
                .typeStyle(.title3)
                .foregroundStyle(isWarning ? Color.statusWarning : .accentDefault)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).typeStyle(.bodyMedium).foregroundStyle(Color.labelPrimary)
                Text(detail).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
            }
        }
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }
}

/// Figma 18.
struct FolderView: View {
    let source: UUID
    let path: String
    let name: String
    @Environment(AppModel.self) private var model

    var body: some View {
        LiveContent(isEmpty: { $0.songCount == 0 }) { [path, source] store in
            try await store.folder(path, in: source)
        } content: { folder in
            List {
                PlayShuffleButtons { play(shuffled: false) } onShuffle: { play(shuffled: true) }
                    .padding(.vertical, Spacing.s8)
                    .listRowSeparator(.hidden)
                    .libraryListRow()
                ForEach(folder.folders) { inner in
                    NavigationLink(value: Route.folder(source: source, path: inner.path, name: inner.name)) {
                        FolderLine(name: inner.name, detail: CountText.songs(inner.songCount))
                    }
                    .libraryListRow()
                }
                SongRows(songs: folder.songs)
            }
            .libraryList()
        } empty: {
            EmptyState(title: "No songs in this folder", message: "Add songs to it, then scan for new songs.", systemImage: "folder",
                       action: StateAction(title: "Scan for New Songs", systemImage: "arrow.clockwise") { Task { await model.rescanAll() } })
        }
        .navigationTitle(name)
    }

    /// With everything in the folders inside it.
    private func play(shuffled: Bool) {
        Task {
            guard let songs = try? await model.store.songIDs(inFolder: path, of: source), !songs.isEmpty else { return }
            model.player.play(songs, shuffled: shuffled)
        }
    }
}

/// Figma 19.
struct FormatsView: View {
    var body: some View {
        LiveContent(isEmpty: { $0.isEmpty }) { store in
            try await store.formats()
        } content: { formats in
            List(formats) { format in
                NavigationLink(value: Route.format(format.codec)) {
                    FolderLine(name: format.codec == .other ? String(localized: "Other") : format.codec.rawValue.uppercased(), detail: detail(format), symbol: "waveform")
                }
                .libraryListRow()
            }
            .libraryList()
        } empty: {
            EmptyState(title: "No formats", message: "Add music to see which formats you have.", systemImage: "waveform")
        }
        .navigationTitle("Formats")
    }

    private func detail(_ format: FormatRow) -> String {
        [CountText.songs(format.songCount),
         format.hiResCount > 0 ? String(localized: "\(format.hiResCount) Hi-Res") : "",
         format.size > 0 ? CountText.size(format.size) : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
