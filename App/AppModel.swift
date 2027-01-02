import Foundation
import iMusicCore
import Observation
import SwiftUI

/// What the screens share: where the person is, the open sheet, the last message, and the actions
/// that every list offers. Music itself is in `PlaybackController`, songs are in `LibraryStore`.
@MainActor @Observable
final class AppModel {
    struct Toast: Identifiable {
        let id = UUID()
        var title: LocalizedStringResource
        var systemImage = "checkmark.circle"
        var undo: (@MainActor () async -> Void)?
        /// Runs when the time for Undo is over.
        var finish: (@MainActor () async -> Void)?
    }

    let app: AppContainer
    var player: PlaybackController { app.player }
    var store: LibraryStore { app.store }

    var tab = AppTab.listenNow
    var listenNowPath: [Route] = []
    var libraryPath: [Route] = []
    var smartPath: [Route] = []
    var searchPath: [Route] = []
    var sheet: AppSheet?
    var isPlayerOpen = false
    var isPickingFiles = false
    var isPickingFolder = false
    var notice: LocalizedStringResource?
    private(set) var toast: Toast?
    private(set) var scan: ScanPhase?
    private(set) var isAddingFiles = false
    private(set) var isReadingMusicApp = false
    /// Songs whose removal is not finished.
    @ObservationIgnored private var leaving: Set<UUID> = []
    @ObservationIgnored private var toastTimer: Task<Void, Never>?

    init(app: AppContainer) { self.app = app }

    // MARK: Going somewhere

    func open(_ route: Route) {
        isPlayerOpen = false
        switch tab {
        case .listenNow: listenNowPath.append(route)
        case .library: libraryPath.append(route)
        case .smart: smartPath.append(route)
        case .search: searchPath.append(route)
        }
    }

    func openAlbum(of song: UUID) { openPlace(of: song) { $0.albumID.map(Route.album) } }
    func openArtist(of song: UUID) { openPlace(of: song) { $0.artistID.map(Route.artist) } }

    private func openPlace(of song: UUID, _ route: @escaping (SongDetails) -> Route?) {
        Task {
            guard let details = try? await store.details(of: song), let route = route(details) else {
                notice = "This song has no album or artist in its tags."
                return
            }
            open(route)
        }
    }

    // MARK: Playing

    func playback(of song: UUID) -> SongRowContent.Playback {
        guard player.current?.id == song else { return .none }
        return player.isPlaying ? .playing : .paused
    }

    /// Plays the list from this song on. A tap on the playing song pauses it.
    func play(_ songs: [TrackRow], from song: TrackRow) {
        guard player.current?.id != song.id else { return player.toggle() }
        player.play(songs, startingAt: songs.firstIndex { $0.id == song.id }, shuffled: false)
    }

    func playNext(_ songs: [UUID]) {
        player.playNext(songs)
        show(Toast(title: songs.count == 1 ? "Plays next" : "\(songs.count) songs play next", systemImage: "text.line.first.and.arrowtriangle.forward"))
    }

    func addToEnd(_ songs: [UUID]) {
        player.addToEnd(songs)
        show(Toast(title: songs.count == 1 ? "Added to Up Next" : "\(songs.count) songs added to Up Next", systemImage: "text.append"))
    }

    // MARK: Library actions

    /// Does something in the library, and says so when it fails.
    @discardableResult
    func attempt(_ problem: LocalizedStringResource, _ work: (LibraryStore) async throws -> Void) async -> Bool {
        do {
            try await work(store)
            return true
        } catch {
            await say(problem)
            return false
        }
    }

    /// A picker, sheet or question may still be closing, and iOS drops an alert that is asked for meanwhile.
    private func say(_ problem: LocalizedStringResource) async {
        try? await Task.sleep(for: .milliseconds(600))
        notice = problem
    }

    func setFavorite(_ isFavorite: Bool, _ song: UUID) { setFavorite(isFavorite, [song]) }

    func setFavorite(_ isFavorite: Bool, _ songs: [UUID]) {
        Task {
            do { try await store.setFavorite(isFavorite, for: songs) } catch { notice = "This couldn’t be saved. Try again." }
        }
    }

    /// The song leaves the library at once and can be brought back with Undo. Its file is never touched.
    func remove(_ song: TrackRow) { remove([song]) }

    /// Several songs leave together, and one Undo brings them all back.
    func remove(_ songs: [TrackRow]) {
        let ids = songs.map(\.id).filter { leaving.insert($0).inserted } // not again on a second tap before the row is gone
        guard let first = songs.first, !ids.isEmpty else { return }
        Task {
            await finishToast()
            guard (try? await store.requestRemoval(of: ids)) != nil else {
                leaving.subtract(ids)
                notice = ids.count == 1 ? "The song couldn’t be removed. Try again." : "The songs couldn’t be removed. Try again."
                return
            }
            show(Toast(title: ids.count == 1 ? "Removed \(first.title)" : "Removed \(ids.count) songs", systemImage: "trash",
                       undo: { [weak self] in
                           self?.leaving.subtract(ids)
                           await self?.attempt(ids.count == 1 ? "The song couldn’t be brought back. Try Removed Songs in Settings."
                               : "The songs couldn’t be brought back. Try Removed Songs in Settings.") { try await $0.undoRemoval(of: ids) }
                       },
                       finish: { [weak self, store] in
                           try? await store.finishRemovals(of: ids)
                           self?.leaving.subtract(ids)
                       }))
        }
    }

    func deletePlaylist(_ playlist: PlaylistRow) {
        Task {
            await finishToast()
            guard await attempt("The playlist couldn’t be deleted. Try again.", { try await $0.deletePlaylist(playlist.id) }) else { return }
            show(Toast(title: "Deleted \(playlist.name)", systemImage: "trash",
                       undo: { [weak self] in await self?.attempt("The playlist couldn’t be brought back.") { try await $0.undoDeletingPlaylist(playlist.id) } },
                       finish: { [store] in try? await store.finishDeletingPlaylist(playlist.id) }))
        }
    }

    // MARK: Messages

    func show(_ toast: Toast) {
        let old = self.toast
        self.toast = toast
        toastTimer?.cancel()
        toastTimer = Task {
            await old?.finish?()
            // With VoiceOver or Switch Control, Undo stays until it is closed.
            if toast.undo != nil && (UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning) { return }
            try? await Task.sleep(for: toast.undo == nil ? .seconds(3) : LibraryStore.undoTime)
            guard !Task.isCancelled else { return }
            await finishToast()
        }
    }

    func undo() async {
        toastTimer?.cancel()
        let undo = toast?.undo
        toast = nil
        await undo?()
    }

    func finishToast() async {
        toastTimer?.cancel()
        let finish = toast?.finish
        toast = nil
        await finish?()
    }

    // MARK: Adding music

    func addFiles(_ result: Result<[URL], any Error>) {
        guard case .success(let files) = result else {
            Task { await say("The files couldn’t be opened. Try again.") }
            return
        }
        guard !files.isEmpty else { return }
        isAddingFiles = true
        Task {
            defer { isAddingFiles = false }
            do {
                let report = try await app.importer.importFiles(files)
                if report.copied == files.count {
                    show(Toast(title: files.count == 1 ? "Song added" : "\(report.copied) songs added"))
                } else {
                    await say("\(report.copied) added. \(report.alreadyHere) already in your library. \(report.unsupported + report.failed) can’t be played.")
                }
            } catch SourceProblem.storageFull {
                await say("There is not enough space on this iPhone.")
            } catch {
                await say("The files couldn’t be added. Try again.")
            }
        }
    }

    func linkFolder(_ result: Result<URL, any Error>) {
        guard case .success(let folder) = result else {
            Task { await say("iMusic can’t open this folder. Try linking it again.") }
            return
        }
        Task { await link(folder) }
    }

    /// Returns when the folder is linked. Reading it goes on, and `scan` shows how far it is.
    @discardableResult
    func link(_ folder: URL) async -> Bool {
        do {
            let source = try await app.folders.link(folder)
            scan = .looking(found: 0)
            Task { await rescan(source) }
            return true
        } catch SourceProblem.alreadyLinked {
            await say("This folder is inside one you already linked, or around it.")
        } catch {
            await say("iMusic can’t open this folder. Try linking it again.")
        }
        return false
    }

    /// Looks for changes, and shows how far it is.
    func rescan(_ source: SourceInfo) async { await rescan([source]) }

    func rescanAll() async {
        guard let sources = try? await store.sources() else { return notice = "Your library couldn’t be read. Try again." }
        await rescan(sources.filter { $0.kind != .mediaLibrary })
    }

    /// One folder after the other. A problem stays on screen, also when the next folder is fine.
    private func rescan(_ sources: [SourceInfo]) async {
        var problem: ScanPhase?, added = 0
        for source in sources {
            for await phase in await app.scanner.scan(source) {
                scan = phase
                switch phase {
                case .stopped: problem = problem ?? phase
                case .finished(let summary): added += summary.added
                case .looking, .reading: break
                }
            }
        }
        scan = problem
        guard problem == nil else { return }
        show(Toast(title: added == 0 ? "Your library is up to date" : added == 1 ? "1 song added" : "\(added) songs added"))
    }

    func dismissScan() { scan = nil }

    func connectMusicApp() {
        Task {
            switch await addMusicApp() {
            case .added: break // says so when it is done
            case .refused: notice = "iMusic may not read the Music app. You can allow it in the Settings app, under Privacy & Security, Media & Apple Music."
            case .failed: break
            }
        }
    }

    enum MusicAppAnswer { case added, refused, failed }

    /// Songs of the Music app. Asks for permission the first time. Returns after the answer: a large
    /// library is read in the background. Only a failure shows a message.
    func addMusicApp() async -> MusicAppAnswer {
        do {
            guard try await app.musicAppSync.ask() == .allowed else { return .refused }
            isReadingMusicApp = true
            Task {
                defer { isReadingMusicApp = false }
                do {
                    try await app.musicAppSync.sync()
                    show(Toast(title: "Music app songs added"))
                } catch {
                    await say("The Music app couldn’t be read. Try again.")
                }
            }
            return .added
        } catch {
            notice = "The Music app couldn’t be read. Try again."
            return .failed
        }
    }
}
