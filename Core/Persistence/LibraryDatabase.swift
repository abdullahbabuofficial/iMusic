import Dispatch
import Foundation
import iMusicCore
import SwiftData

/// Every read and write of the library. Only LibraryStore uses it, and no model object leaves it.
@ModelActor
actor LibraryDatabase {
    // MARK: Sources

    func addSource(kind: SourceKind, name: String, bookmark: Data?, now: Date) throws -> SourceInfo {
        let source = MusicSource(kindRaw: kind.rawValue, name: name, bookmark: bookmark, addedAt: now)
        modelContext.insert(source)
        try modelContext.save()
        return source.info
    }

    func sources() throws -> [SourceInfo] {
        try modelContext.fetch(FetchDescriptor<MusicSource>(sortBy: [SortDescriptor(\.addedAt)])).map(\.info)
    }

    func setBookmark(_ bookmark: Data, for id: UUID) throws {
        guard let source = try source(id) else { return }
        source.bookmark = bookmark
        source.isConnected = true
        try modelContext.save()
    }

    func setConnected(_ isConnected: Bool, for id: UUID) throws {
        guard let source = try source(id), source.isConnected != isConnected else { return }
        source.isConnected = isConnected
        try modelContext.save()
    }

    // MARK: Scanning

    func known(in sourceID: UUID) throws -> KnownLibrary {
        var tracks = FetchDescriptor<Track>(predicate: #Predicate { $0.source?.id == sourceID })
        tracks.propertiesToFetch = [\.id, \.locationKey, \.fileSize, \.modifiedAt, \.fingerprint, \.availabilityRaw]
        var result = KnownLibrary(files: [], fingerprints: [:], ignoredPaths: [], notDownloaded: [])
        for track in try modelContext.fetch(tracks) {
            guard let path = LocationKey.path(in: track.locationKey),
                  let size = track.fileSize, let date = track.modifiedAt else { continue }
            result.files.append(KnownFile(
                trackID: track.id,
                file: FoundFile(path: path, size: size, modifiedAt: date),
                isMarkedMissing: track.availabilityRaw == Availability.sourceMissing.rawValue
            ))
            if track.availabilityRaw == Availability.notDownloaded.rawValue { result.notDownloaded.insert(track.id) }
            if let fingerprint = track.fingerprint { result.fingerprints[track.id] = fingerprint }
        }
        let ignored = FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID })
        result.ignoredPaths = Set(try modelContext.fetch(ignored).compactMap { LocationKey.path(in: $0.locationKey) })
        return result
    }

    /// Adds and updates songs. Everything is checked again here, because the user may have
    /// removed or edited a song since the scan started. Returns the IDs that were written.
    func apply(_ patches: [TrackPatch], to sourceID: UUID, now: Date) throws -> Set<UUID> {
        dispatchPrecondition(condition: .notOnQueue(.main))
        guard !patches.isEmpty, let source = try source(sourceID) else { return [] }

        let keys = patches.map(\.locationKey)
        let ignored = Set(try modelContext.fetch(
            FetchDescriptor<IgnoredFile>(predicate: #Predicate { keys.contains($0.locationKey) })
        ).map(\.locationKey))
        // A removed song stays away after a rename. Importing it again is a choice, so that brings it back.
        var removedFiles: Set<String> = []
        if source.kindRaw == SourceKind.linkedFolder.rawValue {
            removedFiles = Set(try modelContext.fetch(
                FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID })
            ).compactMap(\.fingerprint))
        }
        let wantedIDs = patches.compactMap(\.existingID)
        let stored = try modelContext.fetch(
            FetchDescriptor<Track>(predicate: #Predicate { keys.contains($0.locationKey) || wantedIDs.contains($0.id) })
        )
        var byKey = Dictionary(stored.map { ($0.locationKey, $0) }, uniquingKeysWith: { first, _ in first })
        let byID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var people = Lookup<Artist>(), albums = Lookup<Album>()
        var written: Set<UUID> = []
        for patch in patches where !ignored.contains(patch.locationKey) {
            let track: Track
            if let id = patch.existingID {
                guard let existing = byID[id] else { continue } // removed during the scan
                track = existing
            } else if let existing = byKey[patch.locationKey] {
                track = existing
            } else if let fingerprint = patch.fingerprint, removedFiles.contains(fingerprint) {
                continue
            } else {
                track = Track(locationKey: patch.locationKey, addedAt: now)
                modelContext.insert(track)
                track.source = source
                byKey[patch.locationKey] = track
            }
            try write(patch, to: track)
            try regroup(track, people: &people, albums: &albums)
            written.insert(track.id)
        }
        source.lastScanAt = now
        try modelContext.save()
        try removeEmptyGroups()
        return written
    }

    func setAvailability(_ availability: Availability, for ids: [UUID]) throws {
        for batch in ids.batches(of: 200) {
            let tracks = try modelContext.fetch(FetchDescriptor<Track>(predicate: #Predicate { batch.contains($0.id) }))
            for track in tracks { track.availabilityRaw = availability.rawValue }
            try modelContext.save()
        }
    }

    /// Marks copies of the same song, so lists can show only the best one.
    func refreshDuplicates() throws {
        let tracks = try modelContext.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.removalRequestedAt == nil }))
        var role: [UUID: (key: String, isBest: Bool)] = [:]
        for group in DuplicateMatcher.groups(in: tracks.map(\.facts)) {
            let key = group.best.uuidString
            role[group.best] = (key, true)
            for other in group.others { role[other] = (key, false) }
        }
        for track in tracks {
            let new = role[track.id]
            if track.duplicateKey != new?.key { track.duplicateKey = new?.key }
            let isPreferred = new?.isBest ?? true
            if track.isPreferredCopy != isPreferred { track.isPreferredCopy = isPreferred }
        }
        try modelContext.save()
    }

    // MARK: Reading

    func songs(_ query: SongQuery) throws -> [TrackRow] {
        let merges = query.mergesDuplicates
        var fetch = FetchDescriptor<Track>(predicate: #Predicate {
            $0.removalRequestedAt == nil && (!merges || $0.isPreferredCopy)
        })
        fetch.sortBy = switch query.order {
        // `sortTitle` is ready for a plain comparison, and only that can use the index.
        case .title: [SortDescriptor(\.sortTitle, comparator: .lexical), SortDescriptor(\.locationKey, comparator: .lexical)]
        case .recentlyAdded: [SortDescriptor(\.addedAt, order: .reverse), SortDescriptor(\.sortTitle, comparator: .lexical)]
        }
        fetch.fetchLimit = query.limit
        fetch.fetchOffset = query.offset
        return try modelContext.fetch(fetch).map(\.row)
    }

    func facts(_ ids: [UUID]) throws -> [TrackFacts] {
        try modelContext.fetch(FetchDescriptor<Track>(predicate: #Predicate { ids.contains($0.id) })).map(\.facts)
    }

    // MARK: User actions

    func setFavorite(_ isFavorite: Bool, for id: UUID) throws {
        guard let track = try track(id) else { return }
        track.isFavorite = isFavorite
        try modelContext.save()
    }

    func countPlay(of id: UUID, at date: Date) throws {
        guard let track = try track(id) else { return }
        track.playCount += 1
        track.lastPlayedAt = date
        modelContext.insert(PlayEvent(trackID: id, playedAt: date))
        try modelContext.save()
    }

    func setEdits(_ edits: TagEdits?, for id: UUID) throws {
        guard let track = try track(id) else { return }
        track.editsData = try edits.map { try JSONEncoder().encode($0) }
        track.refreshEffectiveTags()
        var people = Lookup<Artist>(), albums = Lookup<Album>()
        try regroup(track, people: &people, albums: &albums)
        try modelContext.save()
        try removeEmptyGroups()
    }

    /// Hides the song. `finishRemovals` completes it after the time for Undo.
    func requestRemoval(of id: UUID, at date: Date) throws {
        guard let track = try track(id) else { return }
        track.removalRequestedAt = date
        try modelContext.save()
    }

    func undoRemoval(of id: UUID) throws {
        guard let track = try track(id) else { return }
        track.removalRequestedAt = nil
        try modelContext.save()
    }

    /// Completes removals asked for before `date`. Also called at launch, so a removal
    /// survives a crash. The music file itself is never touched here.
    func finishRemovals(before date: Date, now: Date) throws -> Set<UUID> {
        let fetch = FetchDescriptor<Track>(predicate: #Predicate {
            if let asked = $0.removalRequestedAt { asked <= date } else { false }
        })
        var removed: Set<UUID> = []
        for track in try modelContext.fetch(fetch) {
            removed.insert(track.id)
            if let source = track.source {
                modelContext.insert(IgnoredFile(
                    locationKey: track.locationKey, sourceID: source.id, fingerprint: track.fingerprint,
                    title: track.title, removedAt: now
                ))
            }
            let id = track.id
            try modelContext.delete(model: PlayEvent.self, where: #Predicate { $0.trackID == id })
            modelContext.delete(track)
        }
        guard !removed.isEmpty else { return [] }
        try modelContext.save()
        try removeEmptyGroups()
        return removed
    }

    // MARK: Private

    private func source(_ id: UUID) throws -> MusicSource? {
        try modelContext.fetch(FetchDescriptor<MusicSource>(predicate: #Predicate { $0.id == id })).first
    }

    private func track(_ id: UUID) throws -> Track? {
        try modelContext.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.id == id })).first
    }

    private func write(_ patch: TrackPatch, to track: Track) throws {
        track.locationKey = patch.locationKey
        track.fileSize = patch.fileSize
        track.modifiedAt = patch.modifiedAt
        track.fingerprint = patch.fingerprint
        track.availabilityRaw = patch.availability.rawValue
        // A file that cannot be read now keeps the tags it had.
        guard patch.availability == .ready || track.fileTagsData.isEmpty else { return }
        track.fileTagsData = try JSONEncoder().encode(patch.tags)
        track.refreshEffectiveTags()
        track.duration = patch.duration
        track.codecRaw = patch.format.codec.rawValue
        track.sampleRate = patch.format.sampleRate
        track.bitDepth = patch.format.bitDepth
        track.bitRate = patch.format.bitRate
        track.artworkKey = patch.artworkKey
        if let detail = track.detail {
            detail.lyrics = patch.lyrics
        } else if let lyrics = patch.lyrics {
            track.detail = TrackDetail(lyrics: lyrics)
        }
    }

    /// Records found or made during one batch, so each is looked up once.
    private struct Lookup<Model> { var found: [String: Model] = [:] }

    private func regroup(_ track: Track, people: inout Lookup<Artist>, albums: inout Lookup<Album>) throws {
        track.artist = try artist(named: track.artistName, in: &people)
        let tags = track.effectiveTags
        guard let key = TextKey.album(title: tags.album, albumArtist: tags.albumArtist,
                                      artist: tags.artist, isCompilation: tags.isCompilation) else {
            track.album = nil
            return
        }
        let album: Album
        if let known = albums.found[key] {
            album = known
        } else if let stored = try modelContext.fetch(
            FetchDescriptor<Album>(predicate: #Predicate { $0.matchKey == key })).first {
            album = stored
        } else {
            album = Album(matchKey: key, title: tags.album, sortTitle: TextKey.sort(tags.album))
            modelContext.insert(album)
            let owner = tags.albumArtist.isEmpty && !tags.isCompilation ? tags.artist : tags.albumArtist
            album.artist = try artist(named: owner, in: &people)
        }
        albums.found[key] = album
        if album.year == nil { album.year = tags.year }
        if album.artworkKey == nil { album.artworkKey = track.artworkKey }
        track.album = album
    }

    private func artist(named name: String, in people: inout Lookup<Artist>) throws -> Artist? {
        let key = TextKey.match(name)
        guard !key.isEmpty else { return nil }
        if let known = people.found[key] { return known }
        let stored = try modelContext.fetch(FetchDescriptor<Artist>(predicate: #Predicate { $0.matchKey == key })).first
        let artist = stored ?? Artist(matchKey: key, name: name, sortName: TextKey.sort(name))
        if stored == nil { modelContext.insert(artist) }
        people.found[key] = artist
        return artist
    }

    private func removeEmptyGroups() throws {
        for album in try modelContext.fetch(FetchDescriptor<Album>(predicate: #Predicate { $0.tracks.isEmpty })) {
            modelContext.delete(album)
        }
        try modelContext.save()
        let unused = #Predicate<Artist> { $0.tracks.isEmpty && $0.albums.isEmpty }
        for artist in try modelContext.fetch(FetchDescriptor<Artist>(predicate: unused)) { modelContext.delete(artist) }
        try modelContext.save()
    }
}
