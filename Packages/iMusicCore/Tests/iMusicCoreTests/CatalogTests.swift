import Foundation
import Testing
@testable import iMusicCore

/// Fills a catalog the way the database does: an album and an artist are made when a song needs them.
struct CatalogMaker {
    var catalog = LibraryCatalog()
    let source = UUID()

    @discardableResult
    mutating func add(
        _ title: String, artist: String = "", album: String = "", albumArtist: String = "", genre: String = "",
        year: Int? = nil, track: Int? = nil, disc: Int? = nil, path: String? = nil, duration: Double = 200,
        codec: TrackCodec = .flac, rate: Double = 44_100, size: Int64? = 1_000, art: String? = nil,
        plays: Int = 0, lastPlayed: Date? = nil, added: Date = .base, isFavorite: Bool = false,
        isCompilation: Bool = false, isPreferred: Bool = true, availability: Availability = .ready
    ) -> UUID {
        let key = TextKey.album(title: album, albumArtist: albumArtist, artist: artist, isCompilation: isCompilation)
        let owner = self.artist(albumArtist.isEmpty && !isCompilation ? artist : albumArtist)
        var albumID: UUID?
        if let key {
            let group = catalog.album(matching: key)
                ?? CatalogGroup(id: UUID(), matchKey: key, name: album, sortName: TextKey.sort(album), artistID: owner)
            catalog.setAlbum(group)
            albumID = group.id
        }
        let facts = TrackFacts(
            title: title, artist: artist, album: album, albumArtist: albumArtist, genre: genre, year: year,
            trackNumber: track, discNumber: disc, duration: duration,
            format: AudioFormat(codec: codec, sampleRate: rate), availability: availability, isFavorite: isFavorite,
            playCount: plays, lastPlayedAt: lastPlayed, addedAt: added
        )
        catalog.set(CatalogSong(
            facts: facts, locationKey: LocationKey.file(source: source, path: path ?? "\(facts.id).flac"),
            sourceID: source, albumID: albumID, artistID: self.artist(artist), isCompilation: isCompilation,
            artworkKey: art, fileSize: size, sortTitle: TextKey.sort(title), isPreferredCopy: isPreferred, isRemoved: false
        ))
        return facts.id
    }

    private mutating func artist(_ name: String) -> UUID? {
        let key = TextKey.match(name)
        guard !key.isEmpty else { return nil }
        if let known = catalog.artist(matching: key) { return known.id }
        let group = CatalogGroup(id: UUID(), matchKey: key, name: name, sortName: TextKey.sort(name))
        catalog.setArtist(group)
        return group.id
    }

    mutating func playlist(_ name: String, _ songs: [UUID] = [], rules: SmartRules? = nil, isPinned: Bool = false) -> UUID {
        let playlist = CatalogPlaylist(id: UUID(), name: name, createdAt: .base, isPinned: isPinned, rules: rules,
                                       links: songs.map { .init(id: UUID(), songID: $0) }, isRemoved: false)
        catalog.setPlaylist(playlist)
        return playlist.id
    }

    static func large() -> CatalogMaker {
        var maker = CatalogMaker()
        for n in 0..<10_000 {
            maker.add("Song \(n)", artist: "Artist \(n % 300)", album: "Album \(n % 800)", genre: "Genre \(n % 20)",
                      track: n / 800, path: "Folder \(n % 50)/Disc \(n % 3)/\(n).flac", art: "cover\(n % 800)")
        }
        return maker
    }
}

@Suite("Catalog lists")
struct CatalogTests {
    @Test("Albums sort by title, artist, year and newest song")
    func albumSorts() {
        var maker = CatalogMaker()
        maker.add("x", artist: "Zoe", album: "The Alpha", year: 2001, added: .base)
        maker.add("x", artist: "Amy", album: "Beta", year: 2020, added: .base + 20)
        maker.add("x", artist: "Mia", album: "Gamma", added: .base + 10)
        maker.add("y", artist: "Zoe", album: "The Alpha", year: 2001, added: .base + 30)
        func titles(_ sort: AlbumSort) -> [String] { maker.catalog.albumRows(sort: sort).map(\.title) }
        #expect(titles(.title) == ["The Alpha", "Beta", "Gamma"])
        #expect(titles(.artist) == ["Beta", "Gamma", "The Alpha"])
        #expect(titles(.year) == ["Beta", "The Alpha", "Gamma"])
        #expect(titles(.recentlyAdded) == ["The Alpha", "Beta", "Gamma"])
        #expect(maker.catalog.albumRows().first?.section == "A")
    }

    @Test("An album shows its discs and tracks in order, and a compilation stays one album")
    func albumDetail() throws {
        var maker = CatalogMaker()
        let last = maker.add("Two One", artist: "B", album: "Hits", track: 1, disc: 2, isCompilation: true)
        let second = maker.add("One Two", artist: "A", album: "Hits", year: 1999, track: 2, disc: 1, art: "late", isCompilation: true)
        let first = maker.add("One One", artist: "C", album: "Hits", track: 1, isCompilation: true) // no disc number
        let album = try #require(maker.catalog.albumRows(compilationsOnly: true).first)
        #expect(maker.catalog.albumRows().count == 1)
        #expect(album.artist.isEmpty && album.isCompilation && album.year == 1999 && album.artworkKey == "late")
        let detail = try #require(maker.catalog.albumDetail(album.id))
        #expect(detail.discs.map(\.number) == [1, 2])
        #expect(detail.songIDs == [first, second, last])
        #expect(detail.discs[0].songs.map(\.number) == [1, 2])
    }

    @Test("An artist has own albums, albums of others, and songs without an album")
    func artistDetail() throws {
        var maker = CatalogMaker()
        let old = maker.add("a", artist: "Nora Vale", album: "First", year: 2001)
        let new = maker.add("b", artist: "Nora Vale", album: "Second", year: 2010, plays: 3)
        let guest = maker.add("c", artist: "Someone", album: "Second", albumArtist: "Nora Vale", year: 2010)
        let mix = maker.add("d", artist: "nora vale", album: "Mix", isCompilation: true)
        maker.add("e", artist: "Other", album: "Mix", isCompilation: true)
        let loose = maker.add("f", artist: "Nora Vale")
        let row = try #require(maker.catalog.artistRows().first { $0.name == "Nora Vale" })
        #expect(row.albumCount == 2 && row.songCount == 6 - 1)
        let detail = try #require(maker.catalog.artistDetail(row.id))
        #expect(detail.albums.map(\.title) == ["Second", "First"])
        #expect(detail.appearsOn.map(\.title) == ["Mix"])
        #expect(detail.appearsOn.first?.songCount == 2)
        #expect(detail.looseSongs.map(\.id) == [loose])
        #expect(detail.mostPlayed.map(\.id) == [new])
        #expect(detail.songIDs == [new, guest, old, mix, loose])
    }

    @Test("Spellings of one genre are one genre, and songs without a genre come last")
    func genres() throws {
        var maker = CatalogMaker()
        maker.add("a", artist: "x", album: "1", genre: "Hip Hop")
        maker.add("b", artist: "y", album: "2", genre: "Hip Hop")
        maker.add("c", artist: "x", album: "1", genre: "hip  hop")
        maker.add("d", genre: "Zouk")
        maker.add("e")
        let rows = maker.catalog.genreRows()
        #expect(rows.map(\.name) == ["Hip Hop", "Zouk", ""])
        let detail = try #require(maker.catalog.genreDetail(rows[0].id))
        #expect(detail.genre.songCount == 3 && detail.genre.albumCount == 2 && detail.genre.artistCount == 2)
        #expect(detail.songs.map(\.title) == ["a", "b", "c"])
        #expect(detail.albums.count == 2 && detail.artists.count == 2)
    }

    @Test("Folders count the songs inside them")
    func folders() {
        var maker = CatalogMaker()
        let root = maker.add("r", path: "root.flac")
        let two = maker.add("t2", path: "Jazz/2.flac"), ten = maker.add("t10", path: "Jazz/10.flac")
        let live = maker.add("l", path: "Jazz/Live/1.flac")
        maker.add("x", path: "Jazz 2/1.flac", isPreferred: false)
        let top = maker.catalog.folder("", in: maker.source)
        #expect(top.folders.map(\.name) == ["Jazz", "Jazz 2"])
        #expect(top.folders.map(\.songCount) == [3, 1])
        #expect(top.songs.map(\.id) == [root] && top.songCount == 5)
        let jazz = maker.catalog.folder("Jazz", in: maker.source)
        #expect(jazz.songs.map(\.id) == [two, ten])
        #expect(jazz.folders == [FolderRow(path: "Jazz/Live", name: "Live", songCount: 1)])
        #expect(maker.catalog.songIDs(inFolder: "Jazz", of: maker.source) == [two, ten, live])
        #expect(maker.catalog.folder("", in: UUID()).songCount == 0)
    }

    @Test("Storage counts every copy, and missing and broken songs")
    func usage() throws {
        var maker = CatalogMaker()
        maker.add("a", size: 10)
        maker.add("b", size: 20, isPreferred: false, availability: .sourceMissing)
        maker.add("c", codec: .mp3, size: nil, availability: .damaged)
        let empty = SourceUsage(id: maker.source, kind: .linkedFolder, name: "Music", isConnected: true, lastScanAt: nil)
        let usage = try #require(maker.catalog.usage(of: [empty]).first)
        #expect(usage.songCount == 3 && usage.size == 30 && usage.missingCount == 1 && usage.problemCount == 1)
        #expect(maker.catalog.formatRows().map(\.songCount) == [2, 1])
        let totals = maker.catalog.totals()
        #expect(totals.songs == 2 && totals.size == 30 && totals.lossless == 1)
    }

    @Test("A playlist keeps its order and repeats, and shows the covers of its first four albums")
    func playlists() throws {
        var maker = CatalogMaker()
        let songs = (0..<6).map { maker.add("s\($0)", artist: "a", album: "album \($0 / 2 * 2 + ($0 > 3 ? $0 : 0))", art: "c\($0)") }
        let mix = maker.playlist("Mix", [songs[2], songs[0], songs[1], songs[2], songs[4], songs[5]])
        _ = maker.playlist("Zebra", isPinned: true)
        let smart = maker.playlist("Auto", rules: SmartRules(conditions: [.losslessOrBetter], order: .title, limit: 2))
        #expect(maker.catalog.playlistRows(now: .base).map(\.name) == ["Zebra", "Auto", "Mix"])
        let detail = try #require(maker.catalog.playlistDetail(mix, now: .base))
        #expect(detail.items.map(\.song.id) == [songs[2], songs[0], songs[1], songs[2], songs[4], songs[5]])
        #expect(Set(detail.items.map(\.id)).count == 6)
        #expect(detail.playlist.coverKeys == ["c2", "c0", "c4", "c5"])
        #expect(try #require(maker.catalog.playlistDetail(smart, now: .base)).items.map(\.song.id) == [songs[0], songs[1]])

        maker.catalog.removeSong(songs[2])
        #expect(maker.catalog.playlistDetail(mix, now: .base)?.items.count == 4)
    }

    @Test("Smart collections follow favorites, plays, dates and covers")
    func collections() {
        var maker = CatalogMaker()
        let now = Date.base + 400 * 86_400
        let forgotten = maker.add("forgotten", art: "x", plays: 2, lastPlayed: .base, isFavorite: true)
        let long = maker.add("long", duration: 700, rate: 96_000, plays: 1, lastPlayed: now, added: now)
        func ids(_ collection: SmartCollection) -> [UUID] { maker.catalog.songs(in: collection, now: now).map(\.id) }
        #expect(ids(.forgottenFavorites) == [forgotten])
        #expect(ids(.hiResOnly) == [long] && ids(.overTenMinutes) == [long] && ids(.addedThisMonth) == [long])
        #expect(ids(.missingArtwork) == [long] && ids(.neverPlayed).isEmpty)
        #expect(maker.catalog.collectionRows(now: now).map(\.songCount) == [1, 0, 1, 1, 1, 1])
    }

    @Test("The fast sorting gives the same list as SmartRules", arguments: SmartRules.Order.allCases)
    func sameAsSmartRules(order: SmartRules.Order) {
        var maker = CatalogMaker(), random = SeededRandom(3)
        for _ in 0..<300 {
            maker.add(["The One", "one", "Two 10", "Two 2", "আমার"].randomElement(using: &random) ?? "",
                      artist: ["", "The B", "b", "Ö", "a"].randomElement(using: &random) ?? "",
                      duration: Double.random(in: 1...3, using: &random).rounded(),
                      plays: Int.random(in: 0...2, using: &random),
                      lastPlayed: Bool.random(using: &random) ? .base + Double(Int.random(in: 0...2, using: &random)) : nil,
                      added: .base + Double(Int.random(in: 0...2, using: &random)))
        }
        let rules = SmartRules(match: .any, conditions: [.neverPlayed, .longerThan(seconds: 1)], order: order, limit: 200)
        #expect(maker.catalog.songs(fitting: rules, now: .base).map(\.id)
            == rules.songs(from: maker.catalog.songs.values.map(\.facts), now: .base).map(\.id))
    }

    @Test("A station is offered only when it can be built, with the same number of songs")
    func stations() throws {
        var maker = CatalogMaker()
        for n in 0..<20 { maker.add("j\(n)", artist: "Jay", genre: n < 15 ? "Jazz" : "") }
        for n in 0..<12 { maker.add("k\(n)", artist: "Kay", genre: "jazz") }
        for n in 0..<5 { maker.add("l\(n)", artist: "Lou", genre: "Folk") }
        let rows = maker.catalog.stationRows()
        #expect(rows.map(\.name) == ["Jay", "Kay", "Jazz"])
        var random = SeededRandom(7)
        for row in rows {
            guard case .ready(let songs) = maker.catalog.station(row.seed, limit: 1_000, using: &random) else {
                Issue.record("No station for \(row.name)")
                continue
            }
            #expect(songs.count == row.songCount)
        }
        #expect(maker.catalog.station(.artist("Lou"), using: &random) == .notEnough(have: 5, need: 25))
    }

    @Test("Search finds songs, albums, artists and playlists, with accents and in Bangla")
    func search() throws {
        var maker = CatalogMaker()
        let halo = maker.add("Halo", artist: "Beyoncé", album: "Sasha")
        let bangla = maker.add("আমার সোনার গান", artist: "রফি", album: "বর্ষার চিঠি")
        maker.add("Nora", artist: "Somebody", album: "Nora Songs")
        maker.add("Undertow", artist: "Nora Vale", album: "Tidal Memory")
        let list = maker.playlist("Café evening", [halo])
        let index = CatalogSearch(maker.catalog)
        func find(_ text: String) -> SearchResults { index.results(for: text, in: maker.catalog, now: .base) }
        let beyonce = find("beyonce")
        #expect(beyonce.songs.map(\.id) == [halo] && beyonce.albums.map(\.title) == ["Sasha"])
        guard case .artist(let artist)? = beyonce.best else { Issue.record("No best artist"); return }
        #expect(artist.name == "Beyoncé")
        #expect(find("সোনার").songs.map(\.id) == [bangla])
        #expect(find("রফি").artists.count == 1)
        #expect(find("cafe").playlists.map(\.id) == [list])
        guard case .playlist? = find("cafe").best else { Issue.record("No best playlist"); return }
        guard case .song(let exact)? = find("nora").best else { Issue.record("An exact title wins"); return }
        #expect(exact.title == "Nora")
        #expect(find("  ").isEmpty && find("zzz").best == nil)
    }

    @Test("The search version changes with names, not with favorites and plays")
    func searchVersion() throws {
        var maker = CatalogMaker()
        let id = maker.add("a")
        let version = maker.catalog.searchVersion
        var song = try #require(maker.catalog.songs[id])
        song.facts.isFavorite = true
        song.facts.playCount = 4
        maker.catalog.set(song)
        #expect(maker.catalog.searchVersion == version)
        song.facts.title = "b"
        maker.catalog.set(song)
        #expect(maker.catalog.searchVersion != version)
    }

    @Test("A search shows the year, length and counts of now, without a new index")
    func searchRowsAreCurrent() throws {
        var maker = CatalogMaker()
        let id = maker.add("a", artist: "Guest", album: "Blue", albumArtist: "Owner", year: 1990, duration: 100)
        let index = CatalogSearch(maker.catalog)
        var song = try #require(maker.catalog.songs[id])
        song.facts.year = 2001
        song.facts.duration = 250
        maker.catalog.set(song)
        #expect(index.version == maker.catalog.searchVersion, "names did not change")
        let album = try #require(index.results(for: "blue", in: maker.catalog, now: .base).albums.first)
        #expect(album.year == 2001 && album.duration == 250)
        let owner = try #require(index.results(for: "owner", in: maker.catalog, now: .base).artists.first)
        #expect(owner == maker.catalog.artistRows().first { $0.name == "Owner" })
        maker.catalog.removeSong(id)
        #expect(index.results(for: "blue", in: maker.catalog, now: .base).albums.isEmpty)
    }

    @Test("A genre counts the artists that it lists, and an album owner is shown as the album writes it")
    func albumOwners() throws {
        var maker = CatalogMaker()
        let id = maker.add("a", artist: "Guest", album: "Blue", albumArtist: "Owner", genre: "Jazz")
        let genre = try #require(maker.catalog.genreRows().first)
        #expect(genre.artistCount == 2)
        #expect(maker.catalog.genreDetail(genre.id)?.artists.count == 2)
        var song = try #require(maker.catalog.songs[id])
        song.facts.albumArtist = "OWNER"
        maker.catalog.set(song)
        #expect(maker.catalog.artistRows().map(\.name).sorted() == ["Guest", "OWNER"])
    }

    @Test("Albums and artists without songs are found")
    func emptyGroups() {
        var maker = CatalogMaker()
        let id = maker.add("a", artist: "x", album: "one")
        maker.add("b", artist: "x")
        #expect(maker.catalog.emptyAlbums.isEmpty && maker.catalog.emptyArtists.isEmpty)
        maker.catalog.removeSong(id)
        #expect(maker.catalog.emptyAlbums.count == 1 && maker.catalog.emptyArtists.isEmpty)
    }

    @Test("Widgets get only songs that can play")
    func widgets() {
        var maker = CatalogMaker()
        let a = maker.add("a", art: "k", plays: 1, lastPlayed: .base, isFavorite: true)
        let b = maker.add("b", plays: 1, lastPlayed: .base + 5)
        maker.add("c", plays: 1, lastPlayed: .base + 9, isFavorite: true, availability: .sourceMissing)
        let snapshot = maker.catalog.widgetSnapshot(nowPlaying: a, isPlaying: true, elapsed: 3, asOf: .base)
        #expect(snapshot.recent.map(\.id) == [b, a] && snapshot.favorites.map(\.id) == [a])
        #expect(snapshot.nowPlaying?.artworkFile == "k.heic" && snapshot.duration == 200)
        #expect(!maker.catalog.widgetSnapshot(nowPlaying: nil, isPlaying: true, elapsed: 3, asOf: .base).isPlaying)
    }

    @Test("Edit Tags shows both values, saves only what differs, and resets one field")
    func editableTags() {
        let file = TrackTags(title: "A", artist: "B", track: 3, year: 1999)
        var wanted = file
        wanted.title = "New"
        wanted.year = nil
        let edits = TagEdits(from: file, to: wanted)
        #expect(edits == TagEdits(title: "New", year: .clear))
        let tags = EditableTags(file: file, edits: edits)
        #expect(tags.effective == wanted)
        #expect(tags.fileValue(.title) == "A" && tags.editedValue(.title) == "New")
        #expect(tags.editedValue(.year)?.isEmpty == true && tags.fileValue(.year) == "1999")
        #expect(tags.editedValue(.artist) == nil)
        #expect(edits.resetting(.title).resetting(.year).isEmpty)
    }

    @Test("Section letters", arguments: [
        ("The Alpha", "A"), ("émile", "E"), ("9 Lives", "#"), ("", "#"), ("আমার", "আ"), ("(Live)", "#"),
    ])
    func sections(name: String, letter: String) { #expect(SectionKey.letter(for: name) == letter) }

    @Test("File names without their ending", arguments: [
        ("S/a/b.c.flac", "b.c"), ("S/.hidden", ".hidden"), ("S/song", "song"), ("m:12", ""),
    ])
    func fileNames(key: String, name: String) { #expect(LocationKey.fileName(in: key) == name) }

    @Test("10,000 songs: every list is quick")
    func large() {
        let maker = CatalogMaker.large()
        var index: CatalogSearch?
        func check(_ name: String, under limit: Duration, _ work: () -> Void) {
            let time = ContinuousClock().measure(work)
            #expect(time < limit, "\(name) took \(time)")
        }
        // Debug builds on a shared machine. An iPhone release build is far faster.
        check("albums", under: .seconds(1)) { #expect(maker.catalog.albumRows().count == 800 * 3) }
        check("artists", under: .seconds(1)) { #expect(maker.catalog.artistRows().count == 300) }
        check("genres", under: .seconds(1)) { #expect(maker.catalog.genreRows().count == 20) }
        check("folder", under: .seconds(1)) { #expect(maker.catalog.folder("", in: maker.source).folders.count == 50) }
        check("collections", under: .seconds(2)) { #expect(maker.catalog.collectionRows(now: .base).count == 6) }
        check("stations", under: .seconds(1)) { #expect(!maker.catalog.stationRows().isEmpty) }
        check("search index", under: .seconds(3)) { index = CatalogSearch(maker.catalog) }
        check("search", under: .milliseconds(500)) {
            #expect(index?.results(for: "song 99", in: maker.catalog, now: .base).songs.first?.title == "Song 99")
        }
    }
}
