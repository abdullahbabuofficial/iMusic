import iMusicCore
import SwiftUI
import UniformTypeIdentifiers

struct SongsView: View {
    @State var model: SongsModel
    let app: AppContainer

    @State private var isPickingFiles = false
    @State private var isPickingFolder = false
    @State private var message: LocalizedStringResource?
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn

    var body: some View {
        content
            .navigationTitle("Songs")
            .toolbar {
                Button("Add Files", systemImage: "plus") { isPickingFiles = true }
                    .accessibilityIdentifier(AccessibilityID.addFiles)
                Button("Link a Folder", systemImage: "folder.badge.plus") { isPickingFolder = true }
                    .accessibilityIdentifier(AccessibilityID.linkFolder)
                    .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { link($0) }
            }
            .fileImporter(isPresented: $isPickingFiles, allowedContentTypes: [.audio], allowsMultipleSelection: true) { add($0) }
            .safeAreaInset(edge: .bottom) { undoMessage }
            .alert(message ?? "", isPresented: Binding { message != nil } set: { if !$0 { message = nil } }) {}
            .task { await model.follow() }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Loading your library")
        case .empty:
            ContentUnavailableView("No music yet", systemImage: "music.note",
                                   description: Text("Add files or link a folder to start."))
                .accessibilityIdentifier(AccessibilityID.libraryEmpty)
        case .failed:
            ContentUnavailableView("Your songs can’t be shown", systemImage: "exclamationmark.triangle",
                                   description: Text("Close iMusic and open it again. Your music is safe."))
        case .ready(let songs):
            List(songs) { song in
                SongRow(song: song)
                    .swipeActions {
                        Button("Remove", systemImage: "trash", role: .destructive) { remove(song) }
                    }
                    .accessibilityAction(named: "Remove from Library") { remove(song) }
            }
            .listStyle(.plain)
            .accessibilityIdentifier(AccessibilityID.libraryList)
        }
    }

    @ViewBuilder private var undoMessage: some View {
        if let song = model.removed {
            HStack {
                Text("Removed \(song.title)")
                    .accessibilityIdentifier(AccessibilityID.undoMessage)
                Spacer()
                Button("Undo") { Task { await model.undo() } }
                    .accessibilityIdentifier(AccessibilityID.undoButton)
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 16))
            .padding()
        }
    }

    private func remove(_ song: TrackRow) {
        Task {
            await model.remove(song, keepsUndo: isVoiceOverOn || isSwitchControlOn)
            guard model.removed?.id == song.id else { return }
            AccessibilityNotification.Announcement(String(localized: "Removed \(song.title). Undo available.")).post()
        }
    }

    private func add(_ result: Result<[URL], any Error>) {
        guard case .success(let files) = result else { return }
        Task {
            do {
                let report = try await app.importer.importFiles(files)
                if report.copied < files.count {
                    message = "\(report.copied) added. \(report.alreadyHere) already in your library. \(report.unsupported + report.failed) can’t be played."
                }
            } catch SourceProblem.storageFull {
                message = "There is not enough space on this iPhone."
            } catch {
                message = "The files couldn’t be added. Try again."
            }
        }
    }

    private func link(_ result: Result<URL, any Error>) {
        guard case .success(let folder) = result else { return }
        Task {
            do {
                let source = try await app.folders.link(folder)
                await app.scanner.scanToEnd(source)
            } catch SourceProblem.alreadyLinked {
                message = "This folder is inside one you already linked, or around it."
            } catch {
                message = "iMusic can’t open this folder. Try linking it again."
            }
        }
    }
}

struct SongRow: View {
    let song: TrackRow

    var body: some View {
        VStack(alignment: .leading) {
            Text(song.title).font(.body)
            Text(detail).font(.subheadline).foregroundStyle(.primary.opacity(0.7)) // .secondary fails the contrast check
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.songRow(song.fileName))
    }

    private var detail: String {
        switch song.availability {
        case .ready: [song.artist, format].filter { !$0.isEmpty }.joined(separator: " · ")
        case .notDownloaded: String(localized: "In iCloud, not on this iPhone")
        case .sourceMissing: String(localized: "Folder not connected")
        case .damaged: String(localized: "This file is damaged")
        case .unsupported: String(localized: "iPhone can’t play this format")
        case .copyProtected: String(localized: "Copy protected")
        }
    }

    private var format: String {
        switch song.badge {
        case .hiRes: String(localized: "Hi-Res")
        case .lossless: String(localized: "Lossless")
        case .compressed(let codec): codec.rawValue.uppercased()
        }
    }
}
