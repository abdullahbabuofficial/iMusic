import Foundation

// Albums, artists, genres, formats and totals.

extension LibraryCatalog {
    // MARK: Albums

    public func albumRows(sort: AlbumSort = .title, compilationsOnly: Bool = false, merging: Bool = true) -> [AlbumRow] {
        let rows = albumRows(of: visible(merging: merging)).filter { !compilationsOnly || $0.isCompilation }
        return sorted(rows, by: sort)
    }

    public func albumDetail(_ id: UUID, merging: Bool = true) -> AlbumDetail? {
        let songs = visible(merging: merging).filter { $0.albumID == id }.sorted(by: Self.byTrackNumber)
        guard let album = albums[id], let first = songs.first else { return nil }
        let discs = Dictionary(grouping: songs) { $0.facts.discNumber ?? 1 }
        return AlbumDetail(
            album: albumRow(album, songs),
            genre: songs.lazy.map(\.facts.genre).first { !$0.isEmpty } ?? first.facts.genre,
            discs: discs.keys.sorted().map { number in
                AlbumDetail.Disc(number: number, songs: (discs[number] ?? []).map {
                    AlbumDetail.Song(number: $0.facts.trackNumber, row: $0.row)
                })
            }
        )
    }

    /// One row for each album that has a song in `songs`, in no order.
    func albumRows(of songs: [CatalogSong]) -> [AlbumRow] {
        Dictionary(grouping: songs) { $0.albumID }.compactMap { id, songs in
            guard let id, let album = albums[id] else { return nil }
            return albumRow(album, songs.sorted(by: Self.byTrackNumber))
        }
    }

    /// Year, cover and spelling come from the songs, so they are never older than the last edit.
    /// - Parameter songs: in album order, at least one.
    private func albumRow(_ album: CatalogGroup, _ songs: [CatalogSong]) -> AlbumRow {
        let named = songs.lazy.map(\.facts.albumArtist).first { !$0.isEmpty }
        let isCompilation = songs.contains(where: \.isCompilation)
        return AlbumRow(
            id: album.id, title: songs.first?.facts.album ?? album.name,
            artist: named ?? (isCompilation ? "" : songs.first?.facts.artist ?? ""), artistID: album.artistID,
            year: songs.lazy.compactMap(\.facts.year).first, artworkKey: songs.lazy.compactMap(\.artworkKey).first,
            songCount: songs.count, duration: songs.reduce(0) { $0 + $1.facts.duration },
            addedAt: songs.lazy.map(\.facts.addedAt).max() ?? .distantPast, isCompilation: isCompilation,
            section: SectionKey.letter(forSortKey: album.sortName)
        )
    }

    func sorted(_ rows: [AlbumRow], by sort: AlbumSort) -> [AlbumRow] {
        func title(_ row: AlbumRow) -> String { albums[row.id]?.sortName ?? "" }
        /// Compilations and unknown artists come last.
        func artist(_ row: AlbumRow) -> String { row.artistID.flatMap { artists[$0]?.sortName } ?? "\u{10FFFD}" }
        func byTitle(_ a: AlbumRow, _ b: AlbumRow) -> Bool {
            let left = (title(a), artist(a)), right = (title(b), artist(b))
            return left == right ? a.id.uuidString < b.id.uuidString : left < right
        }
        return rows.sorted { a, b in
            switch sort {
            case .title: break
            case .artist:
                let left = (artist(a), a.year ?? .max), right = (artist(b), b.year ?? .max)
                if left != right { return left < right }
            case .year:
                if a.year != b.year { return (a.year ?? .min) > (b.year ?? .min) }
            case .recentlyAdded:
                if a.addedAt != b.addedAt { return a.addedAt > b.addedAt }
            }
            return byTitle(a, b)
        }
    }

    // MARK: Artists

    public func artistRows(merging: Bool = true) -> [ArtistRow] { artistRows(of: visible(merging: merging)) }

    public func artistDetail(_ id: UUID, merging: Bool = true) -> ArtistDetail? {
        let all = visible(merging: merging)
        let songs = all.filter { belongs($0, to: id) }
        guard let artist = artistRows(of: songs).first(where: { $0.id == id }) else { return nil }
        // Count the whole album, also when others sing on it.
        let albumIDs = Set(songs.compactMap(\.albumID))
        let rows = sorted(albumRows(of: all.filter { $0.albumID.map(albumIDs.contains) ?? false }), by: .year)
        let own = rows.filter { $0.artistID == id }, others = rows.filter { $0.artistID != id }
        let loose = songs.filter { $0.albumID == nil }.sorted(by: Self.byTitle)
        let inAlbum = Dictionary(grouping: songs) { $0.albumID }
        let ordered = (own + others).flatMap { (inAlbum[$0.id] ?? []).sorted(by: Self.byTrackNumber) } + loose
        return ArtistDetail(artist: artist, albums: own, appearsOn: others, looseSongs: loose.map(\.row),
                            mostPlayed: Self.mostPlayed(songs, limit: 10), songIDs: ordered.map(\.id))
    }

    /// Who plays the song, and whose album it is on.
    func artists(of song: CatalogSong) -> [UUID] {
        let owner = song.albumID.flatMap { albums[$0]?.artistID }
        return [song.artistID, owner == song.artistID ? nil : owner].compactMap(\.self)
    }

    /// Their own songs, and every song on their albums.
    private func belongs(_ song: CatalogSong, to artistID: UUID) -> Bool {
        song.artistID == artistID || song.albumID.flatMap { albums[$0]?.artistID } == artistID
    }

    /// By name.
    func artistRows(of songs: [CatalogSong]) -> [ArtistRow] {
        var songsOf: [UUID: [CatalogSong]] = [:]
        for song in songs {
            for artist in artists(of: song) { songsOf[artist, default: []].append(song) }
        }
        return songsOf.compactMap { id, songs -> (key: String, row: ArtistRow)? in
            guard let artist = artists[id] else { return nil }
            let own = songs.filter { $0.albumID.flatMap { albums[$0]?.artistID } == id }
            // Some artists only own albums. Then the name is written in the album artist.
            let spellings = songs.compactMap { $0.artistID == id ? $0.facts.artist : nil }
                + own.map(\.facts.albumArtist).filter { !$0.isEmpty }
            let cover = songs.filter { $0.artworkKey != nil }
                .max { ($0.facts.addedAt, $0.locationKey) < ($1.facts.addedAt, $1.locationKey) }
            return (artist.sortName, ArtistRow(
                id: id, name: Self.mostCommon(spellings) ?? artist.name, albumCount: Set(own.map(\.albumID)).count,
                songCount: songs.count, artworkKey: cover?.artworkKey, section: SectionKey.letter(forSortKey: artist.sortName)
            ))
        }
        .sorted { $0.key == $1.key ? $0.row.id.uuidString < $1.row.id.uuidString : $0.key < $1.key }
        .map(\.row)
    }

    static func mostCommon(_ names: [String]) -> String? {
        var counts: [String: Int] = [:]
        for name in names { counts[name, default: 0] += 1 }
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    // MARK: Genres

    /// By name. Songs without a genre come last.
    public func genreRows(merging: Bool = true) -> [GenreRow] {
        byGenre(visible(merging: merging)).map { genreRow($0, $1) }
            .sorted { ($0.id.isEmpty ? 1 : 0, TextKey.sort($0.name)) < ($1.id.isEmpty ? 1 : 0, TextKey.sort($1.name)) }
    }

    /// - Parameter id: `GenreRow.id`.
    public func genreDetail(_ id: String, merging: Bool = true) -> GenreDetail? {
        guard let songs = byGenre(visible(merging: merging))[id] else { return nil }
        return GenreDetail(
            genre: genreRow(id, songs), albums: sorted(albumRows(of: songs), by: .title), artists: artistRows(of: songs),
            mostPlayed: Self.mostPlayed(songs, limit: 10), songs: songs.sorted(by: Self.byTitle).map(\.row),
            duration: songs.reduce(0) { $0 + $1.facts.duration }
        )
    }

    private func genreRow(_ id: String, _ songs: [CatalogSong]) -> GenreRow {
        let cover = songs.filter { $0.artworkKey != nil }.min(by: Self.byTitle)
        return GenreRow(id: id, name: Self.mostCommon(songs.map(\.facts.genre)) ?? "", songCount: songs.count,
                        albumCount: Set(songs.compactMap(\.albumID)).count,
                        artistCount: Set(songs.flatMap(artists(of:))).count, artworkKey: cover?.artworkKey)
    }

    func byGenre(_ songs: [CatalogSong]) -> [String: [CatalogSong]] {
        var keys: [String: String] = [:] // a library has thousands of songs and a few dozen genres
        return Dictionary(grouping: songs) { song in
            if let key = keys[song.facts.genre] { return key }
            let key = TextKey.match(song.facts.genre)
            keys[song.facts.genre] = key
            return key
        }
    }

    // MARK: Formats, storage and totals

    /// Most songs first. Counts every copy.
    public func formatRows() -> [FormatRow] {
        Dictionary(grouping: visible(merging: false)) { $0.facts.format.codec }.map { codec, songs in
            FormatRow(codec: codec, songCount: songs.count, hiResCount: songs.count { $0.facts.format.badge == .hiRes },
                      size: songs.reduce(0) { $0 + ($1.fileSize ?? 0) })
        }
        .sorted { ($1.songCount, $0.codec.rawValue) < ($0.songCount, $1.codec.rawValue) }
    }

    /// Fills in the counts. Every copy of a song takes space, so every copy counts.
    public func usage(of sources: [SourceUsage]) -> [SourceUsage] {
        var result = sources
        let index = Dictionary(sources.indices.map { (sources[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        for song in songs.values where !song.isRemoved {
            guard let place = song.sourceID.flatMap({ index[$0] }) else { continue }
            result[place].songCount += 1
            result[place].size += song.fileSize ?? 0
            switch song.facts.availability {
            case .ready, .notDownloaded: break
            case .sourceMissing: result[place].missingCount += 1
            case .damaged, .unsupported, .copyProtected: result[place].problemCount += 1
            }
        }
        return result
    }

    public func totals(merging: Bool = true) -> LibraryTotals {
        let shown = visible(merging: merging)
        var result = LibraryTotals()
        result.songs = shown.count
        result.albums = Set(shown.compactMap(\.albumID)).count
        result.artists = Set(shown.compactMap(\.artistID) + shown.compactMap { $0.albumID.flatMap { albums[$0]?.artistID } }).count
        result.genres = byGenre(shown).keys.count { !$0.isEmpty }
        result.playlists = playlists.values.count { !$0.isRemoved }
        result.formats = Set(shown.map(\.facts.format.codec)).count
        for song in shown {
            result.duration += song.facts.duration
            if song.facts.isFavorite { result.favorites += 1 }
            if song.facts.format.codec.isLossless { result.lossless += 1 }
            if song.facts.format.badge == .hiRes { result.hiRes += 1 }
        }
        result.size = songs.values.reduce(0) { $0 + ($1.isRemoved ? 0 : $1.fileSize ?? 0) }
        return result
    }

    // MARK: Widgets

    /// Songs that can play now. `artworkFile` is the name of the cover in the artwork folder.
    public func widgetSnapshot(
        nowPlaying: UUID?, isPlaying: Bool, elapsed: Double, asOf: Date, limit: Int = 8
    ) -> WidgetSnapshot {
        func song(_ song: CatalogSong) -> WidgetSnapshot.Song {
            WidgetSnapshot.Song(id: song.id, title: song.facts.title, artist: song.facts.artist,
                                artworkFile: song.artworkKey.map { $0 + ".heic" })
        }
        func lastPlayed(_ a: CatalogSong, _ b: CatalogSong) -> Bool {
            let left = a.facts.lastPlayedAt ?? .distantPast, right = b.facts.lastPlayedAt ?? .distantPast
            return left == right ? Self.byTitle(a, b) : left > right
        }
        let ready = songs.values.filter { !$0.isRemoved && $0.facts.availability == .ready }
        let current = nowPlaying.flatMap { songs[$0] }
        return WidgetSnapshot(
            nowPlaying: current.map(song), isPlaying: isPlaying && current != nil,
            elapsed: current == nil ? 0 : elapsed, duration: current?.facts.duration ?? 0, asOf: asOf,
            recent: ready.filter { $0.facts.lastPlayedAt != nil }.sorted(by: lastPlayed).prefix(limit).map(song),
            favorites: ready.filter(\.facts.isFavorite).sorted(by: lastPlayed).prefix(limit).map(song)
        )
    }
}
