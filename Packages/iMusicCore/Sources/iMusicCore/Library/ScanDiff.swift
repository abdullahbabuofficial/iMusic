import Foundation

/// A file as it is on disk now.
public struct FoundFile: Hashable, Sendable {
    public var path: String
    public var size: Int64
    public var modifiedAt: Date

    public init(path: String, size: Int64, modifiedAt: Date) {
        self.path = path
        self.size = size
        self.modifiedAt = modifiedAt
    }
}

/// A file as the library remembers it.
public struct KnownFile: Hashable, Sendable {
    public var trackID: UUID
    public var file: FoundFile
    public var isMarkedMissing: Bool

    public init(trackID: UUID, file: FoundFile, isMarkedMissing: Bool = false) {
        self.trackID = trackID
        self.file = file
        self.isMarkedMissing = isMarkedMissing
    }
}

/// What a scan has to do, from a comparison of path, date and size.
/// Nothing is ever deleted here: a file that is gone is only marked missing,
/// so playlists and play counts survive an unplugged drive.
public struct ScanDiff: Equatable, Sendable {
    public struct Match: Hashable, Sendable {
        public var trackID: UUID
        public var file: FoundFile
    }

    /// New files to read and add.
    public var added: [FoundFile] = []
    /// Same path, different content: read the tags again.
    public var changed: [Match] = []
    /// Renamed or moved inside the source: keep the song, update its path.
    public var moved: [Match] = []
    /// Back again after being missing.
    public var returned: [UUID] = []
    /// Not found in a complete listing.
    public var missing: [UUID] = []
    public var unchangedCount = 0

    public var isEmpty: Bool {
        added.isEmpty && changed.isEmpty && moved.isEmpty && returned.isEmpty && missing.isEmpty
    }

    /// - Parameters:
    ///   - ignoredPaths: songs the user removed. They must not come back.
    ///   - isComplete: `false` when the listing stopped early. Nothing is then marked missing or moved.
    public init(
        known: [KnownFile],
        found: [FoundFile],
        ignoredPaths: Set<String> = [],
        isComplete: Bool
    ) {
        let ignored = Set(ignoredPaths.map(TextKey.path))
        var unseen: [String: KnownFile] = [:]
        for item in known { unseen[TextKey.path(item.file.path)] = item }

        var seen: Set<String> = []
        var fresh: [FoundFile] = []
        for file in found {
            let key = TextKey.path(file.path)
            guard !ignored.contains(key), seen.insert(key).inserted else { continue }
            guard let item = unseen.removeValue(forKey: key) else {
                fresh.append(file)
                continue
            }
            if !Self.sameContent(item.file, file) {
                changed.append(Match(trackID: item.trackID, file: file))
            } else if item.isMarkedMissing {
                returned.append(item.trackID)
            } else {
                unchangedCount += 1
            }
        }

        guard isComplete else {
            added = fresh
            return
        }

        // A rename keeps the date and size. Accept it only when exactly one file fits.
        let gone = Dictionary(grouping: unseen.values) { Signature($0.file) }
        let new = Dictionary(grouping: fresh) { Signature($0) }
        for file in fresh {
            let signature = Signature(file)
            if let old = gone[signature], old.count == 1, new[signature]?.count == 1 {
                moved.append(Match(trackID: old[0].trackID, file: file))
                unseen[TextKey.path(old[0].file.path)] = nil
            } else {
                added.append(file)
            }
        }
        missing = unseen.values
            .filter { !$0.isMarkedMissing }
            .sorted { $0.file.path < $1.file.path }
            .map(\.trackID)
    }

    /// Second try, for files whose date changed on the way: the app reads the added files and passes
    /// their fingerprints (path to value), with the stored ones of the missing tracks (track ID to value).
    public mutating func resolveMoves(known: [UUID: String], found: [String: String]) {
        var lost: [String: [UUID]] = [:]
        for id in missing { if let print = known[id] { lost[print, default: []].append(id) } }
        var new: [String: [FoundFile]] = [:]
        for file in added { if let print = found[file.path] { new[print, default: []].append(file) } }
        var usedIDs: Set<UUID> = [], usedFiles: Set<FoundFile> = []
        for (fingerprint, ids) in lost where ids.count == 1 {
            guard let files = new[fingerprint], files.count == 1 else { continue }
            moved.append(Match(trackID: ids[0], file: files[0]))
            usedIDs.insert(ids[0])
            usedFiles.insert(files[0])
        }
        missing.removeAll(where: usedIDs.contains)
        added.removeAll(where: usedFiles.contains)
    }

    /// Some file systems store dates to the nearest two seconds.
    private static func sameContent(_ a: FoundFile, _ b: FoundFile) -> Bool {
        a.size == b.size && abs(a.modifiedAt.timeIntervalSince(b.modifiedAt)) <= 2
    }

    private struct Signature: Hashable {
        let size: Int64
        let second: Int
        let fileExtension: String

        init(_ file: FoundFile) {
            size = file.size
            second = Int(file.modifiedAt.timeIntervalSince1970.rounded(.down))
            fileExtension = (file.path as NSString).pathExtension.lowercased()
        }
    }
}
