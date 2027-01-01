import Foundation
import iMusicCore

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

    init() throws {
        var inMemory = false
        var musicFolder: URL?
        #if DEBUG
        if let test = TestLaunch() {
            inMemory = true
            musicFolder = try test.makeMusicFolder()
        }
        #endif
        let folder = try musicFolder ?? FolderAccess.defaultImportedFolder()
        store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: inMemory))
        folders = FolderAccess(store: store, importedFolder: folder)
        scanner = LibraryScanner(store: store, access: folders, artwork: ArtworkStore(folder: ArtworkStore.defaultFolder()))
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
    }

    /// Finishes removals left over from the last launch, then looks for changes in every source.
    func start() async {
        try? await store.finishRemovals(olderThan: 0)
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
        background = Task(priority: .utility) { [store, musicAppSync, analysis] in
            let changes = await store.changes()
            async let music: Void = musicAppSync.follow()
            async let measuring: Void = analysis.run(libraryChanges: changes)
            _ = await (music, measuring)
        }
    }
}
