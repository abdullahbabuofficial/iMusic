import iMusicCore
import SwiftUI

/// Figma 31.
struct SongInfoView: View {
    let id: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        LiveContent(isEmpty: { $0 == nil }) { [id] store in
            try await store.details(of: id)
        } content: { details in
            if let details { list(details) }
        } empty: {
            EmptyState(title: "This song is gone", message: "It was removed from the library.")
        }
        .navigationTitle("Song Info")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .topBarLeading) { NavigationLink("Edit Tags") { EditTagsView(id: id) } }
        }
    }

    private func list(_ details: SongDetails) -> some View {
        List {
            Section {
                HStack(spacing: Spacing.s16) {
                    ArtworkView(key: details.song.artworkKey, title: details.song.title).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: Spacing.s2) {
                        Text(details.song.title).typeStyle(.headline)
                        Text(CountText.artist(details.song.artist)).typeStyle(.subhead).foregroundStyle(Color.labelSecondary)
                        Text(details.song.album).typeStyle(.footnote).foregroundStyle(Color.labelSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Section("Sound") {
                LabeledContent("Format", value: details.format.codec == .other ? String(localized: "Other") : details.format.codec.rawValue.uppercased())
                if details.format.sampleRate > 0 {
                    LabeledContent("Sample rate", value: "\((details.format.sampleRate / 1_000).formatted(.number.precision(.fractionLength(0...1)))) kHz")
                }
                if let depth = details.format.bitDepth { LabeledContent("Bit depth", value: String(localized: "\(depth)-bit")) }
                if let rate = details.format.bitRate { LabeledContent("Bit rate", value: "\(rate / 1_000) kbps") }
                LabeledContent("Length", value: CountText.time(details.song.duration))
            }
            Section("Library") {
                LabeledContent("Plays", value: details.playCount.formatted())
                if let date = details.lastPlayedAt { LabeledContent("Last played", value: date.formatted(date: .abbreviated, time: .shortened)) }
                LabeledContent("Added", value: details.addedAt.formatted(date: .abbreviated, time: .omitted))
                if !details.playlists.isEmpty { LabeledContent("Playlists", value: details.playlists.formatted()) }
            }
            Section("File") {
                LabeledContent("From", value: details.sourceKind == .imported ? String(localized: "On My iPhone") : details.sourceName)
                if let path = details.path { LabeledContent("Path", value: path) }
                if let size = details.fileSize { LabeledContent("Size", value: CountText.size(size)) }
            }
        }
    }
}

/// Figma 56. Edits are saved inside iMusic. The file is never changed.
struct EditTagsView: View {
    let id: UUID
    @State private var file: TrackTags?
    @State private var hasFailed = false
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var albumArtist = ""
    @State private var genre = ""
    @State private var track = ""
    @State private var disc = ""
    @State private var year = ""
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                field("Title", $title)
                field("Artist", $artist)
                field("Album", $album)
                field("Album artist", $albumArtist)
                field("Genre", $genre)
                field("Track", $track, isNumber: true)
                field("Disc", $disc, isNumber: true)
                field("Year", $year, isNumber: true)
            } footer: {
                Text("Changes are saved in iMusic only. Your music file stays as it is.")
            }
            Section { Button("Use the Tags of the File", role: .destructive) { save(nil) } }
        }
        .disabled(file == nil)
        .overlay {
            if hasFailed {
                ErrorState(title: "These tags can’t be read right now", message: "Nothing was changed.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.bgPrimary)
            }
        }
        .navigationTitle("Edit Tags")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { save(edits) }.disabled(file == nil) }
        }
        .task {
            guard file == nil else { return }
            guard let tags = try? await model.store.details(of: id)?.tags else { return hasFailed = true }
            let now = tags.effective
            title = now.title
            artist = now.artist
            album = now.album
            albumArtist = now.albumArtist
            genre = now.genre
            track = now.track.map { String($0) } ?? ""
            disc = now.disc.map { String($0) } ?? ""
            year = now.year.map { String($0) } ?? ""
            file = tags.file
        }
    }

    private func field(_ name: LocalizedStringResource, _ text: Binding<String>, isNumber: Bool = false) -> some View {
        LabeledContent {
            TextField(text: text) { Text(name) }
                .multilineTextAlignment(.trailing)
                .keyboardType(isNumber ? .numberPad : .default)
        } label: {
            Text(name)
        }
    }

    private var edits: TagEdits? {
        guard let file else { return nil }
        var wanted = file
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        wanted.title = clean(title)
        wanted.artist = clean(artist)
        wanted.album = clean(album)
        wanted.albumArtist = clean(albumArtist)
        wanted.genre = clean(genre)
        wanted.track = Int(clean(track))
        wanted.disc = Int(clean(disc))
        wanted.year = Int(clean(year))
        return TagEdits(from: file, to: wanted)
    }

    private func save(_ edits: TagEdits?) {
        Task {
            do {
                try await model.store.setEdits(edits, for: id)
                dismiss()
            } catch {
                model.notice = "The tags couldn’t be saved. Try again."
            }
        }
    }
}
