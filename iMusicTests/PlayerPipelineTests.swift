import Foundation
import iMusicCore
import Synchronization
import Testing
@testable import iMusic

/// One song for the pipeline: 100 frames a second, and every frame has its own number.
private struct TestSong: Sendable {
    var name: String
    var first = 0
    var frames = 1_000
    var failsAt: Int64?
    var gain: Float = 1
    var place: AlbumPlace?
    var problem: TrackProblem?

    let id = LoadID()
    let trackID = UUID()

    var load: RenderLoad {
        let file = PlayableSong(url: URL(filePath: "/" + name), matchGain: gain, place: place)
        let problem = problem
        return RenderLoad(id: id, trackID: trackID) { problem.map { .failure($0) } ?? .success(file) }
    }
}

private func pipeline(_ songs: [TestSong], at seconds: Double = 0, mix: MixSettings = MixSettings(),
                      rates: RateLog? = nil) -> SongPipeline {
    let known = Dictionary(songs.map { ("/" + $0.name, $0) }, uniquingKeysWith: { first, _ in first })
    return SongPipeline(songs.map(\.load), at: seconds, mix: mix) { file, rate in
        let song = try #require(known[file.url.path])
        rates?.wanted.withLock { $0.append(rate) }
        return CountingSource(first: song.first, frames: song.frames, failsAt: song.failsAt)
    }
}

private final class RateLog: Sendable { let wanted = Mutex<[Double?]>([]) }

/// Everything a pipeline made.
private struct Output {
    var sound = StereoBlock()
    /// Each song with its frames, and how it ended.
    var log: [String] = []
    /// Where each chunk says it is.
    var starts: [LoadID: [Double]] = [:]

    init(_ pipeline: SongPipeline, _ songs: [TestSong], limit: Int = 10_000) async {
        let names = Dictionary(songs.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var frames = 0
        for _ in 0..<limit {
            switch await pipeline.next() {
            case .chunk(let chunk):
                sound.append(chunk.samples)
                frames += chunk.samples.count
                starts[chunk.load, default: []].append(chunk.start)
            case .finished(let id):
                log.append("\(names[id] ?? "?") \(frames)")
                frames = 0
            case .failed(let id, let problem):
                log.append("\(names[id] ?? "?") \(problem)")
                frames = 0
            case .ended:
                return
            }
        }
    }
}

@Suite("Joining songs")
struct PlayerPipelineTests {
    @Test("Songs join without a missing or added frame, whatever their length", arguments: [[1_000, 1_000], [333, 1, 7, 51, 990]])
    func gapless(lengths: [Int]) async {
        var songs: [TestSong] = [], first = 0
        for (index, frames) in lengths.enumerated() {
            songs.append(TestSong(name: "s\(index)", first: first, frames: frames))
            first += frames
        }
        let output = await Output(pipeline(songs), songs)
        #expect(output.sound.left == (0..<first).map(Float.init))
        #expect(output.sound.right == (0..<first).map { -Float($0) })
        #expect(output.log == lengths.enumerated().map { "s\($0) \($1)" })
        #expect(output.starts[songs[0].id]?.prefix(3) == (lengths[0] > 100 ? [0, 0.5, 1] : [0]))
    }

    @Test("It can start inside a song, and only the first song starts there")
    func startInside() async {
        let songs = [TestSong(name: "a"), TestSong(name: "b", first: 1_000)]
        let output = await Output(pipeline(songs, at: 7.5), songs)
        #expect(output.sound.left == (750..<2_000).map(Float.init))
        #expect(output.starts[songs[0].id]?.first == 7.5)
        #expect(output.starts[songs[1].id]?.first == 0)
    }

    @Test("Starting at the very end goes on with the next song")
    func startAtEnd() async {
        let songs = [TestSong(name: "a"), TestSong(name: "b")]
        let output = await Output(pipeline(songs, at: 10), songs)
        #expect(output.log == ["a 0", "b 1000"])
    }

    @Test("Broken songs are reported in their place, and the songs around them still join")
    func broken() async {
        let songs = [
            TestSong(name: "gone", problem: .sourceMissing), TestSong(name: "a"), TestSong(name: "x", problem: .unsupported),
            TestSong(name: "y", problem: .damaged), TestSong(name: "b", first: 1_000), TestSong(name: "z", problem: .copyProtected),
        ]
        let output = await Output(pipeline(songs), songs)
        #expect(output.log == ["gone sourceMissing", "a 1000", "x unsupported", "y damaged", "b 1000", "z copyProtected"])
        #expect(output.sound.left == (0..<2_000).map(Float.init))
    }

    @Test("A song that breaks in the middle plays until there, then the next one starts")
    func breaksInside() async {
        let songs = [TestSong(name: "a", failsAt: 300), TestSong(name: "b")]
        let output = await Output(pipeline(songs), songs)
        #expect(output.log == ["a damaged", "b 1000"])
        #expect(output.sound.count == 1_300)
    }

    @Test("Only broken songs end at once")
    func allBroken() async {
        let songs = (0..<4).map { TestSong(name: "\($0)", problem: .damaged) }
        let output = await Output(pipeline(songs), songs)
        #expect(output.log == ["0 damaged", "1 damaged", "2 damaged", "3 damaged"])
        #expect(output.sound.isEmpty)
    }

    @Test("The first song sets the sample rate, and the others are converted to it")
    func rates() async {
        let songs = [TestSong(name: "a"), TestSong(name: "b"), TestSong(name: "c")], log = RateLog()
        _ = await Output(pipeline(songs, rates: log), songs)
        #expect(log.wanted.withLock { $0 } == [nil, 100, 100])
    }

    @Test("The level of a song is used only while volume matching is on", arguments: [true, false])
    func level(isOn: Bool) async {
        let songs = [TestSong(name: "a", first: 2, frames: 10, gain: 0.5)]
        let output = await Output(pipeline(songs, mix: MixSettings(matchesVolume: isOn)), songs)
        #expect(output.sound.left.first == (isOn ? 1 : 2))
    }

    // MARK: Changing what comes next

    @Test("The songs after the current one can change while it plays")
    func changeUpcoming() async {
        let songs = ["a", "b", "c", "d"].map { TestSong(name: $0) }
        let line = pipeline(songs)
        for _ in 0..<10 { _ = await line.next() }
        await line.prepareNext() // b is open already
        #expect(await line.setUpcoming([songs[0], songs[2], songs[1]].map(\.load)))
        #expect(await Output(line, songs).log == ["a 500", "c 1000", "b 1000"])
    }

    @Test("It says so when sound of a song that is no longer wanted was already given away")
    func changeTooLate() async {
        let songs = ["a", "b", "c"].map { TestSong(name: $0, frames: 100) }
        let line = pipeline(songs)
        for _ in 0..<4 { _ = await line.next() } // a, its end, and the first part of b
        #expect(await line.setUpcoming([songs[0], songs[2]].map(\.load)) == false)
        #expect(await line.setUpcoming([songs[0], songs[1], songs[2]].map(\.load)))
        #expect(await line.setUpcoming([songs[1]].map(\.load)), "b is heard now and nothing comes after it")
        #expect(await Output(line, songs).log == ["b 50"])
    }

    @Test("Songs added after the last one ended still join")
    func addAfterEnd() async {
        let songs = ["a", "b"].map { TestSong(name: $0) }
        let line = pipeline([songs[0], songs[1]])
        #expect(await line.setUpcoming([songs[0].load]))
        #expect(await Output(line, songs).log == ["a 1000"])
        #expect(await line.setUpcoming(songs.map(\.load)))
        #expect(await Output(line, songs).log == ["b 1000"])
    }

    // MARK: Crossfade

    private let fade = MixSettings(crossfade: 2)

    @Test("A crossfade overlaps the songs, and the title changes in its middle")
    func crossfade() async {
        let songs = [TestSong(name: "a"), TestSong(name: "b", first: 5_000)]
        let output = await Output(pipeline(songs, mix: fade), songs)
        #expect(output.sound.count == 2_000 - 200)
        #expect(output.log == ["a 900", "b 900"])
        #expect(output.starts[songs[1].id]?.first == 1, "b is one second in when it takes over")
        #expect(Array(output.sound.left[..<800]) == (0..<800).map(Float.init), "untouched before the overlap")
        #expect(Array(output.sound.left[1_000...]) == (5_200..<6_000).map(Float.init), "and after it")
    }

    @Test("No crossfade inside an album in order, or when a song repeats")
    func noCrossfade() async {
        let album = UUID()
        func track(_ number: Int, _ name: String) -> TestSong {
            TestSong(name: name, place: AlbumPlace(album: album, disc: nil, track: number))
        }
        let inOrder = [track(1, "a"), track(2, "b")]
        #expect(await Output(pipeline(inOrder, mix: fade), inOrder).sound.count == 2_000)
        let mixedUp = [track(2, "a"), track(1, "b")]
        #expect(await Output(pipeline(mixedUp, mix: fade), mixedUp).sound.count == 1_800)

        let song = TestSong(name: "a").load
        let again = RenderLoad(id: LoadID(), trackID: song.trackID, open: song.open)
        let line = SongPipeline([song, again], at: 0, mix: fade) { _, _ in CountingSource(frames: 1_000) }
        #expect(await Output(line, []).sound.count == 2_000)
    }

    @Test("The overlap is at most a third of the shorter song, and a broken song does not stop it")
    func shortCrossfade() async {
        let songs = [TestSong(name: "a"), TestSong(name: "x", problem: .damaged), TestSong(name: "b", frames: 300)]
        let output = await Output(pipeline(songs, mix: MixSettings(crossfade: 12)), songs)
        #expect(output.sound.count == 1_300 - 100)
        #expect(output.log == ["a 950", "x damaged", "b 250"])
    }

    @Test("When the next song cannot be read, the current one plays to its end")
    func crossfadeIntoBroken() async {
        let songs = [TestSong(name: "a"), TestSong(name: "b", failsAt: 0), TestSong(name: "c")]
        let output = await Output(pipeline(songs, mix: fade), songs)
        #expect(output.log == ["a 1000", "b damaged", "c 1000"])
    }

    @Test("Crossfade can be turned on during a song")
    func crossfadeLater() async {
        let songs = [TestSong(name: "a"), TestSong(name: "b")]
        let line = pipeline(songs)
        _ = await line.next()
        await line.setCrossfade(2)
        #expect(await Output(line, songs).sound.count == 1_950 - 200)
    }
}

@Suite("Mixing")
struct PlayerMixingTests {
    @Test("Two different songs keep an even loudness in the overlap")
    func evenPower() {
        var random = SystemRandomNumberGenerator()
        func noise() -> StereoBlock {
            let samples = (0..<88_200).map { _ in Float.random(in: -0.3...0.3, using: &random) }
            return StereoBlock(left: samples, right: samples)
        }
        func level(_ samples: ArraySlice<Float>) -> Float { 10 * log10(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)) }
        let first = noise(), mixed = Crossfade.mix(first, into: noise())
        let wanted = level(first.left[...])
        for start in stride(from: 0, to: 88_200, by: 8_820) {
            #expect(abs(level(mixed.left[start..<(start + 8_820)]) - wanted) < 0.5)
        }
    }

    @Test("Two loud songs are held under -1 dBFS without a jump, and both ends keep their level")
    func limiter() {
        let loud = StereoBlock(left: Array(repeating: 0.99, count: 44_100), right: Array(repeating: -0.99, count: 44_100))
        let mixed = Crossfade.mix(loud, into: loud)
        #expect(mixed.left.allSatisfy { abs($0) <= 1 })
        #expect(mixed.left[2_205..<41_895].allSatisfy { $0 <= Crossfade.ceiling + 0.0001 })
        #expect(abs(mixed.left[0] - 0.99) < 0.001 && abs(mixed.left[44_099] - 0.99) < 0.001)
        for index in 1..<44_100 { #expect(abs(mixed.left[index] - mixed.left[index - 1]) < 0.001) }
    }

    @Test("Songs of one album that follow each other belong together")
    func albumOrder() {
        let album = UUID()
        func place(_ disc: Int?, _ track: Int?, on other: UUID? = nil) -> AlbumPlace { AlbumPlace(album: other ?? album, disc: disc, track: track) }
        #expect(place(nil, 1).isFollowed(by: place(nil, 2)))
        #expect(place(1, 9).isFollowed(by: place(2, 1)))
        #expect(place(nil, 4).isFollowed(by: place(1, 5)))
        #expect(place(nil, nil).isFollowed(by: place(nil, nil)), "without numbers, rather no crossfade")
        #expect(!place(1, 1).isFollowed(by: place(1, 3)))
        #expect(!place(1, 2).isFollowed(by: place(1, 1)))
        #expect(!place(1, 1).isFollowed(by: place(1, 2, on: UUID())))
    }

    @Test("Volume matching: one level for an album, and no quiet song is raised into distortion")
    func volume() {
        func decibels(_ gain: Float) -> Double { 20 * log10(Double(gain)) }
        typealias Level = VolumeMatch.Level
        #expect(VolumeMatch.gain(song: nil, album: []) == 1)
        #expect(abs(decibels(VolumeMatch.gain(song: Level(loudness: -8, truePeak: 0), album: [])) + 8) < 0.01)
        #expect(abs(decibels(VolumeMatch.gain(song: Level(loudness: -30, truePeak: -20), album: [])) - 6) < 0.01)
        #expect(abs(decibels(VolumeMatch.gain(song: Level(loudness: -20, truePeak: -3), album: [])) - 2) < 0.01)
        #expect(VolumeMatch.gain(song: Level(loudness: -20, truePeak: nil), album: []) == 1)
        let album = [Level(loudness: -9, truePeak: -0.5), Level(loudness: -20, truePeak: -6)]
        for song in album { #expect(abs(decibels(VolumeMatch.gain(song: song, album: album)) + 5) < 0.01) }
    }
}
