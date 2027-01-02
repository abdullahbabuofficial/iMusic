import Foundation
import iMusicCore

/// Measures songs one at a time: the one that plays, the ones after it, and the rest of the
/// library while the phone charges. Nothing is measured in Low Power Mode or when the phone is hot.
actor AnalysisQueue {
    /// A song that iOS keeps interrupting waits for the next launch.
    private static let maximumTries = 3

    private let store: AnalysisStore
    private let analyzer: any AudioAnalyzing
    private let songs: any AnalysisSongs
    private let conditions: any AnalysisConditions

    /// The song that plays, then the next ones.
    private var wanted: [UUID] = []
    /// What is left of the library.
    private var backfill: [UUID] = []
    private var needsListing = true
    private var measured: Set<UUID> = []
    /// Could not be opened. Tried again when the library changes.
    private var closed: Set<UUID> = []
    private var tries: [UUID: Int] = [:]

    private var current: (id: UUID, work: Task<TrackAnalysis, any Error>)?
    private var worker: Task<Void, Never>?
    private var hasNews = false
    private var didClean = false
    private var listeners: [UUID: AsyncStream<UUID>.Continuation] = [:]

    init(store: AnalysisStore, analyzer: any AudioAnalyzing, songs: any AnalysisSongs, conditions: any AnalysisConditions) {
        self.store = store
        self.analyzer = analyzer
        self.songs = songs
        self.conditions = conditions
    }

    /// Call on every song change and every change of Up Next. The next two or three songs are enough.
    func setPlaying(_ id: UUID?, next: [UUID] = []) {
        wanted = (id.map { [$0] } ?? []) + next
        // Somebody waits for this one. The song being measured now starts again later.
        if let first = wanted.first(where: isOpen), let current, current.id != first { current.work.cancel() }
        wake()
    }

    /// The IDs of songs as they are measured. Read the result from `AnalysisStore`.
    func finished() -> AsyncStream<UUID> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: UUID.self, bufferingPolicy: .bufferingNewest(64))
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.stopListening(id) } }
        return stream
    }

    /// Follows the library and the phone until the task is cancelled.
    func run(libraryChanges: AsyncStream<LibraryChange>) async {
        let phone = conditions.changes()
        wake()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for await _ in phone { await self.phoneChanged() } }
            group.addTask { for await change in libraryChanges { await self.libraryChanged(change) } }
        }
        worker?.cancel()
        current?.work.cancel()
    }

    /// Without a charger only the songs in use are measured, also when a long one is half done.
    private func phoneChanged() {
        if !conditions.allowsBackfill, let current, !wanted.contains(current.id) { current.work.cancel() }
        wake()
    }

    func libraryChanged(_ change: LibraryChange) {
        switch change {
        case .tracks(let updated, let removed):
            // The file may be a new one. Comparing its size and date is cheap.
            measured.subtract(updated)
            for id in updated { tries[id] = nil }
            if !removed.isEmpty { wanted.removeAll(where: removed.contains) }
            closed.subtract(updated)
        case .sources, .reloadEverything:
            closed = []
        case .playlists:
            return
        }
        needsListing = true
        wake()
    }

    // MARK: Working

    private func stopListening(_ id: UUID) { listeners[id] = nil }
    private func isOpen(_ id: UUID) -> Bool {
        !measured.contains(id) && !closed.contains(id) && tries[id, default: 0] < Self.maximumTries
    }

    private func wake() {
        hasNews = true
        guard worker == nil else { return }
        worker = Task(priority: .utility) {
            while self.hasNews, !Task.isCancelled {
                self.hasNews = false
                while !Task.isCancelled, let id = await self.nextSong() { await self.measure(id) }
            }
            self.worker = nil
        }
    }

    private func nextSong() async -> UUID? {
        guard conditions.allowsAnalysis else { return nil }
        if let id = wanted.first(where: isOpen) { return id }
        guard conditions.allowsBackfill else { return nil }
        while true {
            while let id = backfill.last {
                if isOpen(id) { return id }
                backfill.removeLast()
            }
            // Changes are read only when the list is done. A scan sends many of them.
            guard needsListing else { return nil }
            needsListing = false
            guard let library = await songs.library() else { return nil }
            backfill = library.playable.reversed() // taken from the end
            if !didClean {
                didClean = true
                await store.removeAll(except: library.all)
            }
        }
    }

    private func measure(_ id: UUID) async {
        guard let song = await songs.open(id) else {
            closed.insert(id)
            return
        }
        // The folder must stay open until the file is read.
        defer { withExtendedLifetime(song.lease) {} }
        if let old = await store.analysis(for: id, file: FileStamp(song.url)), old.fits(song.duration) {
            measured.insert(id)
            return
        }
        // Another song may have started while this one was opened.
        if let first = wanted.first(where: isOpen), first != id { return }

        let analyzer = analyzer
        let work = Task(priority: wanted.contains(id) ? .utility : .background) { () throws -> TrackAnalysis in
            try await analyzer.analyze(song.url)
        }
        current = (id, work)
        let result = await work.result
        current = nil
        do {
            try await store.save(result.get(), for: id)
            measured.insert(id)
            for listener in listeners.values { listener.yield(id) }
        } catch AnalysisProblem.cancelled {
            return
        } catch AnalysisProblem.paused {
            // Waiting for the phone to cool down is not the song's fault.
            if conditions.allowsAnalysis { tries[id, default: 0] += 1 }
        } catch {
            tries[id] = Self.maximumTries // damaged, or the phone is full
        }
    }
}

private extension TrackAnalysis {
    /// False when the song is now clearly longer or shorter than what was measured.
    func fits(_ duration: Double?) -> Bool {
        guard let duration, duration > 0, sampleRate > 0 else { return true }
        return abs(Double(decodedFrames) / sampleRate - duration) < 3
    }
}
