import Foundation
import iMusicCore

/// Reads one song as stereo sound at one sample rate. Used by one task at a time.
protocol PCMSource: AnyObject {
    var sampleRate: Double { get }
    var frameCount: Int64 { get }
    func seek(to frame: Int64) throws
    /// Fewer frames than asked only at the end of the song. Empty after the end.
    func read(_ frames: Int) throws -> StereoBlock
}

/// Turns a list of songs into one unbroken row of sample blocks: joins, crossfades and levels.
/// It decodes on request and plays nothing, so the same code feeds any output, or a test.
actor SongPipeline {
    /// - Parameter rate: the rate to convert to. Nil keeps the file's own.
    typealias Opener = @Sendable (_ song: PlayableSong, _ rate: Double?) throws -> any PCMSource

    struct Chunk: Sendable {
        var load: LoadID
        /// Seconds into the song.
        var start: Double
        var sampleRate: Double
        var samples: StereoBlock
        var duration: Double { Double(samples.count) / sampleRate }
    }

    enum Step: Sendable {
        case chunk(Chunk)
        /// All sound of this load was sent.
        case finished(LoadID)
        case failed(LoadID, TrackProblem)
        /// Nothing is left. New songs can still be added.
        case ended
    }

    static let chunkSeconds = 0.5

    private struct Song {
        let load: RenderLoad
        let file: PlayableSong // holds the folder open
        let source: any PCMSource
        var frame: Int64 = 0
        var framesLeft: Int64 { source.frameCount - frame }
        var duration: Double { Double(source.frameCount) / source.sampleRate }
    }

    private let makeSource: Opener
    private var mix: MixSettings
    private var startSeconds: Double
    /// The first song that opens sets it. Every later song is converted to it, so songs with the
    /// same rate join without any change to their samples.
    private var rate: Double?

    private var reading: Song?
    private var upcoming: [RenderLoad]
    /// The next song, opened early.
    private var opened: Song?
    private var searches: [LoadID: Task<Result<PlayableSong, TrackProblem>, Never>] = [:]
    private var broken: [LoadID: TrackProblem] = [:]
    /// Loads that gave sound or failed, oldest first.
    private var used: [LoadID] = []
    private var ready: [Step] = []

    init(_ loads: [RenderLoad], at seconds: Double, mix: MixSettings, open: @escaping Opener) {
        upcoming = loads
        startSeconds = seconds
        self.mix = mix
        makeSource = open
    }

    /// The next piece. Call it again only after the last call returned.
    func next() async -> Step {
        while ready.isEmpty {
            guard await produce() else { return .ended }
        }
        return ready.removeFirst()
    }

    /// Opens the next song while there is time, so the join does not wait for a slow drive.
    func prepareNext() async { _ = await openNext() }

    /// - Parameter loads: the song that is heard now, then everything after it.
    /// - Returns: false when sound of a song that is no longer wanted was already handed out.
    func setUpcoming(_ loads: [RenderLoad]) -> Bool {
        guard let heard = loads.first else { return false }
        var sent: ArraySlice<LoadID> = []
        if let index = used.firstIndex(of: heard.id) {
            sent = used[index...]
        } else if upcoming.first?.id != heard.id {
            return false
        }
        guard loads.map(\.id).starts(with: sent) else { return false }
        upcoming = Array(loads.dropFirst(sent.count))
        if let id = opened?.load.id, !upcoming.contains(where: { $0.id == id }) { opened = nil }
        return true
    }

    /// Used from the next join on.
    func setCrossfade(_ seconds: Double) { mix.crossfade = seconds }

    // MARK: Private

    /// Adds steps to `ready`. Returns false when nothing is left.
    private func produce() async -> Bool {
        guard var song = reading else { return await moveOn() }
        guard song.framesLeft > 0 else {
            finish(song)
            return true
        }
        let overlap = await overlapFrames(after: song)
        if overlap > 0, song.framesLeft <= overlap, var next = opened {
            fade(from: song, to: &next)
            return true
        }
        let wanted = min(Int64(Self.chunkSeconds * song.source.sampleRate), song.framesLeft - overlap)
        do {
            let samples = try read(&song, frames: Int(wanted))
            if samples.isEmpty {
                guard song.frame > 0 else { throw TrackProblem.damaged }
                finish(song) // the file is shorter than it says
            } else {
                add(samples, of: song, endingAt: song.frame)
                reading = song
            }
        } catch {
            reading = nil
            ready.append(.failed(song.load.id, problem(error)))
        }
        return true
    }

    private func finish(_ song: Song) {
        reading = nil
        ready.append(.finished(song.load.id))
    }

    /// Broken songs are reported in their place in the list.
    private func reportBroken() {
        while let load = upcoming.first, let problem = broken[load.id] {
            upcoming.removeFirst()
            used.append(load.id)
            ready.append(.failed(load.id, problem))
        }
    }

    /// Starts the next song that opens.
    private func moveOn() async -> Bool {
        let found = await openNext()
        reportBroken()
        guard found, let song = opened, song.load.id == upcoming.first?.id else { return !ready.isEmpty }
        take(song)
        return true
    }

    private func take(_ song: Song) {
        upcoming.removeFirst()
        used.append(song.load.id)
        opened = nil
        reading = song
    }

    /// Opens the first upcoming song that works. Other calls can run while it waits for the library.
    private func openNext() async -> Bool {
        while let load = upcoming.first(where: { broken[$0.id] == nil }) {
            if opened?.load.id == load.id { return true }
            let search = searches[load.id] ?? Task { await load.open() }
            searches[load.id] = search
            let result = await search.value
            searches[load.id] = nil
            guard opened?.load.id != load.id, upcoming.contains(where: { $0.id == load.id }) else { continue }
            do {
                let file = try result.get()
                let source = try makeSource(file, rate)
                var song = Song(load: load, file: file, source: source)
                if startSeconds > 0 {
                    song.frame = min(Int64((startSeconds * source.sampleRate).rounded()), source.frameCount)
                    try source.seek(to: song.frame)
                }
                rate = source.sampleRate
                opened = song
            } catch {
                broken[load.id] = problem(error)
            }
            startSeconds = 0 // only for the song the person chose
        }
        return false
    }

    /// 0 until the end of the song is near, and when the next song must not be mixed in.
    private func overlapFrames(after song: Song) async -> Int64 {
        let rate = song.source.sampleRate
        let longest = Crossfade.length(setting: mix.crossfade, songs: song.duration, .infinity)
        guard longest > 0, Double(song.framesLeft) / rate <= longest + Self.chunkSeconds,
              await openNext(), let next = opened, next.load.trackID != song.load.trackID else { return 0 }
        if let place = song.file.place, let nextPlace = next.file.place, place.isFollowed(by: nextPlace) { return 0 }
        // A broken song in between still counts as the join of these two.
        return Int64(Crossfade.length(setting: mix.crossfade, songs: song.duration, next.duration) * rate)
    }

    private func fade(from song: Song, to next: inout Song) {
        var song = song
        let first = song.frame
        do {
            let tail = try read(&song, frames: Int(song.framesLeft))
            guard let head = try? read(&next, frames: tail.count), !head.isEmpty else {
                broken[next.load.id] = .damaged
                opened = nil
                add(tail, of: song, endingAt: song.frame)
                return finish(song)
            }
            let mixed = Crossfade.mix(tail, into: head)
            let middle = mixed.count / 2
            add(mixed[0..<middle], of: song, endingAt: first + Int64(middle))
            finish(song)
            reportBroken()
            add(mixed[middle..<mixed.count], of: next, endingAt: Int64(mixed.count))
            take(next)
        } catch {
            reading = nil
            ready.append(.failed(song.load.id, problem(error)))
        }
    }

    private func read(_ song: inout Song, frames: Int) throws -> StereoBlock {
        var samples = try song.source.read(frames)
        song.frame += Int64(samples.count)
        if mix.matchesVolume { samples.multiply(by: song.file.matchGain) }
        return samples
    }

    /// Cuts long sound into chunks.
    private func add(_ samples: StereoBlock, of song: Song, endingAt end: Int64) {
        let rate = song.source.sampleRate
        let size = max(1, Int(Self.chunkSeconds * rate))
        let first = end - Int64(samples.count)
        for start in stride(from: 0, to: samples.count, by: size) {
            let range = start..<min(start + size, samples.count)
            ready.append(.chunk(Chunk(load: song.load.id, start: Double(first + Int64(start)) / rate, sampleRate: rate,
                                      samples: range.count == samples.count ? samples : samples[range])))
        }
    }

    private func problem(_ error: any Error) -> TrackProblem { error as? TrackProblem ?? .damaged }
}
