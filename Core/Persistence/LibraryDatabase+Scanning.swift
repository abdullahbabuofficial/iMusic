import Foundation
import iMusicCore
import SwiftData

// What the scanner writes, and removing and restoring songs.

extension LibraryDatabase {
    func known(in sourceID: UUID) throws -> KnownLibrary {
        try read { context in
            var tracks = FetchDescriptor<Track>(predicate: #Predicate { $0.sourceID == sourceID })
            tracks.propertiesToFetch = [\.id, \.locationKey, \.fileSize, \.modifiedAt, \.fingerprint, \.availabilityRaw]
            var result = KnownLibrary(files: [], fingerprints: [:], ignoredPaths: [], notDownloaded: [])
            for track in try context.fetch(tracks) {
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
            var ignored = FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID })
            ignored.propertiesToFetch = [\.locationKey]
            result.ignoredPaths = Set(try context.fetch(ignored).compactMap { LocationKey.path(in: $0.locationKey) })
            return result
        }
    }

    /// Adds and updates songs. Everything is checked again here, because the user may have
    /// removed or edited a song since the scan started. Returns the IDs that were written.
    func apply(_ patches: [TrackPatch], to sourceID: UUID, now: Date) throws -> Set<UUID> {
        guard !patches.isEmpty else { return [] }
        return try write { context, catalog in
            guard let source = try Self.source(sourceID, in: context) else { return [] }
            let keys = patches.map(\.locationKey)
            var paths = FetchDescriptor<IgnoredFile>(predicate: #Predicate { keys.contains($0.locationKey) })
            paths.propertiesToFetch = [\.locationKey]
            let ignored = Set(try context.fetch(paths).map(\.locationKey))
            // A removed song stays away after a rename. Importing it again is a choice, so that brings it back.
            var removedFiles: Set<String> = []
            if source.kindRaw == SourceKind.linkedFolder.rawValue {
                var files = FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID })
                files.propertiesToFetch = [\.fingerprint]
                removedFiles = Set(try context.fetch(files).compactMap(\.fingerprint))
            }
            // One fetch for the whole batch. The catalog knows which files are already in the library.
            let wanted = patches.compactMap { $0.existingID ?? catalog.songID(at: $0.locationKey) }
            var tracks = Dictionary(try Self.tracks(wanted, in: context).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

            let encoder = JSONEncoder()
            var written: Set<UUID> = []
            for patch in patches where !ignored.contains(patch.locationKey) {
                let track: Track
                if let id = patch.existingID ?? catalog.songID(at: patch.locationKey) {
                    guard let existing = tracks[id] else { continue } // removed during the scan
                    track = existing
                } else if let fingerprint = patch.fingerprint, removedFiles.contains(fingerprint) {
                    continue
                } else {
                    track = Track(locationKey: patch.locationKey, addedAt: now)
                    context.insert(track)
                    track.sourceID = sourceID
                    tracks[track.id] = track
                }
                if let tags = try Self.write(patch, to: track, encoder) { Self.group(track, tags, in: context, &catalog) }
                catalog.set(track.catalogSong)
                written.insert(track.id)
            }
            source.lastScanAt = now
            try Self.removeEmptyGroups(in: context, &catalog)
            return written
        }
    }

    /// The Music app gives a song a new ID now and then. A removed song must stay away under its new ID too,
    /// so its record moves to the new song with the same title, artist, album and length.
    /// - Parameter present: every location that is in the Music app now. A removed song that is still there
    ///   keeps its record: a second copy of it is another song.
    func renumberRemoved(_ patches: [TrackPatch], present: Set<String>, in sourceID: UUID) throws {
        let hasRemoved = try read { try $0.fetchCount(FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID })) > 0 }
        guard hasRemoved else { return }
        func signature(_ tags: TrackTags, _ duration: Double) -> [String] {
            MediaSong(persistentID: 0, title: tags.title, artist: tags.artist, album: tags.album, duration: duration).signature
        }
        try write { context, _ in
            let files = try context.fetch(FetchDescriptor<IgnoredFile>(predicate: #Predicate { $0.sourceID == sourceID }))
            let known = Set(files.map(\.locationKey)), decoder = JSONDecoder(), encoder = JSONEncoder()
            var gone: [[String]: [(file: IgnoredFile, copy: RemovedTrack)]] = [:]
            for file in files where !present.contains(file.locationKey) {
                guard let copy = try? decoder.decode(RemovedTrack.self, from: file.trackData),
                      let tags = try? decoder.decode(TrackTags.self, from: copy.fileTagsData) else { continue }
                gone[signature(tags, copy.duration), default: []].append((file, copy))
            }
            guard !gone.isEmpty else { return }
            for patch in patches where !known.contains(patch.locationKey) {
                guard var (file, copy) = gone[signature(patch.tags, patch.duration)]?.popLast() else { continue }
                copy.locationKey = patch.locationKey
                copy.artworkKey = patch.artworkKey
                file.trackData = try encoder.encode(copy)
                file.locationKey = patch.locationKey
            }
        }
    }

    /// Returns the new effective tags, or nil when the tags did not change.
    private static func write(_ patch: TrackPatch, to track: Track, _ encoder: JSONEncoder) throws -> TrackTags? {
        track.locationKey = patch.locationKey
        track.fileSize = patch.fileSize
        track.modifiedAt = patch.modifiedAt
        track.fingerprint = patch.fingerprint
        track.availabilityRaw = patch.availability.rawValue
        // A file that cannot be read now keeps the tags it had.
        guard patch.availability == .ready || track.fileTagsData.isEmpty else { return nil }
        track.fileTagsData = try encoder.encode(patch.tags)
        let tags = patch.tags.applying(track.edits)
        track.setEffective(tags)
        track.duration = patch.duration
        track.setFormat(patch.format)
        track.artworkKey = patch.artworkKey
        if let detail = track.detail {
            detail.lyrics = patch.lyrics
        } else if let lyrics = patch.lyrics {
            track.detail = TrackDetail(lyrics: lyrics)
        }
        return tags
    }

    func setAvailability(_ availability: Availability, for ids: [UUID]) throws {
        try change(ids) { $0.availabilityRaw = availability.rawValue }
    }

    /// Marks copies of the same song, so lists can show only the best one. Returns true when a list may look different.
    func refreshDuplicates() throws -> Bool {
        let songs = try loadedCatalog().songs.values.filter { !$0.isRemoved }
        var role: [UUID: (key: String, isBest: Bool)] = [:]
        for group in DuplicateMatcher.groups(in: songs.map(\.facts)) {
            let key = group.best.uuidString
            role[group.best] = (key, true)
            for other in group.others { role[other] = (key, false) }
        }
        let changed = songs.filter { role[$0.id]?.key != $0.duplicateKey || (role[$0.id]?.isBest ?? true) != $0.isPreferredCopy }
        try change(changed.map(\.id)) { track in
            track.duplicateKey = role[track.id]?.key
            track.isPreferredCopy = role[track.id]?.isBest ?? true
        }
        return !changed.isEmpty
    }

    // MARK: Removing and restoring

    /// Hides songs. `finishRemovals` completes it after the time for Undo.
    func requestRemoval(of ids: [UUID], at date: Date) throws { try change(ids, together: true) { $0.removalRequestedAt = date } }

    func undoRemoval(of ids: [UUID]) throws { try change(ids, together: true) { $0.removalRequestedAt = nil } }

    /// Completes removals asked for before `date`. Also called at launch, so a removal
    /// survives a crash. The music file itself is never touched here.
    /// - Parameter ids: only these songs. Nil is every song that was asked for before `date`.
    func finishRemovals(_ ids: Set<UUID>? = nil, before date: Date, now: Date) throws -> Set<UUID> {
        let asked = #Predicate<Track> { if let asked = $0.removalRequestedAt { asked <= date } else { false } }
        // At most launches there is nothing to do, and then the catalog can wait.
        guard try read({ try $0.fetchCount(FetchDescriptor(predicate: asked)) }) > 0 else { return [] }
        return try write { context, catalog in
            let encoder = JSONEncoder()
            var removed: Set<UUID> = []
            for track in try context.fetch(FetchDescriptor<Track>(predicate: asked)) where ids?.contains(track.id) != false {
                removed.insert(track.id)
                if let copy = RemovedTrack(track) {
                    context.insert(IgnoredFile(
                        trackID: copy.id, locationKey: copy.locationKey, sourceID: copy.sourceID, fingerprint: copy.fingerprint,
                        title: copy.title, removedAt: now, trackData: try encoder.encode(copy)
                    ))
                }
                context.delete(track)
            }
            removed.forEach { catalog.removeSong($0) }
            try Self.removeEmptyGroups(in: context, &catalog)
            return removed
        }
    }

    /// Newest first.
    func removedSongs() throws -> [RemovedSong] {
        try read { context in
            let names = Dictionary(try context.fetch(FetchDescriptor<MusicSource>()).map { ($0.id, $0.name) },
                                   uniquingKeysWith: { first, _ in first })
            let files = try context.fetch(FetchDescriptor<IgnoredFile>(sortBy: [SortDescriptor(\.removedAt, order: .reverse)]))
            let decoder = JSONDecoder()
            return files.map { file in
                let copy = try? decoder.decode(RemovedTrack.self, from: file.trackData)
                return RemovedSong(id: file.trackID, title: file.title, artist: copy?.artist ?? "", artworkKey: copy?.artworkKey,
                                   sourceName: names[file.sourceID] ?? "", removedAt: file.removedAt)
            }
        }
    }

    /// Brings removed songs back with the same ID, favorite, plays and edits. Returns the IDs that are back.
    func restore(_ ids: [UUID]) throws -> Set<UUID> {
        try write { context, catalog in
            let decoder = JSONDecoder()
            var restored: Set<UUID> = []
            for file in try context.fetch(FetchDescriptor<IgnoredFile>(predicate: #Predicate { ids.contains($0.trackID) })) {
                // Without a readable copy the next scan finds the file again, as a new song.
                let copy = try? decoder.decode(RemovedTrack.self, from: file.trackData)
                context.delete(file)
                guard let copy, catalog.songs[copy.id] == nil, catalog.songID(at: copy.locationKey) == nil else { continue }
                let track = Track(id: copy.id, locationKey: copy.locationKey, addedAt: copy.addedAt)
                context.insert(track)
                copy.fill(track)
                let tags = track.effectiveTags
                track.setEffective(tags)
                Self.group(track, tags, in: context, &catalog)
                catalog.set(track.catalogSong)
                restored.insert(track.id)
            }
            return restored
        }
    }

    /// Plays older than this are not shown anywhere. The play count itself stays.
    func deletePlays(before date: Date) throws {
        try read { context in
            try context.delete(model: PlayEvent.self, where: #Predicate { $0.playedAt < date })
            try context.save()
        }
    }
}
