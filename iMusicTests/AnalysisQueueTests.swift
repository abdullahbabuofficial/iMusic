import Foundation
import iMusicCore
import Testing
@testable import iMusic

@Suite("Which song is measured, and when")
struct AnalysisQueueTests {
    private let songs: FakeSongs
    private let analyzer = FakeAnalyzer()
    private let store: AnalysisStore

    init() throws {
        songs = try FakeSongs(5)
        store = AnalysisStore(folder: songs.folder.appending(path: "analysis"))
    }

    private func queue(_ conditions: FakeConditions) -> AnalysisQueue {
        AnalysisQueue(store: store, analyzer: analyzer, songs: songs, conditions: conditions)
    }
    private func measured(_ ids: [UUID]) async -> Bool { await store.levels(for: ids).allSatisfy { $0 != nil } }

    @Test("The song that plays comes first, then the next ones, then the library")
    func order() async throws {
        let queue = queue(FakeConditions(charging: true)), ids = songs.ids
        await queue.setPlaying(ids[3], next: [ids[1]])
        #expect(await eventually { await measured(ids) })
        #expect(await analyzer.started == [ids[3], ids[1], ids[0], ids[2], ids[4]])
    }

    @Test("Without a charger only the songs in use are measured. Charging starts the rest")
    func charging() async throws {
        let conditions = FakeConditions(), queue = queue(conditions), ids = songs.ids
        let (changes, _) = AsyncStream.makeStream(of: LibraryChange.self)
        let running = Task { await queue.run(libraryChanges: changes) }
        await queue.setPlaying(ids[0], next: [ids[1]])
        #expect(await eventually { await measured([ids[0], ids[1]]) })
        try await Task.sleep(for: .milliseconds(50))
        #expect(await analyzer.started.count == 2)
        conditions.set(charging: true)
        #expect(await eventually { await measured(ids) })
        running.cancel()
        await running.value
    }

    @Test("Unplugging stops a library song that is half done, and not the song that plays")
    func unplugged() async throws {
        let conditions = FakeConditions(charging: true), queue = queue(conditions), ids = songs.ids
        let (changes, _) = AsyncStream.makeStream(of: LibraryChange.self)
        await analyzer.hold(true)
        let running = Task { await queue.run(libraryChanges: changes) }
        #expect(await eventually { await analyzer.started == [ids[0]] })
        conditions.set(charging: false)
        #expect(await eventually { await analyzer.cancelled == [ids[0]] })
        await queue.setPlaying(ids[2])
        #expect(await eventually { await analyzer.started.last == ids[2] })
        conditions.set(charging: false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await analyzer.cancelled == [ids[0]])
        await analyzer.hold(false)
        #expect(await eventually { await measured([ids[2]]) })
        running.cancel()
        await running.value
    }

    @Test("Low Power Mode and heat stop everything, and it goes on afterwards")
    func paused() async throws {
        let conditions = FakeConditions(allows: false, charging: true), queue = queue(conditions), ids = songs.ids
        let (changes, _) = AsyncStream.makeStream(of: LibraryChange.self)
        let running = Task { await queue.run(libraryChanges: changes) }
        await queue.setPlaying(ids[0])
        try await Task.sleep(for: .milliseconds(50))
        #expect(await analyzer.started.isEmpty)
        conditions.set(allows: true)
        #expect(await eventually { await measured([ids[0]]) })
        running.cancel()
        await running.value
    }

    @Test("Playing another song interrupts the one being measured, which is measured later")
    func interrupts() async throws {
        let queue = queue(FakeConditions(charging: true)), ids = songs.ids
        await analyzer.hold(true)
        await queue.setPlaying(ids[4])
        #expect(await eventually { await analyzer.started == [ids[4]] })
        await queue.setPlaying(ids[2])
        #expect(await eventually { await analyzer.started.last == ids[2] })
        #expect(await analyzer.cancelled == [ids[4]])
        await analyzer.hold(false)
        #expect(await eventually { await measured(ids) })
    }

    @Test("The song already being measured is not started again when it begins to play")
    func keepsGoing() async throws {
        let queue = queue(FakeConditions()), ids = songs.ids
        await analyzer.hold(true)
        await queue.setPlaying(ids[0])
        #expect(await eventually { await analyzer.started.count == 1 })
        await queue.setPlaying(ids[0], next: [ids[1], ids[2]])
        await analyzer.hold(false)
        #expect(await eventually { await measured([ids[0], ids[1], ids[2]]) })
        #expect(await analyzer.started == [ids[0], ids[1], ids[2]])
        #expect(await analyzer.cancelled.isEmpty)
    }

    @Test("A measured song is not measured again, unless its file changed")
    func changedFile() async throws {
        let ids = songs.ids
        try await store.save(.sample(FileStamp(songs.url(ids[0]))), for: ids[0])
        let queue = queue(FakeConditions())
        await queue.setPlaying(ids[0], next: [ids[1]])
        #expect(await eventually { await measured([ids[1]]) })
        #expect(await analyzer.started == [ids[1]])

        try songs.write("other sound", ids[0])
        #expect(await store.analysis(for: ids[0], file: FileStamp(songs.url(ids[0]))) == nil)
        await queue.libraryChanged(.tracks(updated: [ids[0]], removed: []))
        #expect(await eventually { await store.analysis(for: ids[0], file: FileStamp(songs.url(ids[0]))) != nil })
    }

    @Test("A damaged song is tried once, an interrupted one three times, and the others go on")
    func problems() async throws {
        let queue = queue(FakeConditions(charging: true)), ids = songs.ids
        await analyzer.fail(ids[0], with: .unreadable)
        await analyzer.fail(ids[1], with: .paused)
        await queue.setPlaying(ids[0], next: [ids[1]])
        #expect(await eventually { await measured([ids[2], ids[3], ids[4]]) })
        await queue.setPlaying(ids[1], next: [ids[0]])
        try await Task.sleep(for: .milliseconds(50))
        let started = await analyzer.started
        #expect(started.count { $0 == ids[0] } == 1)
        #expect(started.count { $0 == ids[1] } == 3)
    }

    @Test("A song that is not here is tried again when its folder comes back")
    func closedFolder() async throws {
        let queue = queue(FakeConditions()), ids = songs.ids
        try songs.remove(ids[0])
        await queue.setPlaying(ids[0], next: [ids[1]])
        #expect(await eventually { await measured([ids[1]]) })
        try songs.write("sound", ids[0])
        await queue.libraryChanged(.sources([]))
        #expect(await eventually { await measured([ids[0]]) })
    }

    @Test("The library is read once, not for every song or change")
    func listing() async throws {
        let conditions = FakeConditions(charging: true), queue = queue(conditions), ids = songs.ids
        await analyzer.hold(true)
        await queue.setPlaying(nil)
        #expect(await eventually { await analyzer.started.count == 1 })
        for id in ids { await queue.libraryChanged(.tracks(updated: [id], removed: [])) }
        await analyzer.hold(false)
        #expect(await eventually { await measured(ids) })
        try await Task.sleep(for: .milliseconds(50))
        #expect(songs.reads.count <= 2)
    }

    @Test("Screens hear about each measured song")
    func news() async throws {
        let queue = queue(FakeConditions()), id = songs.ids[0]
        var finished = await queue.finished().makeAsyncIterator()
        await queue.setPlaying(id)
        #expect(await finished.next() == id)
        #expect(await store.analysis(for: id)?.peaks.count == 2)
    }

    // MARK: The files

    @Test("Files of songs that left the library are deleted, others stay")
    func cleaning() async throws {
        let ids = songs.ids, gone = UUID()
        for id in [gone, ids[0]] { try await store.save(.sample(nil), for: id) }
        await store.removeAll(except: Set(ids))
        #expect(await store.levels(for: [gone, ids[0]]) == [nil, SongLevel(loudness: -12, truePeak: -1)])
    }

    @Test("The files are not in a backup, and a damaged one counts as not measured")
    func files() async throws {
        let folder = songs.folder.appending(path: "backup"), id = UUID()
        let store = AnalysisStore(folder: folder)
        #expect(await store.analysis(for: id) == nil)
        try await store.save(.sample(nil), for: id)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try Data("{".utf8).write(to: folder.appending(path: id.uuidString + ".json"))
        #expect(await store.analysis(for: id) == nil)
        try await store.save(.sample(nil), for: id)
        #expect(await store.analysis(for: id) != nil)
    }
}
