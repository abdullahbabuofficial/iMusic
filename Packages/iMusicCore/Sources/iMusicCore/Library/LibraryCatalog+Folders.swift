import Foundation

extension LibraryCatalog {
    /// What is inside one folder of a source. Shows every copy, because this is a view of files.
    /// - Parameter path: `FolderRow.path`, or "" for the folder the user linked.
    public func folder(_ path: String, in sourceID: UUID) -> FolderListing {
        var counts: [String: Int] = [:]
        var direct: [(key: String, song: CatalogSong)] = []
        var total = 0
        for (rest, song) in songs(inside: path, of: sourceID) {
            total += 1
            if let slash = rest.firstIndex(of: "/") {
                counts[String(rest[..<slash]), default: 0] += 1
            } else {
                direct.append((TextKey.sort(String(rest)), song))
            }
        }
        let prefix = path.isEmpty ? "" : TextKey.path(path) + "/"
        return FolderListing(
            sourceID: sourceID, path: TextKey.path(path),
            folders: counts.map { FolderRow(path: prefix + $0.key, name: $0.key, songCount: $0.value) }
                .sorted { (TextKey.sort($0.name), $0.name) < (TextKey.sort($1.name), $1.name) },
            songs: direct.sorted { ($0.key, $0.song.locationKey) < ($1.key, $1.song.locationKey) }.map(\.song.row),
            songCount: total
        )
    }

    /// Every song in a folder and in the folders inside it, in the order of their paths, for Play and Shuffle.
    public func songIDs(inFolder path: String, of sourceID: UUID) -> [UUID] {
        let keyed = songs(inside: path, of: sourceID).map { rest, song -> (key: [String], id: UUID) in
            (rest.split(separator: "/").map { TextKey.sort(String($0)) }, song.id)
        }
        return keyed
            .sorted { $0.key == $1.key ? $0.id.uuidString < $1.id.uuidString : $0.key.lexicographicallyPrecedes($1.key) }
            .map(\.id)
    }

    private func songs(inside path: String, of sourceID: UUID) -> [(rest: Substring, song: CatalogSong)] {
        let start = LocationKey.file(source: sourceID, path: path.isEmpty ? "" : path + "/")
        return songs.values.compactMap { song in
            guard song.sourceID == sourceID, !song.isRemoved, song.locationKey.hasPrefix(start) else { return nil }
            return (song.locationKey.dropFirst(start.count), song)
        }
    }
}
