import Foundation
import iMusicCore
import Observation
import Synchronization
import Testing
@testable import iMusic

@MainActor @Suite("Player")
struct PlayerControllerTests {
    // MARK: Playing

    @Test("Play starts the chosen song and gives the engine several songs ahead")
    func play() async throws {
        let lab = PlayerLab(songs: 9)
        try await lab.play(at: 2)
        #expect(lab.renderer.tracks == Array(lab.songs[2...7]))
        #expect(Set(lab.renderer.now.loads.map(\.id)).count == 6)
        #expect(lab.player.isPlaying && lab.player.hasSong)
        #expect(lab.player.current?.title == "Song 2")
        #expect(lab.player.upcoming.map(\.trackID) == Array(lab.songs[3...]))
        #expect(lab.player.upcoming.first?.song?.title == "Song 3")
        #expect(lab.player.duration == 100)
    }

    @Test("An empty list changes nothing, and every button is safe without a song")
    func empty() {
        let lab = PlayerLab()
        lab.player.play([UUID]())
        lab.player.toggle()
        lab.player.next()
        lab.player.previous()
        lab.player.seek(to: 4)
        lab.player.pause()
        lab.player.clear()
        #expect(!lab.player.isPlaying && !lab.player.hasSong)
        #expect(lab.renderer.now.starts.isEmpty)
    }

    @Test("A list with titles shows them at once")
    func rowsAtOnce() {
        let lab = PlayerLab()
        lab.player.play([PlayerLab.row("One"), PlayerLab.row("Two")])
        #expect(lab.player.current?.title == "One")
        #expect(lab.player.upcoming.first?.song?.title == "Two")
    }

    @Test("The time runs with the sound, stops on pause, and publishes nothing by itself")
    func elapsed() async throws {
        let lab = PlayerLab()
        try await lab.play()
        let published = Mutex(0)
        withObservationTracking { _ = lab.player.elapsed } onChange: { published.withLock { $0 += 1 } }
        lab.time.advance(12)
        #expect(lab.player.elapsed == 12)
        #expect(published.withLock { $0 } == 0)
        lab.player.pause()
        #expect(published.withLock { $0 } == 1)
        lab.time.advance(50)
        #expect(lab.player.elapsed == 12)
        lab.player.toggle()
        lab.time.advance(1)
        #expect(lab.player.elapsed == 13)
        lab.time.advance(500)
        #expect(lab.player.elapsed == 100, "never past the end")
    }

    @Test("When a song ends, the next one is shown and the engine is not started again")
    func movesOn() async throws {
        let lab = PlayerLab(songs: 9)
        try await lab.play()
        lab.time.advance(99)
        #expect(lab.player.current?.title == "Song 0", "decoding ahead changes nothing on screen")
        lab.time.advance(1)
        lab.finishSong()
        #expect(lab.player.current?.title == "Song 1")
        #expect(lab.player.elapsed == 0)
        #expect(lab.renderer.now.starts.count == 1)
        #expect(lab.renderer.tracks == Array(lab.songs[1...6]), "one more song was added at the end")
    }

    @Test("After the last song playback stops at its start, and Play plays it again")
    func end() async throws {
        let lab = PlayerLab(songs: 2)
        try await lab.play(at: 1)
        lab.time.advance(100)
        lab.finishSong()
        #expect(!lab.player.isPlaying)
        #expect(lab.track == lab.songs[1])
        #expect(lab.player.elapsed == 0)
        #expect(lab.player.message == nil)
        lab.player.toggle()
        #expect(lab.renderer.now.starts.last?.tracks == [lab.songs[1]])
        #expect(lab.player.isPlaying)
    }

    @Test("A late event from an old song never skips the new one")
    func staleEvents() async throws {
        let lab = PlayerLab()
        try await lab.play()
        let first = try lab.load
        lab.player.next()
        lab.player.handle(.finished(first))
        lab.player.handle(.failed(first, .damaged))
        lab.player.handle(.refused(first))
        #expect(lab.track == lab.songs[1] && lab.player.isPlaying && lab.player.message == nil)

        // The same song after a seek is a new load: an end from before the seek is late too.
        let second = try lab.load
        lab.player.seek(to: 20)
        lab.player.handle(.finished(second))
        #expect(lab.track == lab.songs[1])

        // An event of a song that is only prepared does nothing either.
        lab.player.handle(.finished(lab.renderer.now.loads[1].id))
        #expect(lab.track == lab.songs[1])
        try await lab.settle()
        #expect(await lab.library.plays.isEmpty)
    }

    @Test("Next moves on, keeps a pause, and stops after the last song")
    func next() async throws {
        let lab = PlayerLab(songs: 3)
        try await lab.play()
        lab.player.next()
        #expect(lab.track == lab.songs[1] && lab.player.isPlaying)
        lab.player.pause()
        lab.player.next()
        #expect(lab.track == lab.songs[2] && !lab.player.isPlaying)
        #expect(lab.renderer.now.starts.last?.playing == false)
        lab.player.next()
        #expect(lab.track == lab.songs[2] && !lab.player.isPlaying)
    }

    @Test("Previous restarts after three seconds, and goes back before")
    func previous() async throws {
        let lab = PlayerLab()
        try await lab.play(at: 2)
        lab.time.advance(3.1)
        lab.player.previous()
        #expect(lab.track == lab.songs[2] && lab.player.elapsed == 0)
        #expect(lab.renderer.now.starts.count == 2)
        lab.time.advance(3)
        lab.player.previous()
        #expect(lab.track == lab.songs[1])
    }

    @Test("Seek moves the time at once, also while paused, and keeps the prepared songs")
    func seek() async throws {
        let lab = PlayerLab()
        try await lab.play()
        let prepared = lab.renderer.now.loads.dropFirst().map(\.id)
        lab.player.seek(to: 42)
        #expect(lab.player.elapsed == 42)
        #expect(lab.renderer.now.loads.dropFirst().map(\.id) == prepared)
        lab.player.pause()
        lab.player.seek(to: 900)
        #expect(lab.player.elapsed == 100)
        #expect(lab.renderer.now.starts.last?.playing == false)
        lab.player.seek(to: -5)
        #expect(lab.player.elapsed == 0)
    }

    // MARK: Order

    @Test("What the engine prepared is what plays, over several shuffled rounds")
    func preparedIsPlayed() async throws {
        let lab = PlayerLab(songs: 7)
        lab.player.setRepeatMode(.all)
        try await lab.play(shuffled: true)
        var heard: [UUID?] = [lab.track]
        for _ in 1..<28 {
            let prepared = lab.renderer.tracks[1]
            lab.finishSong()
            #expect(lab.track == prepared)
            heard.append(lab.track)
        }
        #expect(lab.renderer.now.starts.count == 1)
        for round in 0..<4 { #expect(Set(heard[(round * 7)..<(round * 7 + 7)]) == Set(lab.songs)) }
    }

    @Test("Repeat One repeats under new load IDs, and Next still moves on")
    func repeatOne() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.setRepeatMode(.one)
        #expect(lab.player.repeatMode == .one)
        #expect(Set(lab.renderer.tracks) == [lab.songs[0]])
        #expect(Set(lab.renderer.now.loads.map(\.id)).count == 6)
        for _ in 0..<8 {
            lab.time.advance(100)
            lab.finishSong()
            #expect(lab.track == lab.songs[0] && lab.player.elapsed == 0)
        }
        #expect(lab.renderer.now.starts.count == 1)
        try await lab.until { await lab.library.plays.count == 8 }
        lab.player.next()
        #expect(lab.track == lab.songs[1])
    }

    @Test("Turning shuffle on and off changes only what comes next")
    func shuffle() async throws {
        let lab = PlayerLab(songs: 30)
        try await lab.play(at: 4)
        lab.player.setShuffled(true)
        #expect(lab.player.isShuffled)
        #expect(Set(lab.player.upcoming.map(\.trackID)) == Set(lab.songs[5...]))
        #expect(lab.player.upcoming.map(\.trackID) != Array(lab.songs[5...]))
        #expect(Array(lab.renderer.tracks.dropFirst()) == lab.player.upcoming.prefix(5).map(\.trackID))
        lab.player.setShuffled(false)
        #expect(lab.renderer.tracks == Array(lab.songs[4...9]))
        #expect(lab.renderer.now.starts.count == 1, "the current song was not touched")
    }

    @Test("Play Next, Add to Queue, move, remove, jump and clear")
    func editing() async throws {
        let lab = PlayerLab(songs: 4), extra = [UUID(), UUID()]
        try await lab.play()
        let kept = lab.renderer.now.loads[1].id
        lab.player.addToEnd([extra[1]])
        #expect(lab.renderer.tracks == lab.songs + [extra[1]])
        #expect(lab.renderer.now.loads[1].id == kept, "songs that stay in their place are not prepared again")
        lab.player.playNext([extra[0]])
        #expect(lab.renderer.tracks == [lab.songs[0], extra[0]] + lab.songs[1...] + [extra[1]])

        lab.player.move([try #require(lab.player.upcoming.last?.id)], before: lab.player.upcoming.first?.id)
        #expect(lab.renderer.tracks == [lab.songs[0], extra[1], extra[0]] + lab.songs[1...])
        lab.player.move(fromOffsets: [0], toOffset: 2)
        #expect(Array(lab.renderer.tracks[1...2]) == extra)
        lab.player.remove([lab.player.upcoming[0].id])
        #expect(lab.renderer.tracks == [lab.songs[0], extra[1]] + lab.songs[1...])
        #expect(lab.renderer.now.starts.count == 1)

        lab.player.pause()
        lab.player.jump(to: lab.player.upcoming[2].id)
        #expect(lab.track == lab.songs[2] && lab.player.isPlaying)
        lab.player.clear()
        #expect(lab.renderer.tracks == [lab.songs[2]])
        #expect(lab.player.upcoming.isEmpty && lab.player.upcomingCount == 0)
    }

    @Test("Removing the current song plays the next one, and removing the only one stops")
    func removeCurrent() async throws {
        let lab = PlayerLab(songs: 2)
        try await lab.play()
        lab.player.remove([try #require(lab.player.queueItem?.id)])
        #expect(lab.track == lab.songs[1] && lab.player.isPlaying)
        lab.player.remove([try #require(lab.player.queueItem?.id)])
        #expect(!lab.player.hasSong && lab.player.current == nil && !lab.player.isPlaying)
        #expect(lab.renderer.now.loads.isEmpty)
    }

    @Test("The first song added to an empty queue waits, paused")
    func addToEmpty() {
        let lab = PlayerLab()
        lab.player.playNext([lab.songs[3]])
        #expect(lab.track == lab.songs[3] && !lab.player.isPlaying)
        #expect(lab.renderer.now.starts.isEmpty)
        lab.player.toggle()
        #expect(lab.renderer.now.starts.last?.tracks == [lab.songs[3]])
    }

    // MARK: Play counts

    @Test("A song counts when it ends by itself and half of it was heard")
    func playCount() async throws {
        let lab = PlayerLab(songs: 6)
        try await lab.play()
        lab.time.advance(30)
        lab.player.seek(to: 70) // 30 heard + 30 to come
        lab.time.advance(30)
        lab.finishSong()
        try await lab.until { await lab.library.plays == [lab.songs[0]] }

        lab.time.advance(10)
        lab.player.seek(to: 95) // only 15 heard
        lab.finishSong()
        lab.time.advance(99)
        lab.player.next() // skipped
        lab.player.seek(to: 50)
        lab.player.seek(to: 0) // heard again from the start
        lab.finishSong()
        try await lab.until { await lab.library.plays == [lab.songs[0], lab.songs[3]] }
    }

    // MARK: Failures

    @Test("A broken song is skipped once, with its name")
    func broken() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.finishSong()
        lab.failSong()
        #expect(lab.track == lab.songs[2] && lab.player.isPlaying)
        #expect(lab.player.message == .skipped(title: "Song 1", .damaged))
        #expect(lab.player.message?.text.contains("Song 1") == true)
        #expect(lab.renderer.now.starts.count == 1, "the engine went on by itself")
        lab.player.dismissMessage()
        #expect(lab.player.message == nil)
        try await lab.until { await lab.library.plays == [lab.songs[0]] }
    }

    @Test("When every song fails, playback stops with a message", arguments: RepeatMode.allCases)
    func allBroken(mode: RepeatMode) async throws {
        let lab = PlayerLab(songs: 3)
        lab.player.setRepeatMode(mode)
        lab.player.play(lab.songs)
        var failures = 0
        while lab.player.isPlaying, failures < 20 {
            lab.failSong(.sourceMissing)
            failures += 1
        }
        #expect(failures == 3)
        #expect(lab.player.message == .nothingPlays(.sourceMissing))
        #expect(lab.renderer.now.loads.isEmpty)
    }

    @Test("A broken last song ends the queue and names the song")
    func brokenAtEnd() async throws {
        let lab = PlayerLab(songs: 2)
        try await lab.play()
        lab.finishSong()
        lab.failSong()
        #expect(!lab.player.isPlaying)
        #expect(lab.player.message == .skipped(title: "Song 1", .damaged))
    }

    @Test("When iOS refuses sound, the player says so, and Play tries again from the same place")
    func refused() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.time.advance(8)
        lab.player.handle(.refused(try lab.load))
        #expect(!lab.player.isPlaying && lab.player.message == .cannotStart && lab.player.elapsed == 8)
        lab.player.toggle()
        #expect(lab.renderer.now.starts.last?.at == 8)
        #expect(lab.player.isPlaying && lab.player.message == nil)
    }

    @Test("A song dropped in the list lands where the person saw it")
    func moveInList() async throws {
        let lab = PlayerLab(songs: 5)
        try await lab.play()
        func order() -> [UUID] { lab.player.upcoming.map(\.trackID) }
        let s = lab.songs
        var shown = lab.player.upcoming.map(\.id)
        lab.player.move([0], to: 2, in: shown)
        #expect(order() == [s[2], s[1], s[3], s[4]])
        shown = lab.player.upcoming.map(\.id)
        lab.player.move([3], to: 0, in: shown)
        #expect(order() == [s[4], s[2], s[1], s[3]])
        // Only the first two are on screen: below them is the third place, not the end.
        shown = lab.player.upcoming.prefix(2).map(\.id)
        lab.player.move([0], to: 2, in: shown)
        #expect(order() == [s[2], s[4], s[1], s[3]])
        // The first song starts to play during the drag to the top.
        shown = lab.player.upcoming.map(\.id)
        lab.finishSong()
        lab.player.move([3], to: 0, in: shown)
        #expect(lab.track == s[2] && order() == [s[3], s[4], s[1]])
        // At the end of the whole queue.
        shown = lab.player.upcoming.map(\.id)
        lab.player.move([0], to: 3, in: shown)
        #expect(order() == [s[4], s[1], s[3]])
    }

    @Test("A pause, then Play during a call: the place in the song is kept")
    func refusedAfterPause() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.time.advance(8)
        lab.player.pause()
        lab.player.toggle()
        let load = try lab.load
        lab.renderer.clock.clear() // as the real renderer does
        lab.player.handle(.refused(load))
        #expect(lab.player.elapsed == 8)
        lab.player.toggle()
        #expect(lab.renderer.now.starts.last?.at == 8)
    }

    @Test("Refused in the middle of a song: the renderer says where it was")
    func refusedWhilePlaying() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.time.advance(8)
        let load = try lab.load
        lab.renderer.clock.clear()
        lab.player.handle(.refused(load, at: 8))
        #expect(!lab.player.isPlaying && lab.player.elapsed == 8)
    }

    @Test("Pausing a slow song takes the loading ring away")
    func stalledThenPaused() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.handle(.stalled(try lab.load))
        lab.player.pause()
        #expect(!lab.player.isStalled)
        lab.player.toggle()
        #expect(!lab.player.isStalled && lab.player.isPlaying)
    }

    @Test("After a restart near the end, the last seconds do not count as a play")
    func restoredNearTheEnd() async throws {
        let first = PlayerLab(songs: 2)
        try await first.play()
        first.player.seek(to: 90)
        let session = try #require(first.saved.session)
        let lab = PlayerLab(songs: 2, saved: session, tracks: first.songs)
        await lab.player.restore()
        #expect(lab.player.elapsed == 90)
        lab.player.toggle()
        lab.player.handle(.started(try lab.load))
        lab.finishSong()
        try await lab.settle()
        #expect(await lab.library.plays.isEmpty, "the length is not loaded yet")

        // And once the length is known.
        let later = PlayerLab(songs: 2, saved: session, tracks: first.songs)
        await later.player.restore()
        try await later.until { later.player.duration == 100 }
        later.player.toggle()
        later.player.handle(.started(try later.load))
        later.finishSong()
        try await later.settle()
        #expect(await later.library.plays.isEmpty)
    }

    @Test("Next works on the last song when Repeat All is on")
    func nextAtEnd() async throws {
        let lab = PlayerLab(songs: 2)
        try await lab.play(at: 1)
        #expect(!lab.player.canGoNext)
        lab.player.setRepeatMode(.all)
        #expect(lab.player.canGoNext && lab.player.upcoming.isEmpty)
        lab.player.next()
        #expect(lab.track == lab.songs[0])
    }

    @Test("A slow file stops the time on the Lock Screen until sound is back")
    func stalled() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.handle(.stalled(try lab.load))
        #expect(lab.player.isStalled && lab.player.isPlaying)
        lab.player.handle(.recovered(try lab.load))
        #expect(!lab.player.isStalled)
    }

    // MARK: Calls and headphones

    @Test("After a call, music resumes only when iOS recommends it", arguments: [true, false])
    func call(shouldResume: Bool) async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.handle(.interruptionBegan)
        #expect(!lab.player.isPlaying && !lab.renderer.now.isPlaying)
        lab.player.handle(.interruptionEnded(shouldResume: shouldResume))
        #expect(lab.player.isPlaying == shouldResume)
        #expect(lab.renderer.now.isPlaying == shouldResume)
    }

    @Test("A call never starts music that was paused before or during it")
    func pausedCall() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.pause()
        lab.player.handle(.interruptionBegan)
        lab.player.handle(.interruptionEnded(shouldResume: true))
        #expect(!lab.player.isPlaying)

        lab.player.resume()
        lab.player.handle(.interruptionBegan)
        lab.player.pause()
        lab.player.handle(.interruptionEnded(shouldResume: true))
        #expect(!lab.player.isPlaying)
    }

    @Test("Unplugged headphones pause and never resume alone, in either order of the messages", arguments: [true, false])
    func unplugged(interruptionFirst: Bool) async throws {
        let lab = PlayerLab()
        try await lab.play()
        for event in interruptionFirst ? [SessionEvent.interruptionBegan, .outputRemoved] : [.outputRemoved, .interruptionBegan] {
            lab.player.handle(event)
        }
        lab.player.handle(.interruptionEnded(shouldResume: true))
        #expect(!lab.player.isPlaying)
        lab.player.toggle()
        #expect(lab.player.isPlaying)
    }

    @Test("After an audio reset the song waits, paused, and Play builds it again at the same place")
    func reset() async throws {
        let lab = PlayerLab()
        lab.player.setMix(MixSettings(crossfade: 6, matchesVolume: true))
        try await lab.play()
        lab.time.advance(33)
        lab.player.handle(.mediaServicesReset)
        #expect(!lab.player.isPlaying && lab.player.elapsed == 33 && lab.renderer.now.rebuilds == 1)
        lab.player.handle(.interruptionEnded(shouldResume: true))
        #expect(!lab.player.isPlaying)
        lab.player.toggle()
        #expect(lab.renderer.now.starts.last?.at == 33)
        #expect(lab.renderer.now.mix == MixSettings(crossfade: 6, matchesVolume: true))
    }

    // MARK: Sleep timer

    @Test("The sleep timer fades, pauses at its end, and nothing resumes after it")
    func sleepMinutes() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.setSleepTimer(.minutes(1))
        #expect(lab.player.sleepEndsAt != nil)
        try await lab.until { lab.time.sleeperCount == 2 } // the timer, and the regular save
        lab.time.advance(51.9)
        try await lab.settle()
        #expect(lab.renderer.now.fades.isEmpty)
        lab.time.advance(0.1)
        try await lab.until { lab.renderer.now.fades == [8] }
        #expect(lab.player.isPlaying)
        try await lab.until { lab.time.sleeperCount == 2 }
        lab.time.advance(8)
        try await lab.until { !lab.player.isPlaying }
        #expect(lab.player.sleepTimer == nil && lab.player.sleepEndsAt == nil)
        #expect(lab.player.elapsed == 60)
        lab.player.handle(.interruptionEnded(shouldResume: true))
        #expect(!lab.player.isPlaying)
    }

    @Test("A timer that ends during a call keeps the music off after the call")
    func sleepDuringCall() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.setSleepTimer(.minutes(1))
        try await lab.until { lab.time.sleeperCount == 2 }
        lab.player.handle(.interruptionBegan)
        lab.time.advance(70)
        try await lab.until { lab.player.sleepTimer == nil }
        #expect(lab.renderer.now.fades.isEmpty)
        lab.player.handle(.interruptionEnded(shouldResume: true))
        #expect(!lab.player.isPlaying)
    }

    @Test("Pausing by hand ends the timer, and Play does not bring it back")
    func sleepCancelled() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.setSleepTimer(.minutes(1))
        lab.player.pause()
        #expect(lab.player.sleepTimer == nil)
        lab.player.resume()
        lab.time.advance(90)
        try await lab.settle()
        #expect(lab.player.isPlaying)
    }

    @Test("End of song sends nothing after the song, then waits at the next one")
    func sleepAtEndOfSong() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.setSleepTimer(.endOfSong)
        #expect(lab.renderer.tracks == [lab.songs[0]])
        #expect(lab.player.upcoming.count == 4, "the list on screen stays")
        lab.time.advance(100)
        lab.finishSong()
        #expect(!lab.player.isPlaying && lab.player.sleepTimer == nil)
        #expect(lab.track == lab.songs[1] && lab.player.elapsed == 0)
        lab.player.toggle()
        #expect(lab.renderer.now.starts.last?.tracks == Array(lab.songs[1...]))
    }

    @Test("Turning End of song off gives the engine its songs back")
    func sleepAtEndOfSongOff() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.setSleepTimer(.endOfSong)
        lab.player.setSleepTimer(nil)
        #expect(lab.renderer.tracks == lab.songs)
    }

    // MARK: Saving

    @Test("The queue is saved on every change, and the time every 30 seconds")
    func saving() async throws {
        let lab = PlayerLab()
        try await lab.play(at: 1)
        #expect(lab.saved.session?.queue.current?.trackID == lab.songs[1])
        lab.time.advance(7)
        lab.player.pause()
        #expect(lab.saved.session?.position == 7)
        lab.player.setShuffled(true)
        #expect(lab.saved.session?.queue.isShuffled == true)
        lab.player.resume()
        let sessions = lab.saved.sessionCount
        try await lab.until { lab.time.sleeperCount == 1 }
        lab.time.advance(30)
        try await lab.until { lab.saved.positions == [37] }
        #expect(lab.saved.sessionCount == sessions, "the long list is not written for the time alone")
    }

    @Test("A restored queue is paused at its place, without songs that left the library")
    func restore() async throws {
        let first = PlayerLab(songs: 5)
        first.player.setRepeatMode(.all)
        try await first.play(at: 1)
        first.time.advance(25)
        first.player.pause()

        let lab = PlayerLab(songs: 5, saved: first.saved.session, tracks: first.songs)
        await lab.library.remove(lab.songs[2])
        await lab.player.restore()
        #expect(!lab.player.isPlaying && lab.player.elapsed == 25 && lab.player.repeatMode == .all)
        #expect(lab.track == lab.songs[1])
        #expect(lab.player.upcoming.map(\.trackID) == [lab.songs[3], lab.songs[4]])
        #expect(lab.renderer.now.starts.isEmpty, "no sound and no file is touched at launch")
        try await lab.until { lab.player.current?.title == "Song 1" }
        lab.player.toggle()
        #expect(lab.renderer.now.starts.first?.at == 25)
    }

    @Test("When the saved song is gone, the next one waits at its start")
    func restoreWithoutCurrent() async throws {
        let first = PlayerLab(songs: 3)
        try await first.play()
        first.time.advance(25)
        first.player.pause()
        let lab = PlayerLab(songs: 3, saved: first.saved.session, tracks: first.songs)
        await lab.library.remove(lab.songs[0])
        await lab.player.restore()
        #expect(lab.track == lab.songs[1] && lab.player.elapsed == 0)
    }

    @Test("Restore never replaces a song the person already started, or a queue it cannot check")
    func restoreTooLate() async throws {
        let first = PlayerLab(songs: 3)
        try await first.play()
        let lab = PlayerLab(songs: 3, saved: first.saved.session, tracks: first.songs)
        lab.player.play([lab.songs[2]])
        await lab.player.restore()
        #expect(lab.track == lab.songs[2])

        let unreadable = PlayerLab(songs: 3, saved: first.saved.session, tracks: first.songs)
        await unreadable.library.breakDown()
        await unreadable.player.restore()
        #expect(!unreadable.player.hasSong)
        #expect(unreadable.saved.session == first.saved.session, "the saved queue is kept for the next launch")
    }

    // MARK: Library

    @Test("A song removed from the library leaves the queue, and a changed song is shown again")
    func libraryChanges() async throws {
        let lab = PlayerLab()
        try await lab.play()
        lab.player.handle(.tracks(updated: [], removed: [lab.songs[1]]))
        #expect(lab.renderer.tracks == [lab.songs[0]] + lab.songs[2...])
        lab.player.handle(.tracks(updated: [], removed: [lab.songs[0]]))
        #expect(lab.track == lab.songs[2] && lab.player.isPlaying)
        await lab.library.setFavorite(lab.songs[2])
        lab.player.handle(.tracks(updated: [lab.songs[2]], removed: []))
        try await lab.until { lab.player.current?.isFavorite == true }
    }

    @Test("A long queue shows its first 200 songs and counts all")
    func longQueue() async throws {
        let lab = PlayerLab(songs: 1_000)
        try await lab.play()
        #expect(lab.player.upcoming.count == 200 && lab.player.upcomingCount == 999)
        lab.finishSong()
        try await lab.until { lab.player.upcoming.last?.song?.title == "Song 201" }
    }

    @Test("Events from the engine, the session and the library arrive by themselves")
    func following() async throws {
        let lab = PlayerLab()
        let (session, call) = AsyncStream.makeStream(of: SessionEvent.self)
        lab.player.follow(session: session)
        try await lab.play()
        lab.renderer.send.yield(.finished(try lab.load))
        try await lab.until { lab.track == lab.songs[1] }
        call.yield(.interruptionBegan)
        try await lab.until { !lab.player.isPlaying }
    }
}

@Suite("Saved queue")
struct PlayerQueueStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private func session(_ songs: Int = 3, position: Double) -> SavedSession {
        var queue = PlayQueue(), random = SystemRandomNumberGenerator()
        queue.start((0..<songs).map { _ in UUID() }, at: 1, shuffled: true, using: &random)
        queue.setRepeatMode(.all)
        return SavedSession(queue: queue, position: position)
    }

    @Test("Queue, modes and time come back from the files")
    func roundTrip() async throws {
        let store = QueueStore(folder: folder)
        #expect(await store.load() == nil)
        let saved = session(position: 12.5)
        store.save(saved)
        #expect(await store.load() == saved)
        #expect(await QueueStore(folder: folder).load() == saved, "the next launch")
    }

    @Test("A later time counts only for the song it was saved for")
    func position() async throws {
        let store = QueueStore(folder: folder)
        let first = session(position: 1), second = session(position: 2)
        store.save(first)
        store.savePosition(61, in: try #require(first.queue.current?.id))
        #expect(await store.load()?.position == 61)
        store.save(second)
        #expect(await store.load()?.position == 2)
        store.savePosition(99, in: try #require(first.queue.current?.id))
        #expect(await store.load()?.position == 2)
    }

    @Test("A file that cannot be read means no saved queue, not a crash")
    func unreadable() async throws {
        let store = QueueStore(folder: folder)
        store.save(session(position: 3))
        _ = await store.load()
        try Data("{".utf8).write(to: folder.appending(path: "queue.json"))
        #expect(await store.load() == nil)
    }
}
