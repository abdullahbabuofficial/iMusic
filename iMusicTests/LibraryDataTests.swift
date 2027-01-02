import Foundation
import iMusicCore
import SwiftData
import Testing
@testable import iMusic

@Suite("Library data for the screens")
struct LibraryDataTests {
    // MARK: Songs

    @Test("Songs sort in every order, page by page")
    func songOrders() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("1", "Track 10", artist: "Zoe", album: "B", track: 1)])
        try await Task.sleep(for: .milliseconds(5))
        try await lab.scan([lab.patch("2", "Track 2", artist: "The Amy", album: "C", track: 2),
                            lab.patch("3", "The Apple", artist: "Amy", album: "C", track: 1), lab.patch("4", "Zoo")])
        #expect(try await lab.songs() == ["The Apple", "Track 2", "Track 10", "Zoo"])
        #expect(try await lab.songs(.artist) == ["The Apple", "Track 2", "Track 10", "Zoo"])
        #expect(try await lab.songs(.album) == ["Track 10", "The Apple", "Track 2", "Zoo"])
        #expect(try await lab.songs(.recentlyAdded) == ["The Apple", "Track 2", "Zoo", "Track 10"])
        #expect(try await lab.songs(.mostPlayed).isEmpty)

        for title in ["Zoo", "Track 2", "Zoo"] { try await lab.store.countPlay(of: lab.id(title)) }
        #expect(try await lab.songs(.mostPlayed) == ["Zoo", "Track 2"])
        try await lab.store.countPlay(of: lab.id("Track 2"))
        #expect(try await lab.songs(.recentlyPlayed) == ["Track 2", "Zoo"])

        let page = try await lab.store.songs(SongQuery(limit: 2, offset: 1))
        #expect(page.map(\.title) == ["Track 2", "Track 10"])
        #expect(try await lab.store.songIDs().count == 4)
        #expect(try await lab.store.songCount(SongQuery(limit: 1)) == 4)
    }

    @Test("Songs filter by quality, favorite, source, codec, plays and availability")
    func songFilters() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("1", "CD"), lab.patch("2", "Hi", rate: 96_000), lab.patch("3", "MP3", codec: .mp3),
                            lab.patch("4", "Gone", codec: .alac, availability: .ready)])
        let other = try await lab.store.addSource(kind: .imported, name: "iMusic")
        var import1 = lab.patch("5", "Import", codec: .aac)
        import1.locationKey = LocationKey.file(source: other.id, path: "5")
        try await lab.store.apply([import1], to: other.id)
        try await lab.store.setFavorite(true, for: lab.id("CD"))
        try await lab.store.countPlay(of: lab.id("CD"))
        try await lab.store.setAvailability(.sourceMissing, for: [lab.id("Gone")])

        #expect(try await lab.songs(.title, SongFilter(isLossless: true)) == ["CD", "Gone", "Hi"])
        #expect(try await lab.songs(.title, SongFilter(isHiRes: true)) == ["Hi"])
        #expect(try await lab.songs(.title, SongFilter(isFavorite: true)) == ["CD"])
        #expect(try await lab.songs(.title, SongFilter(isAvailable: true)) == ["CD", "Hi", "Import", "MP3"])
        #expect(try await lab.songs(.title, SongFilter(isNeverPlayed: true)) == ["Gone", "Hi", "Import", "MP3"])
        #expect(try await lab.songs(.title, SongFilter(sourceID: other.id)) == ["Import"])
        #expect(try await lab.songs(.title, SongFilter(codec: .mp3)) == ["MP3"])
        #expect(try await lab.songs(.title, SongFilter(isLossless: true, isAvailable: true, sourceID: lab.source.id)) == ["CD", "Hi"])
    }

    @Test("On Repeat counts plays, and ignores songs that are gone")
    func onRepeat() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("1", "A"), lab.patch("2", "B"), lab.patch("3", "C")])
        for title in ["B", "A", "B", "C"] { try await lab.store.countPlay(of: lab.id(title)) }
        try await lab.store.requestRemoval(of: lab.id("C"))
        let songs = try await lab.store.onRepeat()
        #expect(songs.map(\.song.title) == ["B", "A"] && songs.map(\.plays) == [2, 1])
        #expect(try await lab.store.onRepeat(days: -1).isEmpty)
    }

    // MARK: Albums and artists

    @Test("Albums, artists and genres follow edits, and empty ones go away")
    func groupsFollowEdits() async throws {
        let lab = try await DataLab()
        try await lab.scan([
            lab.patch("1", "One", artist: "Nora Vale", album: "Tides", genre: "Folk", track: 1, year: 2020, art: "a"),
            lab.patch("2", "Two", artist: "Nora Vale", album: "Tides", genre: "Folk", track: 2, year: 2020, art: "a"),
            lab.patch("3", "Mix", artist: "Kit", album: "Hits", genre: "Pop", isCompilation: true),
        ])
        #expect(try await lab.store.albums().map(\.title) == ["Hits", "Tides"])
        #expect(try await lab.store.albums(compilationsOnly: true).map(\.title) == ["Hits"])
        #expect(try await lab.store.artists().map(\.name) == ["Kit", "Nora Vale"])
        #expect(try await lab.store.genres().map(\.name) == ["Folk", "Pop"])

        for title in ["One", "Two"] {
            try await lab.store.setEdits(TagEdits(artist: "Ines", album: "Waves", genre: "Jazz", year: .set(1999)), for: lab.id(title))
        }
        let album = try #require(try await lab.store.albums().last)
        #expect(album.title == "Waves" && album.year == 1999 && album.songCount == 2 && album.artworkKey == "a")
        #expect(try await lab.store.artists().map(\.name) == ["Ines", "Kit"])
        #expect(try await lab.store.genres().map(\.name) == ["Jazz", "Pop"])
        let detail = try #require(try await lab.store.album(album.id))
        #expect(detail.discs.count == 1 && detail.discs[0].songs.map(\.row.title) == ["One", "Two"])
        let owner = try #require(album.artistID)
        let artist = try #require(try await lab.store.artist(owner))
        #expect(artist.albums.map(\.title) == ["Waves"])
        #expect(try await lab.store.genre("jazz")?.songs.count == 2)

        for title in ["One", "Two"] { try await lab.store.setEdits(nil, for: lab.id(title)) }
        #expect(try await lab.store.albums().map(\.title) == ["Hits", "Tides"])
        try await lab.expectStoreMatchesDatabase()
    }

    // MARK: Playlists

    @Test("Playlists: create, add, move, remove, rename, pin, duplicate")
    func playlists() async throws {
        let lab = try await DataLab()
        try await lab.scan((1...5).map { lab.patch("\($0)", "S\($0)", album: "Album \($0)", art: "c\($0)") })
        var ids: [UUID] = []
        for n in 1...5 { ids.append(try await lab.id("S\(n)")) }
        let store = lab.store
        let mix = try await store.createPlaylist("Mix", songs: [ids[0], ids[1]])
        #expect(try await store.addSongs([ids[1], ids[2], ids[2]], toPlaylist: mix) == PlaylistAddition(added: 1, alreadyThere: 2))
        #expect(try await store.addSongs([ids[0], ids[3]], toPlaylist: mix, allowingRepeats: true).added == 2)
        func lines() async throws -> [PlaylistItem] { try #require(try await store.playlist(mix)).items }
        func titles() async throws -> [String] { try await lines().map(\.song.title) }
        #expect(try await titles() == ["S1", "S2", "S3", "S1", "S4"])
        #expect(try await store.playlists().first?.coverKeys == ["c1", "c2", "c3", "c4"])

        var items = try await lines()
        try await store.moveItems([items[3].id, items[4].id], before: items[1].id, inPlaylist: mix)
        #expect(try await titles() == ["S1", "S1", "S4", "S2", "S3"])
        items = try await lines()
        try await store.moveItems([items[0].id], before: nil, inPlaylist: mix)
        #expect(try await titles() == ["S1", "S4", "S2", "S3", "S1"])
        items = try await lines()
        try await store.removeItems([items[0].id], fromPlaylist: mix)
        #expect(try await titles() == ["S4", "S2", "S3", "S1"])

        // A song that leaves the library leaves a gap. New songs still go to the end.
        try await store.requestRemoval(of: ids[1])
        #expect(try await titles() == ["S4", "S3", "S1"])
        try await store.finishRemovals(olderThan: 0)
        try await store.addSongs([ids[4]], toPlaylist: mix)
        #expect(try await titles() == ["S4", "S3", "S1", "S5"])

        try await store.renamePlaylist(mix, to: "Night")
        let copy = try await store.duplicatePlaylist(mix, named: "Copy of Night")
        try await store.setPinned(true, playlist: mix)
        #expect(try await store.playlists().map(\.name) == ["Night", "Copy of Night"])
        #expect(try await store.playlist(copy)?.items.map(\.song.title) == ["S4", "S3", "S1", "S5"])
        try await lab.expectStoreMatchesDatabase()
    }

    @Test("A deleted playlist comes back with Undo, and its songs always stay")
    func deletingPlaylists() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("1", "A")])
        let store = lab.store
        let mix = try await store.createPlaylist("Mix", songs: [lab.id("A")])
        try await store.deletePlaylist(mix)
        #expect(try await store.playlists().isEmpty)
        // Finishing the removal of a song must not take away the Undo of the playlist.
        try await store.finishRemovals(olderThan: 0)
        try await store.undoDeletingPlaylist(mix)
        #expect(try await store.playlist(mix)?.items.count == 1)
        try await store.deletePlaylist(mix)
        try await store.finishDeletingPlaylist(mix)
        await #expect(throws: PlaylistProblem.notFound) { try await store.undoDeletingPlaylist(mix) }
        #expect(try await lab.songs() == ["A"])

        // The app ended before Undo was over: the next launch finishes the job.
        let second = try await store.createPlaylist("Second")
        try await store.deletePlaylist(second)
        let nextLaunch = LibraryStore(container: lab.container)
        try await nextLaunch.finishRemovals(olderThan: 0)
        #expect(try ModelContext(lab.container).fetchCount(FetchDescriptor<Playlist>()) == 0)
    }

    @Test("A smart playlist follows the library, and cannot be filled by hand")
    func smartPlaylists() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("1", "A"), lab.patch("2", "B", codec: .mp3), lab.patch("3", "C", rate: 96_000)])
        let store = lab.store
        let smart = try await store.createSmartPlaylist("Lossless", rules: SmartRules(conditions: [.losslessOrBetter], order: .title))
        #expect(try await store.playlist(smart)?.items.map(\.song.title) == ["A", "C"])
        #expect(try await store.playlists().first?.songCount == 2)
        await #expect(throws: PlaylistProblem.isSmart) { try await store.addSongs([UUID()], toPlaylist: smart) }
        try await store.setRules(SmartRules(conditions: [.hiRes]), playlist: smart)
        #expect(try await store.playlist(smart)?.items.map(\.song.title) == ["C"])
        #expect(try await LibraryStore(container: lab.container).playlist(smart)?.rules == SmartRules(conditions: [.hiRes]))
        #expect(try await store.smartCollections().first { $0.collection == .hiResOnly }?.songCount == 1)
        #expect(try await store.songs(in: .missingArtwork).count == 3)
    }

    // MARK: Removed songs

    @Test("More songs than one batch leave together, and one Undo brings all of them back")
    func removingMany() async throws {
        let lab = try await DataLab()
        try await lab.scan((0..<620).map { lab.patch("\($0).flac", "Song \($0)") })
        let all = try await lab.store.songs(SongQuery()).map(\.id)
        #expect(all.count == 620)
        try await lab.store.requestRemoval(of: Array(all.dropLast(5)))
        #expect(try await lab.store.songs(SongQuery()).map(\.id) == all.suffix(5))
        try await lab.store.undoRemoval(of: Array(all.dropLast(5)))
        #expect(try await lab.store.songs(SongQuery()).map(\.id) == all)
    }

    @Test("Restore brings back favorite, plays, edits and lyrics, and the next scan changes nothing")
    func restoring() async throws {
        let lab = try await DataLab()
        let patch = lab.patch("a.flac", "A", artist: "X", album: "Y", art: "c", lyrics: "la la")
        try await lab.scan([patch, lab.patch("b.flac", "B")])
        let store = lab.store, id = try await lab.id("A")
        try await store.setFavorite(true, for: id)
        for _ in 0..<3 { try await store.countPlay(of: id) }
        try await store.setEdits(TagEdits(title: "My Name"), for: id)
        let before = try #require(try await store.details(of: id))

        try await store.requestRemoval(of: id)
        try await store.finishRemovals(olderThan: 0)
        #expect(try await store.albums().isEmpty)
        try await lab.scan([patch]) // the file is still in the folder
        #expect(try await lab.songs() == ["B"])
        #expect(try await store.known(in: lab.source.id).ignoredPaths == ["a.flac"])
        let removed = try await store.removedSongs()
        #expect(removed.map(\.title) == ["My Name"] && removed.first?.artist == "X" && removed.first?.sourceName == "Music")

        try await store.restore([try #require(removed.first).id])
        #expect(try await store.removedSongs().isEmpty)
        // The album had no song left, so it was made again. Everything the user owns is as it was.
        var after = before
        after.albumID = try await store.albums().first?.id
        after.artistID = try await store.artists().first?.id
        #expect(after.albumID != nil && after.artistID != nil)
        #expect(try await store.details(of: id) == after)
        #expect(try await store.onRepeat().first?.plays == 3)
        try await lab.scan([patch, lab.patch("b.flac", "B")])
        #expect(try await store.details(of: id) == after)
        #expect(try await store.songCount() == 2)
        #expect(try await store.known(in: lab.source.id).ignoredPaths.isEmpty)
        try await lab.expectStoreMatchesDatabase()
    }

    // MARK: Song info

    @Test("Song details show the file's tags and the edited ones, and one field can be reset")
    func details() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("Jazz/a.flac", "A", artist: "X", track: 3, lyrics: "words")])
        let store = lab.store, id = try await lab.id("A")
        try await store.createPlaylist("Mix", songs: [id])
        let file = try #require(try await store.details(of: id)).tags.file
        var wanted = file
        wanted.title = "B"
        wanted.track = nil
        try await store.setEdits(TagEdits(from: file, to: wanted), for: id)
        var details = try #require(try await store.details(of: id))
        #expect(details.song.title == "B" && details.tags.fileValue(.title) == "A" && details.tags.editedValue(.title) == "B")
        #expect(details.tags.editedValue(.track)?.isEmpty == true && details.tags.editedValue(.artist) == nil)
        #expect(details.path == "Jazz/a.flac" && details.sourceName == "Music" && details.lyrics == "words")
        #expect(details.playlists == ["Mix"])
        try await store.setEdits(details.tags.edits.resetting(.title), for: id)
        details = try #require(try await store.details(of: id))
        #expect(details.song.title == "A" && details.tags.edits == TagEdits(track: .clear))
        #expect(try await store.details(of: UUID()) == nil)
    }

    // MARK: Search, folders, storage, widgets

    @Test("Search follows edits and removals")
    func search() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("1", "Halo", artist: "Beyoncé", album: "Sasha"), lab.patch("2", "আমার সোনার গান", artist: "রফি")])
        #expect(try await lab.store.search("beyonce").artists.map(\.name) == ["Beyoncé"])
        #expect(try await lab.store.search("সোনার").songs.count == 1)
        try await lab.store.setEdits(TagEdits(title: "Glow"), for: lab.id("Halo"))
        #expect(try await lab.store.search("halo").isEmpty)
        #expect(try await lab.store.search("glow").songs.count == 1)
        try await lab.store.requestRemoval(of: lab.id("Glow"))
        #expect(try await lab.store.search("glow").isEmpty)
    }

    @Test("Folders, formats, storage, totals and the widget file")
    func overview() async throws {
        let lab = try await DataLab()
        try await lab.scan([lab.patch("Jazz/Live/1.flac", "A", size: 10), lab.patch("Jazz/2.flac", "B", size: 20),
                            lab.patch("3.mp3", "C", codec: .mp3, size: 5, availability: .damaged)])
        let store = lab.store
        #expect(try await store.folder(in: lab.source.id).folders.map(\.songCount) == [2])
        #expect(try await store.folder("Jazz", in: lab.source.id).songs.map(\.title) == ["B"])
        #expect(try await store.songIDs(inFolder: "Jazz", of: lab.source.id).count == 2)
        try await store.setAvailability(.sourceMissing, for: [lab.id("A")])
        let usage = try #require(try await store.storage().first)
        #expect(usage.songCount == 3 && usage.size == 35 && usage.missingCount == 1 && usage.problemCount == 1)
        #expect(usage.lastScanAt != nil)
        #expect(try await store.formats().map(\.codec) == [.flac, .mp3])
        #expect(try await store.totals().songs == 3)
        try await store.countPlay(of: lab.id("B"))
        let snapshot = try await store.widgetSnapshot(nowPlaying: lab.id("B"), isPlaying: true, elapsed: 4)
        #expect(snapshot.recent.map(\.title) == ["B"] && snapshot.nowPlaying?.title == "B" && snapshot.elapsed == 4)
    }

    // MARK: Safety

    @Test("Scans, edits, moves and removals never lose favorites, plays or playlists")
    func nothingIsLost() async throws {
        let lab = try await DataLab()
        let store = lab.store
        var random = SystemRandomNumberGenerator()
        func file(_ n: Int, _ path: String? = nil) -> TrackPatch {
            lab.patch(path ?? "\(n).flac", "Song \(n)", artist: "Artist \(n % 7)", album: "Album \(n % 11)", genre: "G\(n % 3)")
        }
        try await lab.scan((0..<120).map { file($0) })
        let ids = try await store.songIDs(SongQuery(mergesDuplicates: false))
        let loved = Array(ids.shuffled(using: &random).prefix(40))
        try await store.setFavorite(true, for: loved)
        for id in loved.prefix(10) { try await store.countPlay(of: id) }
        let mix = try await store.createPlaylist("Mix", songs: loved)
        let facts = Dictionary(uniqueKeysWithValues: try await store.facts(ids).map { ($0.id, $0) })

        for round in 0..<25 {
            let n = Int.random(in: 0..<120, using: &random), id = try #require(ids.randomElement(using: &random))
            switch round % 6 {
            case 0: try await lab.scan((0..<120).map { file($0) })
            case 1: try await store.setEdits(TagEdits(title: "New \(n)", artist: "Artist \(n % 9)", album: "Other \(n % 4)"), for: id)
            case 2:
                var moved = file(n, "moved \(round).flac")
                moved.existingID = id
                try await lab.scan([moved])
            case 3:
                try await store.requestRemoval(of: id)
                try await store.undoRemoval(of: id)
            case 4:
                try await store.setAvailability(.sourceMissing, for: [id])
                try await store.refreshDuplicates()
            default: try await store.setEdits(nil, for: id)
            }
        }
        for now in try await store.facts(ids) {
            let old = try #require(facts[now.id])
            #expect(now.isFavorite == old.isFavorite && now.playCount == old.playCount && now.addedAt == old.addedAt)
        }
        #expect(try await store.facts(ids).count == 120)
        #expect(try await store.playlist(mix)?.items.map(\.song.id) == loved)
        try await lab.expectStoreMatchesDatabase()
    }

    @Test("A song removed or edited during a scan stays as the user left it")
    func userWinsOverScan() async throws {
        let lab = try await DataLab()
        let patches = [lab.patch("1", "A"), lab.patch("2", "B")]
        try await lab.scan(patches)
        let a = try await lab.id("A"), b = try await lab.id("B")
        var late = patches
        late[0].existingID = a
        late[1].existingID = b
        try await lab.store.requestRemoval(of: a)
        try await lab.store.finishRemovals(olderThan: 0)
        try await lab.store.setEdits(TagEdits(title: "Mine"), for: b)
        try await lab.scan(late)
        #expect(try await lab.songs() == ["Mine"])
    }
}

extension DataLab {
    /// The store answers many questions from memory. A second store reads the same database afresh,
    /// so any difference means that memory and database went apart.
    func expectStoreMatchesDatabase(_ place: SourceLocation = #_sourceLocation) async throws {
        let fresh = LibraryStore(container: container)
        #expect(try await store.albums() == fresh.albums(), sourceLocation: place)
        #expect(try await store.artists() == fresh.artists(), sourceLocation: place)
        #expect(try await store.genres() == fresh.genres(), sourceLocation: place)
        #expect(try await store.totals() == fresh.totals(), sourceLocation: place)
        #expect(try await store.storage() == fresh.storage(), sourceLocation: place)
        #expect(try await store.folder(in: source.id) == fresh.folder(in: source.id), sourceLocation: place)
        let playlists = try await store.playlists()
        #expect(try await fresh.playlists() == playlists, sourceLocation: place)
        for playlist in playlists {
            #expect(try await store.playlist(playlist.id) == fresh.playlist(playlist.id), sourceLocation: place)
        }
        let context = ModelContext(container)
        let albums = try await store.albums(merging: false).count
        #expect(try context.fetchCount(FetchDescriptor<Album>()) == albums, sourceLocation: place)
    }
}
