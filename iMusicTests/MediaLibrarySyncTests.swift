import Foundation
import iMusicCore
import Testing
@testable import iMusic

@Suite("Songs of the Music app")
struct MediaLibrarySyncTests {
    private let store: LibraryStore
    private let memory = URL.temporaryDirectory.appending(path: UUID().uuidString + ".json")

    init() throws { store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true)) }

    private func sync(_ library: FakeMediaLibrary) -> MediaLibrarySync {
        MediaLibrarySync(store: store, library: library, memory: memory, quiet: .milliseconds(10))
    }
    private func rows() async throws -> [TrackRow] { try await store.songs(SongQuery(mergesDuplicates: false)) }
    private func row(_ title: String) async throws -> TrackRow { try #require(try await rows().first { $0.title == title }) }
    private func summary(added: Int = 0, changed: Int = 0, missing: Int = 0, problems: Int = 0) -> ScanSummary {
        var result = ScanSummary()
        (result.added, result.changed, result.missing, result.problems) = (added, changed, missing, problems)
        return result
    }

    @Test("Songs arrive with their tags, and only a song with an address can play")
    func first() async throws {
        let library = FakeMediaLibrary(permission: .notAsked, songs: [
            MediaLibrarySong(1, "Here"), MediaLibrarySong(2, "In iCloud", availability: .notDownloaded),
            MediaLibrarySong(.max, "Protected", availability: .copyProtected),
        ])
        #expect(try await sync(library).connect() == .allowed)
        #expect(try await store.sources().map(\.kind) == [.mediaLibrary])
        #expect(try await rows().map(\.title) == ["Here", "In iCloud", "Protected"])
        #expect(try await rows().map(\.availability) == [.ready, .notDownloaded, .copyProtected])
        #expect(try await rows().map(\.musicAppID) == [1, 2, .max])
        let here = try await row("Here")
        #expect(here.artist == "Nora Vale" && here.album == "Tidal Memory" && here.duration == 200)
    }

    @Test("Without permission nothing is added", arguments: [MediaLibraryPermission.denied, .restricted])
    func refused(answer: MediaLibraryPermission) async throws {
        let library = FakeMediaLibrary(permission: .notAsked, answer: answer, songs: [MediaLibrarySong(1, "A")])
        #expect(try await sync(library).connect() == answer)
        #expect(try await store.sources().isEmpty)
        #expect(try await rows().isEmpty)
    }

    @Test("Nothing happens before the user adds the Music app")
    func notConnected() async throws {
        #expect(try await sync(FakeMediaLibrary(songs: [MediaLibrarySong(1, "A")])).sync() == nil)
        #expect(try await rows().isEmpty)
    }

    @Test("A second sync changes nothing. Connecting twice makes one source")
    func again() async throws {
        let sync = sync(FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B", availability: .copyProtected)]))
        _ = try await sync.connect()
        let before = try await rows()
        #expect(try await sync.sync() == summary())
        _ = try await sync.connect()
        #expect(try await rows() == before)
        #expect(try await store.sources().count == 1)
    }

    @Test("Taking the permission back keeps every song and its history")
    func revoked() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A")]), sync = sync(library)
        _ = try await sync.connect()
        try await store.setFavorite(true, for: row("A").id)
        let before = try await rows()
        library.set(.denied)
        #expect(try await sync.sync() == nil)
        #expect(try await store.sources().first?.isConnected == false)
        #expect(try await rows() == before)
        library.set(.allowed)
        #expect(try await sync.sync() == summary())
        #expect(try await store.sources().first?.isConnected == true)
    }

    @Test("A list that cannot be read marks nothing missing")
    func failure() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A")]), sync = sync(library)
        _ = try await sync.connect()
        library.fail(with: .interrupted)
        await #expect(throws: SourceProblem.interrupted) { try await sync.sync() }
        #expect(try await row("A").availability == .ready)
        library.fail(with: nil)
        #expect(try await sync.sync() == summary())
    }

    @Test("A downloaded song becomes playable, and a removed download does not")
    func downloads() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A", availability: .notDownloaded), MediaLibrarySong(2, "B")])
        let sync = sync(library)
        _ = try await sync.connect()
        library.set([MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B", availability: .notDownloaded)])
        #expect(try await sync.sync() == summary(changed: 2))
        #expect(try await rows().map(\.availability) == [.ready, .notDownloaded])
    }

    @Test("New tags arrive, also for a song that cannot play, and edits and favorites stay", arguments: [
        Availability.ready, .notDownloaded, .copyProtected,
    ])
    func changedTags(availability: Availability) async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A", availability: availability)]), sync = sync(library)
        _ = try await sync.connect()
        let id = try await row("A").id
        try await store.setFavorite(true, for: id)
        try await store.setEdits(TagEdits(title: "Mine"), for: id)
        library.set([MediaLibrarySong(1, "A2", artist: "New Artist", availability: availability)])
        #expect(try await sync.sync() == summary(changed: 1))
        let song = try await row("Mine")
        #expect(song.id == id && song.artist == "New Artist" && song.isFavorite && song.availability == availability)
    }

    @Test("A song with a new ID keeps its history, even with an edited title", arguments: [
        Availability.ready, .notDownloaded,
    ])
    func renumbered(availability: Availability) async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")]), sync = sync(library)
        _ = try await sync.connect()
        let id = try await row("A").id
        try await store.countPlay(of: id)
        try await store.setEdits(TagEdits(title: "Mine"), for: id)
        library.set([MediaLibrarySong(91, "A", availability: availability), MediaLibrarySong(2, "B")])
        #expect(try await sync.sync() == summary(changed: 1))
        let song = try await row("Mine")
        #expect(song.id == id && song.musicAppID == 91 && song.availability == availability)
        #expect(try await rows().count == 2)
        #expect(try await store.facts([id]).first?.playCount == 1)
        #expect(try await sync.sync() == summary())
    }

    @Test("A song that left is kept as missing, and comes back with the same or a new ID", arguments: [1, 77] as [UInt64])
    func returns(id: UInt64) async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")]), sync = sync(library)
        _ = try await sync.connect()
        let before = try await row("A")
        try await store.setEdits(TagEdits(title: "Mine"), for: before.id)
        library.set([MediaLibrarySong(2, "B")])
        #expect(try await sync.sync() == summary(missing: 1))
        #expect(try await row("Mine").availability == .sourceMissing)
        #expect(try await sync.sync() == summary())
        library.set([MediaLibrarySong(2, "B"), MediaLibrarySong(id, "A")])
        #expect(try await sync.sync() == summary(changed: 1))
        let after = try await row("Mine")
        #expect(after.id == before.id && after.availability == .ready && after.musicAppID == id)
    }

    @Test("Two songs with the same name are never mixed up")
    func twins() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "A")]), sync = sync(library)
        _ = try await sync.connect()
        library.set([MediaLibrarySong(3, "A"), MediaLibrarySong(4, "A")])
        #expect(try await sync.sync() == summary(added: 2, missing: 2))
    }

    @Test("A song the user removed stays away")
    func removed() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")]), sync = sync(library)
        _ = try await sync.connect()
        try await store.requestRemoval(of: row("A").id)
        _ = try await sync.sync() // while Undo is on the screen
        try await store.finishRemovals(olderThan: 0)
        #expect(try await sync.sync() == summary())
        #expect(try await rows().map(\.title) == ["B"])
    }

    @Test("A removed song stays away when the Music app gives it a new ID, and Restore brings its history back")
    func removedAndRenumbered() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")]), sync = sync(library)
        _ = try await sync.connect()
        let id = try await row("A").id
        try await store.setFavorite(true, for: id)
        try await store.setEdits(TagEdits(title: "Mine"), for: id)
        try await store.requestRemoval(of: id)
        try await store.finishRemovals(of: [id])
        library.set([MediaLibrarySong(91, "A"), MediaLibrarySong(2, "B")])
        _ = try await sync.sync()
        _ = try await sync.sync()
        #expect(try await rows().map(\.title) == ["B"])
        try await store.restore([id])
        _ = try await sync.sync()
        let song = try await row("Mine")
        #expect(song.id == id && song.isFavorite && song.musicAppID == 91 && song.availability == .ready)
        #expect(try await rows().count == 2)
    }

    @Test("A second copy of a removed song is another song, and it is added")
    func removedAndBoughtAgain() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A")]), sync = sync(library)
        _ = try await sync.connect()
        let id = try await row("A").id
        try await store.requestRemoval(of: id)
        try await store.finishRemovals(of: [id])
        library.set([MediaLibrarySong(1, "A"), MediaLibrarySong(2, "A")])
        for _ in 0..<3 {
            _ = try await sync.sync()
            #expect(try await rows().map(\.musicAppID) == [2])
        }
    }

    @Test("Two removed songs that look the same both stay away with new IDs")
    func removedTwins() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "A"), MediaLibrarySong(3, "B")]), sync = sync(library)
        _ = try await sync.connect()
        let twins = try await store.musicAppSongs().filter { $0.persistentID != 3 }.map(\.row.id)
        #expect(twins.count == 2)
        try await store.requestRemoval(of: twins)
        try await store.finishRemovals(of: twins)
        library.set([MediaLibrarySong(91, "A"), MediaLibrarySong(92, "A"), MediaLibrarySong(3, "B")])
        _ = try await sync.sync()
        #expect(try await rows().map(\.title) == ["B"])
    }

    @Test("Finishing one removal leaves another one waiting for Undo")
    func twoRemovals() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")]), sync = sync(library)
        _ = try await sync.connect()
        let a = try await row("A").id, b = try await row("B").id
        try await store.requestRemoval(of: a)
        try await store.requestRemoval(of: b)
        try await store.finishRemovals(of: [a])
        try await store.undoRemoval(of: b)
        #expect(try await rows().map(\.id) == [b])
    }

    @Test("An edited song with a new ID is recognised also without the memory file")
    func renumberedWithoutMemory() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")]), sync = sync(library)
        _ = try await sync.connect()
        let id = try await row("A").id
        try await store.setEdits(TagEdits(title: "Mine"), for: id)
        try FileManager.default.removeItem(at: memory)
        library.set([MediaLibrarySong(91, "A"), MediaLibrarySong(2, "B")])
        _ = try await sync.sync()
        #expect(try await rows().count == 2)
        let song = try await row("Mine")
        #expect(song.id == id && song.musicAppID == 91)
    }

    @Test("Many syncs at once all end")
    func together() async throws {
        let sync = sync(FakeMediaLibrary(songs: [MediaLibrarySong(1, "A")]))
        _ = try await sync.connect()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for n in 0..<40 {
                group.addTask(priority: n.isMultiple(of: 2) ? .background : .high) { _ = try await sync.sync() }
            }
            try await group.waitForAll()
        }
        #expect(try await rows().count == 1)
    }

    @Test("Losing the memory file only costs time")
    func memoryLost() async throws {
        let sync = sync(FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B", availability: .copyProtected)]))
        _ = try await sync.connect()
        let before = try await rows()
        try Data("damaged".utf8).write(to: memory)
        _ = try await sync.sync()
        #expect(try await rows() == before)
        #expect(try await sync.sync() == summary())
    }

    @Test("A change in the Music app arrives by itself")
    func follows() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A")]), sync = sync(library)
        _ = try await sync.connect()
        let following = Task { await sync.follow() }
        library.set([MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B")])
        #expect(await eventually {
            library.announceChange()
            return (try? await rows().count) == 2
        })
        following.cancel()
        await following.value
    }

    @Test("Files and Music app songs are both found for measuring, and only when they can play")
    func opening() async throws {
        let library = FakeMediaLibrary(songs: [MediaLibrarySong(1, "A"), MediaLibrarySong(2, "B", availability: .notDownloaded)])
        _ = try await sync(library).connect()
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fixtures = try #require(Bundle.main.url(forResource: "Fixtures", withExtension: nil))
        try FileManager.default.copyItem(at: fixtures.appending(path: "a01.flac"), to: folder.appending(path: "a01.flac"))
        let access = FolderAccess(store: store, importedFolder: folder)
        let source = try await store.addSource(kind: .imported, name: "Test")
        await LibraryScanner(store: store, access: access, artwork: ArtworkStore(folder: folder.appending(path: ".art"))).scanToEnd(source)

        let songs = LibrarySongFiles(store: store, access: access, musicApp: library)
        let file = try await row("First Light").id, here = try await row("A").id, inCloud = try await row("B").id
        #expect(await songs.open(file)?.url.lastPathComponent == "a01.flac")
        #expect(await songs.open(here)?.url.scheme == "ipod-library")
        #expect(await songs.open(inCloud) == nil)
        let all = try #require(await songs.library())
        #expect(all.all.count == 3 && Set(all.playable) == [file, here])
    }

    @Test("What can play", arguments: [
        (true, false, false, Availability.ready), (true, true, false, .ready), (false, true, false, .notDownloaded),
        (false, false, false, .copyProtected), (false, true, true, .copyProtected), (true, false, true, .copyProtected),
    ])
    func availability(hasAddress: Bool, isCloud: Bool, isProtected: Bool, expected: Availability) {
        #expect(MediaLibrarySong.availability(hasAddress: hasAddress, isCloudItem: isCloud, isProtected: isProtected) == expected)
    }

    @Test("The real Music app can be asked without a crash, and never shows a question by itself")
    func real() async {
        let library = MusicAppLibrary()
        guard library.permission != .allowed else { return }
        await #expect(throws: SourceProblem.accessDenied) { try await library.songs() }
        #expect(await library.assetURL(for: 1) == nil)
        #expect(await library.artwork(for: 1, side: 100) == nil)
    }
}
