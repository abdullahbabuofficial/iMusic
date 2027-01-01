import Foundation
import iMusicCore
import Synchronization
import Testing
@testable import iMusic

// Stand-ins for the player tests: no sound, no files, and time that moves only when a test says so.

/// A clock that is moved by hand.
final class ManualTime: Sendable {
    private struct Sleeper {
        let id: UUID
        let end: Double
        let wake: CheckedContinuation<Void, any Error>
    }

    private let state = Mutex<(now: Double, sleepers: [Sleeper])>((1_000, []))

    var time: PlayerTime {
        PlayerTime(now: { [self] in state.withLock { $0.now } }, sleepUntil: { [self] in try await sleep(until: $0) })
    }

    var sleeperCount: Int { state.withLock { $0.sleepers.count } }

    func advance(_ seconds: Double) {
        let due = state.withLock { state in
            state.now += seconds
            let now = state.now
            let due = state.sleepers.filter { $0.end <= now }
            state.sleepers.removeAll { $0.end <= now }
            return due
        }
        for sleeper in due { sleeper.wake.resume() }
    }

    private func sleep(until end: Double) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (wake: CheckedContinuation<Void, any Error>) in
                let isDue = state.withLock { state in
                    guard end > state.now, !Task.isCancelled else { return true }
                    state.sleepers.append(Sleeper(id: id, end: end, wake: wake))
                    return false
                }
                if isDue { wake.resume() }
            }
        } onCancel: {
            let sleeper = state.withLock { state in
                let index = state.sleepers.firstIndex { $0.id == id }
                return index.map { state.sleepers.remove(at: $0) }
            }
            sleeper?.wake.resume(throwing: CancellationError())
        }
    }
}

/// Remembers what it was told. A test decides what is heard.
final class FakeRenderer: AudioRendering {
    struct State {
        var loads: [RenderLoad] = []
        var starts: [(tracks: [UUID], at: Double, playing: Bool)] = []
        var upcomingChanges = 0
        var isPlaying = false
        var mix = MixSettings()
        var fades: [Double] = []
        var rebuilds = 0
    }

    let clock: PlaybackClock
    let events: AsyncStream<RenderEvent>
    let send: AsyncStream<RenderEvent>.Continuation
    private let state = Mutex(State())

    init(time: PlayerTime) {
        clock = PlaybackClock(time: time)
        (events, send) = AsyncStream.makeStream(of: RenderEvent.self)
    }

    var now: State { state.withLock { $0 } }
    var tracks: [UUID] { now.loads.map(\.trackID) }

    func start(_ loads: [RenderLoad], at seconds: Double, playing: Bool) {
        state.withLock {
            $0.loads = loads
            $0.starts.append((loads.map(\.trackID), seconds, playing))
            $0.isPlaying = playing
        }
        if let first = loads.first { clock.set(first.id, seconds: seconds, limit: .infinity, isRunning: playing) }
    }

    func setUpcoming(_ loads: [RenderLoad], after current: LoadID) {
        state.withLock {
            #expect($0.loads.first?.id == current)
            $0.loads = Array($0.loads.prefix(1)) + loads
            $0.upcomingChanges += 1
        }
    }

    func play() {
        state.withLock { $0.isPlaying = true }
        clock.run()
    }

    func pause() {
        state.withLock { $0.isPlaying = false }
        clock.freeze()
    }

    func stop() {
        state.withLock {
            $0.loads = []
            $0.isPlaying = false
        }
        clock.clear()
    }

    func setMix(_ mix: MixSettings) { state.withLock { $0.mix = mix } }
    func fadeOut(over seconds: Double) { state.withLock { $0.fades.append(seconds) } }
    func cancelFade() {}
    func rebuild() {
        stop()
        state.withLock { $0.rebuilds += 1 }
    }

    /// Takes the current load away and lets the next one be heard.
    fileprivate func moveOn() -> (old: LoadID, new: LoadID?) {
        let (old, new) = state.withLock { state in
            let old = state.loads.removeFirst().id
            return (old, state.loads.first?.id)
        }
        if let new { clock.set(new, seconds: 0, limit: .infinity, isRunning: true) }
        return (old, new)
    }
}

/// A small library in memory.
actor FakeLibrary: PlaybackLibrary, TrackURLProviding {
    private(set) var songs: [UUID: TrackRow]
    private(set) var plays: [UUID] = []
    var isReadable = true

    init(_ songs: [TrackRow]) { self.songs = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) }) }

    func rows(_ ids: [UUID]) -> [UUID: TrackRow] { songs.filter { ids.contains($0.key) } }
    func existing(_ ids: Set<UUID>) -> Set<UUID>? { isReadable ? ids.intersection(songs.keys) : nil }
    func countPlay(of id: UUID) { plays.append(id) }
    func changes() -> AsyncStream<LibraryChange> { AsyncStream { $0.finish() } }
    func song(for trackID: UUID) throws(TrackProblem) -> PlayableSong { throw .sourceMissing }

    func setFavorite(_ id: UUID) { songs[id]?.isFavorite = true }
    func remove(_ id: UUID) { songs[id] = nil }
    func breakDown() { isReadable = false }
}

final class FakeQueueStore: QueueSaving {
    private let state = Mutex<(session: SavedSession?, sessions: Int, positions: [Double])>((nil, 0, []))

    init(_ session: SavedSession? = nil) { state.withLock { $0.session = session } }

    var session: SavedSession? { state.withLock { $0.session } }
    var sessionCount: Int { state.withLock { $0.sessions } }
    var positions: [Double] { state.withLock { $0.positions } }

    func save(_ session: SavedSession) {
        state.withLock {
            $0.session = session
            $0.sessions += 1
        }
    }
    func savePosition(_ seconds: Double, in item: QueueItem.ID) { state.withLock { $0.positions.append(seconds) } }
    func load() async -> SavedSession? { session }
}

/// A player with fakes around it. Every song is 100 seconds long.
@MainActor
struct PlayerLab {
    let time = ManualTime()
    let renderer: FakeRenderer
    let library: FakeLibrary
    let saved: FakeQueueStore
    let player: PlaybackController
    let songs: [UUID]

    init(songs count: Int = 5, saved session: SavedSession? = nil, tracks: [UUID]? = nil) {
        let rows = (0..<count).map { Self.row("Song \($0)", id: tracks?[$0] ?? UUID()) }
        songs = rows.map(\.id)
        renderer = FakeRenderer(time: time.time)
        library = FakeLibrary(rows)
        saved = FakeQueueStore(session)
        player = PlaybackController(renderer: renderer, files: library, library: library, saved: saved, time: time.time)
    }

    static func row(_ title: String, id: UUID = UUID()) -> TrackRow {
        TrackRow(id: id, title: title, artist: "Artist", album: "Album", fileName: title, duration: 100,
                 badge: .lossless, artworkKey: nil, availability: .ready, isFavorite: false)
    }

    /// The load that is heard now.
    var load: LoadID { get throws { try #require(renderer.now.loads.first?.id) } }
    var track: UUID? { player.queueItem?.trackID }

    /// Starts a list and waits until its titles are known.
    func play(at index: Int = 0, shuffled: Bool = false) async throws {
        player.play(songs, startingAt: index, shuffled: shuffled)
        player.handle(.started(try load))
        try await until { player.current != nil && player.upcoming.allSatisfy { $0.song != nil } }
    }

    /// The song ends by itself and the next one is heard.
    func finishSong() {
        let (old, new) = renderer.moveOn()
        player.handle(.finished(old))
        if let new { player.handle(.started(new)) }
    }

    func failSong(_ problem: TrackProblem = .damaged) {
        let old = renderer.moveOn().old
        player.handle(.failed(old, problem))
    }

    /// Waits for work on other tasks. Fails after five seconds.
    func until(_ isDone: () async -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<2_500 {
            if await isDone() { return }
            try await Task.sleep(for: .milliseconds(2))
        }
        Issue.record("It did not happen", sourceLocation: sourceLocation)
    }

    /// Gives other tasks time to do something they should not do.
    func settle() async throws { try await Task.sleep(for: .milliseconds(30)) }
}

/// Counts up from `first`, so every frame can be recognised.
final class CountingSource: PCMSource {
    let sampleRate: Double
    let frameCount: Int64
    private let first: Int
    private let failsAt: Int64?
    private var frame: Int64 = 0

    init(first: Int = 0, frames: Int, rate: Double = 100, failsAt: Int64? = nil) {
        self.first = first
        frameCount = Int64(frames)
        sampleRate = rate
        self.failsAt = failsAt
    }

    func seek(to frame: Int64) { self.frame = frame }

    func read(_ frames: Int) throws -> StereoBlock {
        if let failsAt, frame >= failsAt { throw TrackProblem.damaged }
        let count = min(Int64(frames), frameCount - frame)
        let values = (frame..<(frame + count)).map { Float(first + Int($0)) }
        frame += count
        return StereoBlock(left: values, right: values.map { -$0 })
    }
}
