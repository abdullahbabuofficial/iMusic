import Foundation
import iMusicCore

/// Builds the services once and hands them out.
@MainActor
final class AppContainer {
    let store: LibraryStore
    let scanner: LibraryScanner
    let folders: FolderAccess
    let importer: ImportService
    let player: PlaybackController
    private let session = AudioSessionController()
    private let nowPlaying: NowPlayingBridge

    init() throws {
        var inMemory = false
        var musicFolder: URL?
        var playerFolder = QueueStore.defaultFolder()
        #if DEBUG
        if let test = TestLaunch() {
            inMemory = true
            musicFolder = try test.makeMusicFolder()
            playerFolder = URL.temporaryDirectory.appending(path: "Player-\(UUID().uuidString)", directoryHint: .isDirectory)
        }
        #endif
        let folder = try musicFolder ?? FolderAccess.defaultImportedFolder()
        let library = try LibraryStore.makeContainer(inMemory: inMemory)
        store = LibraryStore(container: library)
        folders = FolderAccess(store: store, importedFolder: folder)
        let artwork = ArtworkStore(folder: ArtworkStore.defaultFolder())
        scanner = LibraryScanner(store: store, access: folders, artwork: artwork)
        importer = ImportService(store: store, scanner: scanner, folder: folder)

        let playback = LibraryPlayback(store: store, folders: folders, catalog: PlaybackCatalog(container: library))
        player = PlaybackController(renderer: EngineRenderer(activateSession: AudioSessionController.activate),
                                    files: playback, library: playback, saved: QueueStore(folder: playerFolder))
        nowPlaying = NowPlayingBridge(player: player) { artwork.url(for: $0) }
        session.start()
        player.follow(session: session.events)
        nowPlaying.start()
    }

    /// Finishes removals left over from the last launch, brings back the queue, then looks for
    /// changes in every source.
    func start() async {
        try? await store.finishRemovals(olderThan: 0)
        await player.restore()
        #if DEBUG
        if TestLaunch() != nil { _ = try? await store.addSource(kind: .imported, name: "iMusic") }
        #endif
        for source in (try? await store.sources()) ?? [] where source.kind != .mediaLibrary {
            await scanner.scanToEnd(source)
        }
    }
}
