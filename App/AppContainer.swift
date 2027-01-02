import Foundation
import iMusicCore
import Observation

/// Builds the services once and hands them out.
@MainActor
final class AppContainer {
    let store: LibraryStore
    let scanner: LibraryScanner
    let folders: FolderAccess
    let importer: ImportService
    let musicApp: any MediaLibraryProviding
    let musicAppSync: MediaLibrarySync
    let analysisStore: AnalysisStore
    let analysis: AnalysisQueue
    private var background: Task<Void, Never>?
    private var listening: Task<Void, Never>?
    let artwork: ArtworkStore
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
        self.artwork = artwork
        scanner = LibraryScanner(store: store, access: folders, artwork: artwork)
        importer = ImportService(store: store, scanner: scanner, folder: folder)

        // A test library is new each time, so it must not touch the files of the real one.
        let temporary = inMemory ? URL.temporaryDirectory.appending(path: UUID().uuidString) : nil
        let conditions = DeviceConditions()
        musicApp = MusicAppLibrary()
        musicAppSync = MediaLibrarySync(store: store, library: musicApp,
                                        memory: temporary?.appendingPathExtension("json") ?? MediaLibrarySync.defaultMemory())
        analysisStore = AnalysisStore(folder: temporary ?? AnalysisStore.defaultFolder())
        analysis = AnalysisQueue(store: analysisStore, analyzer: AudioAnalyzer(conditions: conditions),
                                 songs: LibrarySongFiles(store: store, access: folders, musicApp: musicApp),
                                 conditions: conditions)

        let playback = LibraryPlayback(store: store, folders: folders,
                                       catalog: PlaybackCatalog(container: library, levels: analysisStore))
        player = PlaybackController(renderer: EngineRenderer(activateSession: AudioSessionController.activate),
                                    files: playback, library: playback, saved: QueueStore(folder: playerFolder))
        nowPlaying = NowPlayingBridge(player: player) { [musicApp] key in
            if let id = MusicAppKey.persistentID(in: key) { return await musicApp.artwork(for: id, side: 600) }
            return try? Data(contentsOf: artwork.url(for: key))
        }
        session.start()
        player.follow(session: session.events)
        nowPlaying.start()
        let settings = UserDefaults.standard
        player.setMix(MixSettings(crossfade: settings.double(forKey: SettingKey.crossfade),
                                  matchesVolume: settings.bool(forKey: SettingKey.matchesVolume)))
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
        followChanges()
    }

    /// Runs for as long as the app, not for one window.
    private func followChanges() {
        guard background == nil else { return }
        listening = Task { [player, analysis] in
            // The playing song is measured first, then the next ones: for the waveform and the volume.
            let songs = Observations { ([player.current?.id], player.upcoming.prefix(2).map(\.trackID)) }
            for await (current, next) in songs { await analysis.setPlaying(current.first ?? nil, next: next) }
        }
        background = Task(priority: .utility) { [store, musicAppSync, analysis] in
            let changes = await store.changes()
            async let music: Void = musicAppSync.follow()
            async let measuring: Void = analysis.run(libraryChanges: changes)
            _ = await (music, measuring)
        }
    }
}
