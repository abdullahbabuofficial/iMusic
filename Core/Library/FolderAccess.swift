import Foundation
import iMusicCore

/// Permission to read a linked folder. It lasts as long as this object, so a scan that
/// ends can never stop a song that is still playing from the same folder.
final class FolderLease: Sendable {
    private let release: @Sendable () -> Void
    init(release: @escaping @Sendable () -> Void) { self.release = release }
    deinit { release() }
}

struct OpenFolder: Sendable {
    let url: URL
    let lease: FolderLease
}

/// Turns saved bookmarks into folders that can be read.
struct FolderAccess: Sendable {
    let store: LibraryStore
    /// Songs imported into iMusic live here.
    let importedFolder: URL

    static func defaultImportedFolder() throws -> URL {
        let folder = URL.applicationSupportDirectory.appending(path: "Music", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func open(_ source: SourceInfo) async throws(SourceProblem) -> OpenFolder {
        switch source.kind {
        case .imported:
            return OpenFolder(url: importedFolder, lease: FolderLease {})
        case .mediaLibrary:
            throw .folderNotConnected // has no folder
        case .linkedFolder:
            break
        }
        guard let bookmark = source.bookmark else { throw .folderNotConnected }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale),
              url.startAccessingSecurityScopedResource() else { throw .folderNotConnected }
        let lease = FolderLease { url.stopAccessingSecurityScopedResource() }

        guard (try? url.checkResourceIsReachable()) == true else { throw .folderNotConnected }
        // Renew while access is open, or the next launch may not find the folder.
        if isStale, let fresh = try? url.bookmarkData(options: .minimalBookmark) {
            try? await store.relink(source.id, bookmark: fresh)
        }
        return OpenFolder(url: url, lease: lease)
    }

    /// Links a folder the user picked. Linking it again reconnects the same source.
    func link(_ picked: URL) async throws -> SourceInfo {
        guard picked.startAccessingSecurityScopedResource() else { throw SourceProblem.accessDenied }
        defer { picked.stopAccessingSecurityScopedResource() }
        let bookmark = try picked.bookmarkData(options: .minimalBookmark)

        for source in try await store.sources() where source.kind == .linkedFolder {
            guard let open = try? await self.open(source) else {
                guard try await holdsSongs(of: source, in: picked) else { continue }
                try await store.relink(source.id, bookmark: bookmark)
                var reconnected = source
                reconnected.bookmark = bookmark // the scan that follows opens this one
                return reconnected
            }
            switch Self.relation(of: picked, to: open.url) {
            case .same:
                try await store.relink(source.id, bookmark: bookmark)
                return source
            case .overlapping:
                throw SourceProblem.alreadyLinked // every song would appear twice
            case .separate:
                continue
            }
        }
        return try await store.addSource(kind: .linkedFolder, name: picked.lastPathComponent, bookmark: bookmark)
    }

    /// For a source whose bookmark no longer opens: most of its first 50 songs must be here, with
    /// the same size. The name is not enough, because two drives can both have a "Music" folder.
    private func holdsSongs(of source: SourceInfo, in folder: URL) async throws -> Bool {
        let sample = try await store.known(in: source.id).files.prefix(50)
        let found = sample.count { known in
            let url = folder.appending(path: known.file.path)
            return (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { Int64($0) } == known.file.size
        }
        return found * 2 > sample.count
    }

    enum Relation { case same, overlapping, separate }

    static func relation(of a: URL, to b: URL) -> Relation {
        let first = a.resolvingSymlinksInPath().pathComponents, second = b.resolvingSymlinksInPath().pathComponents
        if first == second { return .same }
        return first.starts(with: second) || second.starts(with: first) ? .overlapping : .separate
    }
}
