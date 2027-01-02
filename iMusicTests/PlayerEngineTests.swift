import AVFAudio
import Foundation
import iMusicCore
import MediaPlayer
import Synchronization
import Testing
import UIKit
@testable import iMusic

// The real renderer, rendering into memory instead of a speaker.

private func fixture(_ name: String) throws -> URL {
    try #require(Bundle.main.url(forResource: "Fixtures", withExtension: nil)).appending(path: name)
}

private func load(_ name: String) throws -> RenderLoad {
    let url = try fixture(name)
    return RenderLoad(id: LoadID(), trackID: UUID()) { .success(PlayableSong(url: url)) }
}

/// A file as plain samples, read in one piece.
private func samples(_ name: String) throws -> StereoBlock {
    let source = try AudioFileSource(PlayableSong(url: try fixture(name)), rate: nil)
    return try source.read(Int(source.frameCount))
}

private func sixteenBit(_ sample: Float) -> Int { Int((sample * 32_768).rounded()) }

private func biggestDifference(_ a: [Float], _ b: [Float]) -> Int {
    zip(a, b).reduce(0) { max($0, abs(sixteenBit($1.0) - sixteenBit($1.1))) }
}

/// Upward zero crossings in each second.
private func pitch(_ samples: ArraySlice<Float>, rate: Double) -> Double {
    Double(zip(samples, samples.dropFirst()).count { $0 <= 0 && $1 > 0 }) / (Double(samples.count) / rate)
}

/// The fixture tone: 441 Hz at 44,100 Hz, one turn in 100 frames, as loud as ffmpeg makes it.
private func tone(_ frame: Int) -> Int { Int((2_895.54 * sin(2 * .pi * Double(frame % 100) / 100)).rounded()) }

private func expectTone(_ sound: StereoBlock, frames: Int) {
    #expect(sound.left.count == frames && sound.right.count == frames)
    var biggest = 0
    for frame in 0..<sound.count {
        biggest = max(biggest, abs(sixteenBit(sound.left[frame]) - tone(frame)), abs(sixteenBit(sound.right[frame]) - tone(frame)))
    }
    #expect(biggest <= 1, "difference in 16-bit steps")
}

@Suite("Engine, offline", .timeLimit(.minutes(2)))
struct PlayerEngineTests {
    private let renderer = EngineRenderer(output: .offline(sampleRate: 44_100))

    /// Collects events until `count` arrived.
    private func events(_ count: Int) async -> [RenderEvent] {
        var found: [RenderEvent] = []
        for await event in renderer.events {
            found.append(event)
            if found.count == count { break }
        }
        return found
    }

    @Test("Two joined files give one unbroken tone: no frame missing, none added, within 1 step of 16 bit")
    func gapless() async throws {
        let a = try load("join-a.flac"), b = try load("join-b.flac")
        renderer.start([a, b], at: 0, playing: true)
        let sound = try await renderer.render(frames: 1_000_000)
        expectTone(sound, frames: 882_000)
        // And nothing in the engine changed a sample.
        var files = try samples("join-a.flac")
        files.append(try samples("join-b.flac"))
        #expect(files.count == 882_000)
        #expect(biggestDifference(sound.left, files.left) == 0)
        #expect(await events(4) == [.started(a.id), .finished(a.id), .started(b.id), .finished(b.id)])
    }

    @Test("Starting inside a song is exact to the frame, in FLAC and in the next song")
    func seek() async throws {
        renderer.start([try load("join-a.flac"), try load("join-b.flac")], at: 7.123, playing: true)
        let sound = try await renderer.render(frames: 1_000_000)
        let first = Int((7.123 * 44_100).rounded())
        #expect(sound.count == 882_000 - first)
        var biggest = 0
        for frame in 0..<sound.count { biggest = max(biggest, abs(sixteenBit(sound.left[frame]) - tone(first + frame))) }
        #expect(biggest <= 1)
    }

    @Test("A pause loses no frame")
    func pause() async throws {
        renderer.start([try load("join-a.flac"), try load("join-b.flac")], at: 0, playing: true)
        var sound = try await renderer.render(frames: 100_000)
        renderer.pause()
        renderer.play()
        sound.append(try await renderer.render(frames: 1_000_000))
        expectTone(sound, frames: 882_000)
    }

    @Test("Songs with another sample rate are converted, and keep their pitch and length")
    func sampleRates() async throws {
        renderer.start([try load("a01.flac"), try load("wav.wav"), try load("hires.flac")], at: 0, playing: true)
        let sound = try await renderer.render(frames: 2_000_000)
        #expect(sound.count == 3 * 12 * 44_100)
        for (song, hertz) in [440.0, 262, 330].enumerated() {
            let start = song * 12 * 44_100
            #expect(abs(pitch(sound.left[(start + 44_100)..<(start + 11 * 44_100)], rate: 44_100) - hertz) < 0.5)
        }
    }

    @Test("Every format gives sound of the right length", arguments: [
        ("a01.flac", 440.0), ("alac.m4a", 392), ("aac.m4a", 349), ("mp3.mp3", 294), ("wav.wav", 262), ("aiff.aiff", 247),
        ("untagged file.mp3", 180),
    ])
    func formats(file: String, hertz: Double) throws {
        let sound = try samples(file)
        let rate = file == "wav.wav" ? 48_000.0 : 44_100
        #expect(abs(Double(sound.count) / rate - 12) < 0.1)
        #expect(abs(pitch(sound.left[44_100..<(10 * 44_100)], rate: rate) - hertz) < 0.5)
        // Both channels hold the same tone. AAC and MP3 code them with tiny differences of their own.
        let isLossless = !["m4a", "mp3"].contains(URL(filePath: file).pathExtension) || file == "alac.m4a"
        #expect(isLossless ? sound.left == sound.right : biggestDifference(sound.left, sound.right) <= 1)
    }

    @Test("A crossfade makes the two songs shorter by its length")
    func crossfade() async throws {
        renderer.setMix(MixSettings(crossfade: 3))
        renderer.start([try load("a01.flac"), try load("a02.flac")], at: 0, playing: true)
        let sound = try await renderer.render(frames: 2_000_000)
        #expect(sound.count == (12 + 12 - 3) * 44_100)
        #expect(abs(pitch(sound.left[44_100..<(8 * 44_100)], rate: 44_100) - 440) < 0.5)
        #expect(abs(pitch(sound.left[(13 * 44_100)..<(20 * 44_100)], rate: 44_100) - 554) < 0.5)
    }

    @Test("A damaged and a missing file are reported in their place, and the music goes on")
    func damaged() async throws {
        let first = try load("damaged.flac"), second = try load("not there.flac"), third = try load("short.wav")
        renderer.start([first, second, third], at: 0, playing: true)
        #expect(try await renderer.render(frames: 100_000).count == 44_100)
        #expect(await events(4) == [.failed(first.id, .damaged), .failed(second.id, .sourceMissing), .started(third.id), .finished(third.id)])
    }

    @Test("The next song can change without touching the one that is heard")
    func changeNext() async throws {
        let a = try load("join-a.flac"), b = try load("join-b.flac"), other = try load("a02.flac")
        renderer.start([a, other], at: 0, playing: true)
        var sound = try await renderer.render(frames: 44_100)
        renderer.setUpcoming([b], after: a.id)
        sound.append(try await renderer.render(frames: 1_000_000))
        expectTone(sound, frames: 882_000)
    }

    @Test("After many quick changes the last list plays")
    func quickChanges() async throws {
        let a = try load("join-a.flac"), b = try load("join-b.flac")
        let others = try (0..<40).map { _ in try load("short.wav") }
        renderer.start([a], at: 8, playing: true)
        for other in others { renderer.setUpcoming([other, b], after: a.id) }
        renderer.setUpcoming([b], after: a.id)
        let sound = try await renderer.render(frames: 1_000_000)
        // A change that comes too late makes the sound again from the time on the clock, which runs on
        // in a test. So the length is not exact here: only the songs are.
        #expect((441_000...(441_000 + 2 * 44_100)).contains(sound.count))
        #expect(await events(4) == [.started(a.id), .finished(a.id), .started(b.id), .finished(b.id)])
    }

    @Test("After many quick starts only the last one is heard")
    func quickStarts() async throws {
        let songs = try (0..<60).map { _ in try load("a02.flac") }, last = try load("join-a.flac")
        for song in songs { renderer.start([song], at: 1, playing: true) }
        renderer.start([last], at: 0, playing: true)
        let sound = try await renderer.render(frames: 1_000_000)
        expectTone(sound, frames: 441_000)
        #expect(await events(2).last == .finished(last.id))
    }

    @Test("When iOS refuses the session, nothing plays and one event says so")
    func refused() async throws {
        let renderer = EngineRenderer(output: .offline(sampleRate: 44_100)) { throw CocoaError(.featureUnsupported) }
        let song = try load("short.wav")
        renderer.start([song], at: 0, playing: true)
        for await event in renderer.events {
            guard case .refused(song.id, let position) = event else {
                Issue.record("\(event)")
                return
            }
            #expect((position ?? 0) == 0)
            break
        }
        #expect(renderer.clock.position() == nil)
    }

    @Test("The clock names the song and the place that is heard")
    func clock() async throws {
        let song = try load("a01.flac")
        renderer.start([song], at: 4, playing: false)
        for _ in 0..<1_000 where renderer.clock.position() == nil { try await Task.sleep(for: .milliseconds(2)) }
        #expect(renderer.clock.position() == PlaybackClock.Position(load: song.id, seconds: 4))
        renderer.stop()
        for _ in 0..<1_000 where renderer.clock.position() != nil { try await Task.sleep(for: .milliseconds(2)) }
        #expect(renderer.clock.position() == nil)
    }
}

/// A real library around the real renderer.
@MainActor @Suite("Player with a real library", .timeLimit(.minutes(2)))
struct PlayerLibraryTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let store: LibraryStore
    private let playback: LibraryPlayback
    private let levels: AnalysisStore

    init() async throws {
        let container = try LibraryStore.makeContainer(inMemory: true)
        store = LibraryStore(container: container)
        let folders = FolderAccess(store: store, importedFolder: folder)
        levels = AnalysisStore(folder: folder.appending(path: ".levels"))
        playback = LibraryPlayback(store: store, folders: folders, catalog: PlaybackCatalog(container: container, levels: levels))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["join-a.flac", "join-b.flac", "a01.flac", "old.wma"] {
            try FileManager.default.copyItem(at: try fixture(name), to: folder.appending(path: name))
        }
        let source = try await store.addSource(kind: .imported, name: "Test")
        let scanner = LibraryScanner(store: store, access: folders, artwork: ArtworkStore(folder: folder.appending(path: ".art")))
        await scanner.scanToEnd(source)
    }

    private func id(_ fileName: String) async throws -> UUID {
        try #require(try await store.songs(SongQuery(mergesDuplicates: false)).first { $0.fileName == fileName }).id
    }

    @Test("Match Song Volume uses the measured levels: none before, and one for a whole album")
    func volume() async throws {
        let first = try await id("join-a"), second = try await id("join-b") // both on the album "Gapless"
        func save(_ loudness: Double, for id: UUID, _ name: String, isOld: Bool = false) async throws {
            let file = isOld ? FileStamp(size: 1, modifiedAt: .distantPast) : FileStamp(folder.appending(path: name))
            try await levels.save(TrackAnalysis(source: file, peaks: [1], level: SongLevel(loudness: loudness, truePeak: -1),
                                                sampleRate: 44_100, decodedFrames: 1, trim: .none), for: id)
        }
        #expect(try await playback.song(for: first).matchGain == 1)
        try await save(-9, for: first, "join-a.flac")
        #expect(try await playback.song(for: first).matchGain == 1, "the other song is not measured yet")
        try await save(-20, for: second, "join-b.flac", isOld: true)
        #expect(try await playback.song(for: second).matchGain == 1, "the file was replaced after it was measured")
        try await save(-20, for: second, "join-b.flac")
        #expect(try await playback.song(for: second).matchGain == 1, "the album already plays, so its level must not jump")
        _ = try await playback.song(for: try await id("a01")) // something else plays in between
        let expected = VolumeMatch.factor(decibels: -5)
        #expect(abs(try await playback.song(for: first).matchGain - expected) < 0.001)
        #expect(abs(try await playback.song(for: second).matchGain - expected) < 0.001)
    }

    @Test("A track ID gives its file, and a song that cannot play gives its reason")
    func files() async throws {
        let a = try await playback.song(for: try await id("join-a")), b = try await playback.song(for: try await id("join-b"))
        #expect(a.url.lastPathComponent == "join-a.flac" && a.access != nil && a.matchGain == 1)
        #expect(try #require(a.place).isFollowed(by: try #require(b.place)))
        let unsupported = try await id("old"), gone = try await id("a01")
        await #expect(throws: TrackProblem.unsupported) { try await playback.song(for: unsupported) }
        try FileManager.default.removeItem(at: folder.appending(path: "a01.flac"))
        await #expect(throws: TrackProblem.sourceMissing) { try await playback.song(for: gone) }
        await #expect(throws: TrackProblem.sourceMissing) { try await playback.song(for: UUID()) }
    }

    @Test("Titles come from the library, and a removed song no longer exists for the player")
    func rows() async throws {
        let song = try await id("join-a")
        #expect(await playback.rows([song])[song]?.title == "Join A")
        #expect(await playback.existing([song, UUID()]) == [song])
        try await store.requestRemoval(of: song)
        #expect(await playback.existing([song]) == [])
        #expect(await playback.rows([song]).isEmpty)
    }

    @Test("From the play button to the samples: an album without a gap, even with crossfade on, and two plays counted")
    func wholePath() async throws {
        let renderer = EngineRenderer(output: .offline(sampleRate: 44_100))
        let player = PlaybackController(renderer: renderer, files: playback, library: playback, saved: FakeQueueStore())
        player.follow(session: AsyncStream { $0.finish() })
        player.setMix(MixSettings(crossfade: 6))
        let songs = [try await id("join-a"), try await id("join-b")]
        player.play(songs)
        expectTone(try await renderer.render(frames: 1_000_000), frames: 882_000)
        for _ in 0..<2_500 {
            if try await store.facts(songs).allSatisfy({ $0.playCount == 1 }), !player.isPlaying { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(try await store.facts(songs).map(\.playCount) == [1, 1])
        #expect(!player.isPlaying && player.current?.title == "Join B" && player.message == nil)
    }
}

@MainActor @Suite("System messages and the Lock Screen")
struct PlayerSystemTests {
    @Test("Interruption and route messages are read correctly")
    func sessionEvents() {
        typealias Session = AVAudioSession
        let type = AVAudioSessionInterruptionTypeKey, option = AVAudioSessionInterruptionOptionKey
        let began = Session.InterruptionType.began.rawValue, ended = Session.InterruptionType.ended.rawValue
        #expect(AudioSessionController.interruption([type: began]) == .interruptionBegan)
        #expect(AudioSessionController.interruption([type: ended, option: Session.InterruptionOptions.shouldResume.rawValue]) == .interruptionEnded(shouldResume: true))
        #expect(AudioSessionController.interruption([type: ended]) == .interruptionEnded(shouldResume: false))
        let unplugged = Session.InterruptionReason.routeDisconnected.rawValue
        #expect(AudioSessionController.interruption([type: began, AVAudioSessionInterruptionReasonKey: unplugged]) == .outputRemoved)
        #expect(AudioSessionController.interruption([:]) == nil)

        let reason = AVAudioSessionRouteChangeReasonKey
        #expect(AudioSessionController.routeChange([reason: Session.RouteChangeReason.oldDeviceUnavailable.rawValue]) == .outputRemoved)
        #expect(AudioSessionController.routeChange([reason: Session.RouteChangeReason.newDeviceAvailable.rawValue]) == nil)
    }

    @Test("The Lock Screen gets the song, the time and the speed")
    func info() async throws {
        let lab = PlayerLab()
        try await lab.play(at: 1)
        lab.time.advance(21)
        var info = NowPlayingBridge.info(NowPlayingBridge.Snapshot(lab.player), artwork: nil)
        #expect(info[MPMediaItemPropertyTitle] as? String == "Song 1")
        #expect(info[MPMediaItemPropertyArtist] as? String == "Artist")
        #expect(info[MPMediaItemPropertyPlaybackDuration] as? Double == 100)
        #expect(info[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 21)
        #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1)
        lab.player.pause()
        info = NowPlayingBridge.info(NowPlayingBridge.Snapshot(lab.player), artwork: nil)
        #expect(info[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 0)
    }

    @Test("Buttons outside the app do the same as the buttons inside")
    func commands() async throws {
        let lab = PlayerLab()
        try await lab.play()
        for command in [RemoteCommand.pause, .pause] { lab.player.perform(command) }
        #expect(!lab.player.isPlaying)
        for command in [RemoteCommand.play, .play] { lab.player.perform(command) }
        #expect(lab.player.isPlaying)
        lab.player.perform(.toggle)
        #expect(!lab.player.isPlaying)
        lab.player.perform(.next)
        #expect(lab.track == lab.songs[1])
        lab.player.perform(.seek(2))
        #expect(lab.player.elapsed == 2)
        lab.player.perform(.previous)
        #expect(lab.track == lab.songs[0])
        lab.player.perform(.shuffle(true))
        lab.player.perform(.repeatMode(.all))
        #expect(lab.player.isShuffled && lab.player.repeatMode == .all)
    }

    @Test("iOS can ask for the artwork on its own thread")
    func artwork() async throws {
        let picture = try #require(UIImage(contentsOfFile: try fixture("cover.png").path))
        let size = await Task.detached {
            NowPlayingBridge.makeArtwork(picture).image(at: CGSize(width: 50, height: 50))?.size
        }.value
        #expect(size == picture.size)
    }
}
