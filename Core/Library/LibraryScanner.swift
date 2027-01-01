import Foundation
import iMusicCore

/// Finds new, changed, renamed and missing files, and keeps the library in step with them.
/// It reads files and never changes them.
actor LibraryScanner {
    private struct Running {
        var task: Task<Void, Never>
        var listeners: [UUID: AsyncStream<ScanPhase>.Continuation] = [:]
        var latest: ScanPhase?
    }

    private let store: LibraryStore
    private let access: FolderAccess
    private let artwork: ArtworkStore
    private var running: [UUID: Running] = [:]

    init(store: LibraryStore, access: FolderAccess, artwork: ArtworkStore) {
        self.store = store
        self.access = access
        self.artwork = artwork
    }

    /// Starts a scan, or joins one of this source that is already running.
    func scan(_ source: SourceInfo) -> AsyncStream<ScanPhase> {
        let (stream, continuation) = AsyncStream.makeStream(of: ScanPhase.self, bufferingPolicy: .bufferingNewest(1))
        let listener = UUID()
        if running[source.id] == nil {
            running[source.id] = Running(task: Task { await self.run(source) })
        }
        running[source.id]?.listeners[listener] = continuation
        if let latest = running[source.id]?.latest { continuation.yield(latest) }
        return stream
    }

    /// A scan that is already running may have listed the folder before the last change.
    func waitForRunningScan(of sourceID: UUID) async {
        if let task = running[sourceID]?.task { await task.value }
    }

    func cancel(_ sourceID: UUID) { running[sourceID]?.task.cancel() }

    /// Runs a scan to its end and returns the last phase.
    @discardableResult
    func scanToEnd(_ source: SourceInfo) async -> ScanPhase? {
        var last: ScanPhase?
        for await phase in scan(source) { last = phase }
        return last
    }

    private func report(_ phase: ScanPhase, for id: UUID) {
        running[id]?.latest = phase
        running[id]?.listeners.values.forEach { $0.yield(phase) }
        guard phase.isFinal else { return }
        running[id]?.listeners.values.forEach { $0.finish() }
        running[id] = nil
    }

    private func run(_ source: SourceInfo) async {
        var done = 0, total = 0
        do {
            report(.finished(try await work(source, done: &done, total: &total)), for: source.id)
        } catch let problem as SourceProblem {
            if problem == .folderNotConnected { try? await store.setConnected(false, for: source.id) }
            report(.stopped(problem, done: done, total: total), for: source.id)
        } catch {
            report(.stopped(.interrupted, done: done, total: total), for: source.id)
        }
    }

    private func work(_ source: SourceInfo, done: inout Int, total: inout Int) async throws -> ScanSummary {
        report(.looking(found: 0), for: source.id)
        let folder = try await access.open(source)
        try await store.setConnected(true, for: source.id)

        let id = source.id
        let listing = try await FileLister.list(folder.url) { count in
            Task { await self.reportFound(count, for: id) }
        }
        let known = try await store.known(in: source.id)
        var diff = ScanDiff(known: known.files, found: listing.files,
                            ignoredPaths: known.ignoredPaths, isComplete: listing.isComplete)
        if !diff.missing.isEmpty, !diff.added.isEmpty {
            diff.resolveMoves(known: known.fingerprints, found: await fingerprints(of: diff.added, in: folder.url, skipping: listing.notDownloaded))
        }
        try await store.setAvailability(.sourceMissing, for: diff.missing)

        let onlyInCloud = known.files.filter {
            listing.notDownloaded.contains($0.file.path) && !known.notDownloaded.contains($0.trackID)
        }
        try await store.setAvailability(.notDownloaded, for: onlyInCloud.map(\.trackID))

        // Back after being missing, or downloaded since the last scan: read them now.
        let here = Set(listing.files.map(\.path)).subtracting(listing.notDownloaded)
        let returned = Set(diff.returned).union(
            known.files.filter { known.notDownloaded.contains($0.trackID) && here.contains($0.file.path) }.map(\.trackID)
        ).subtracting(diff.changed.map(\.trackID))
        let jobs = diff.added.map { Job(file: $0, trackID: nil) }
            + (diff.changed + diff.moved).map { Job(file: $0.file, trackID: $0.trackID) }
            + known.files.filter { returned.contains($0.trackID) }.map { Job(file: $0.file, trackID: $0.trackID) }
        total = jobs.count
        var summary = ScanSummary()
        summary.added = diff.added.count
        summary.changed = diff.changed.count + diff.moved.count + returned.count
        summary.missing = diff.missing.count

        for batch in jobs.batches(of: 40) {
            try Task.checkCancellation()
            report(.reading(done: done, total: total), for: source.id)
            let patches = await read(batch, source: source.id, root: folder.url, listing: listing)
            // A cancelled scan or a pulled-out drive makes every read fail. That is not damage.
            try Task.checkCancellation()
            guard (try? folder.url.checkResourceIsReachable()) == true else { throw SourceProblem.folderNotConnected }
            summary.problems += patches.count { $0.availability != .ready && $0.availability != .notDownloaded }
            // No fingerprint: the file could not even be opened. Leave it for the next scan.
            try await store.apply(patches.filter { $0.availability != .damaged || $0.fingerprint != nil }, to: source.id)
            done += batch.count
        }
        if !jobs.isEmpty || !diff.missing.isEmpty { try await store.refreshDuplicates() }
        // The folder must stay open until the last file is read.
        withExtendedLifetime(folder.lease) {}
        if !listing.isComplete { throw SourceProblem.interrupted }
        return summary
    }

    private func reportFound(_ count: Int, for id: UUID) {
        if case .looking(let shown)? = running[id]?.latest, count > shown { report(.looking(found: count), for: id) }
    }

    // MARK: Reading files

    private struct Job: Sendable {
        var file: FoundFile
        var trackID: UUID?
    }

    private nonisolated func read(_ jobs: [Job], source: UUID, root: URL, listing: FileLister.Listing) async -> [TrackPatch] {
        await withTaskGroup(of: TrackPatch.self) { group in
            var waiting = jobs.makeIterator()
            var patches: [TrackPatch] = []
            // Four at a time keeps memory and heat low, with the screen still smooth.
            for _ in 0..<4 {
                guard let job = waiting.next() else { break }
                group.addTask { await self.patch(for: job, source: source, root: root, listing: listing) }
            }
            while let patch = await group.next() {
                patches.append(patch)
                guard let job = waiting.next() else { continue }
                group.addTask { await self.patch(for: job, source: source, root: root, listing: listing) }
            }
            return patches
        }
    }

    @concurrent
    private nonisolated func patch(for job: Job, source: UUID, root: URL, listing: FileLister.Listing) async -> TrackPatch {
        let url = root.appending(path: job.file.path, directoryHint: .notDirectory)
        var patch = TrackPatch(
            locationKey: LocationKey.file(source: source, path: job.file.path), existingID: job.trackID,
            fileSize: job.file.size, modifiedAt: job.file.modifiedAt, fingerprint: nil,
            tags: TrackTags(title: ""), format: AudioFormat(codec: .other, sampleRate: 0),
            duration: 0, lyrics: nil, availability: .ready
        )
        if listing.unsupported.contains(job.file.path) {
            patch.availability = .unsupported
            return patch
        }
        // Reading it would make iCloud download the whole file.
        if listing.notDownloaded.contains(job.file.path) {
            patch.availability = .notDownloaded
            return patch
        }
        patch.fingerprint = try? Fingerprint.quick(of: url, size: job.file.size)
        do {
            let result = try await MetadataReader.read(url)
            patch.tags = result.tags
            patch.format = result.format
            patch.duration = result.duration
            patch.lyrics = result.lyrics
            if let picture = result.artwork { patch.artworkKey = await artwork.save(picture) }
        } catch {
            patch.availability = switch error {
            case .damaged: .damaged
            case .copyProtected: .copyProtected
            case .unsupported: .unsupported
            case .notDownloaded: .notDownloaded
            case .sourceMissing: .sourceMissing
            }
        }
        return patch
    }

    @concurrent
    private nonisolated func fingerprints(of files: [FoundFile], in root: URL, skipping: Set<String>) async -> [String: String] {
        var result: [String: String] = [:]
        for file in files where !skipping.contains(file.path) {
            result[file.path] = try? Fingerprint.quick(of: root.appending(path: file.path), size: file.size)
        }
        return result
    }
}
