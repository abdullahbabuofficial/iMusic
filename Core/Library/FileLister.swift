import Foundation
import iMusicCore

/// Lists the music in a folder, with the three facts a scan compares.
enum FileLister {
    struct Listing: Sendable {
        var files: [FoundFile] = []
        var unsupported: Set<String> = []
        /// In iCloud Drive but not on this iPhone.
        var notDownloaded: Set<String> = []
        /// False when something could not be listed. Nothing is then marked missing.
        var isComplete = true
    }

    @concurrent
    static func list(_ root: URL, onProgress: @Sendable (Int) -> Void) async throws(CancellationError) -> Listing {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .fileSizeKey, .contentModificationDateKey,
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
        ]
        let failure = FailureFlag()
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in failure.raise(); return true }
        ) else { return Listing(isComplete: false) }

        var listing = Listing()
        let rootLength = root.standardizedFileURL.pathComponents.count
        while let url = walker.nextObject() as? URL {
            if Task.isCancelled { throw CancellationError() }
            let kind = AudioFileKind(fileName: url.lastPathComponent)
            guard kind != .ignored else { continue }
            guard let values = try? url.resourceValues(forKeys: keys) else {
                failure.raise()
                continue
            }
            guard values.isRegularFile == true, let size = values.fileSize,
                  let date = values.contentModificationDate else { continue }
            let path = url.standardizedFileURL.pathComponents.dropFirst(rootLength).joined(separator: "/")
            listing.files.append(FoundFile(path: path, size: Int64(size), modifiedAt: date))
            if kind == .unsupported { listing.unsupported.insert(path) }
            if values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus == .notDownloaded {
                listing.notDownloaded.insert(path)
            }
            if listing.files.count.isMultiple(of: 50) { onProgress(listing.files.count) }
        }
        // A drive that was pulled out can look like an empty folder.
        let isStillThere = (try? root.checkResourceIsReachable()) == true
        listing.isComplete = !failure.isRaised && isStillThere
        onProgress(listing.files.count)
        return listing
    }

    /// Set by the walker's error handler, which runs on the same thread as the loop.
    private final class FailureFlag {
        private(set) var isRaised = false
        func raise() { isRaised = true }
    }
}
