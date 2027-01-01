import Foundation
import iMusicCore

/// Builds the services once and hands them out.
@MainActor
final class AppContainer {
    let store: LibraryStore
    let scanner: LibraryScanner
    let folders: FolderAccess
    let importer: ImportService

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
    }
}
