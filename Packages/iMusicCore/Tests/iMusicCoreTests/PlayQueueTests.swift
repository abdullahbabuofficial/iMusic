import Foundation
import Testing
@testable import iMusicCore

@Suite("Play queue")
struct PlayQueueTests {
    private var random = SeededRandom(7)

    private mutating func queue(_ songs: [UUID], at index: Int = 0, shuffled: Bool = false) -> PlayQueue {
        var queue = PlayQueue()
        queue.start(songs, at: index, shuffled: shuffled, using: &random)
        return queue
    }

    private mutating func prepared(_ queue: inout PlayQueue) -> QueueItem? {
        queue.upcoming(1, using: &random).first
    }

    private func upNext(_ queue: PlayQueue) -> [UUID] { queue.upNext.map(\.trackID) }

    // MARK: Order

    @Test("Starting in the middle plays on from there, and Previous reaches earlier songs")
    mutating func startInMiddle() {
        let songs = ids(5)
        var queue = queue(songs, at: 2)
        #expect(queue.current?.trackID == songs[2])
        #expect(upNext(queue) == [songs[3], songs[4]])
        #expect(queue.goBack(elapsed: 0)?.trackID == songs[1])
    }

    @Test("An index outside the list is safe", arguments: [-4, 99])
    mutating func badIndex(index: Int) {
        let songs = ids(3)
        let queue = queue(songs, at: index)
        #expect(queue.current?.trackID == (index < 0 ? songs[0] : songs[2]))
    }

    @Test("An empty queue does nothing")
    mutating func empty() {
        var queue = queue([])
        #expect(queue.isEmpty)
        #expect(queue.advance(.userSkipped, using: &random) == nil)
        #expect(queue.goBack(elapsed: 10) == nil)
        let next = prepared(&queue)
        #expect(next == nil)
    }

    @Test("Playback stops after the last song and the song stays current")
    mutating func stopsAtEnd() {
        let songs = ids(2)
        var queue = queue(songs, at: 1)
        #expect(queue.advance(.songFinished, using: &random) == nil)
        #expect(queue.current?.trackID == songs[1])
        #expect(queue.history.count == 1)
    }

    // MARK: Previous

    @Test("Previous restarts the song after three seconds")
    mutating func previousRestarts() {
        let songs = ids(3)
        var queue = queue(songs, at: 1)
        #expect(queue.goBack(elapsed: 3.01)?.trackID == songs[1])
        #expect(queue.goBack(elapsed: 3)?.trackID == songs[0])
        #expect(upNext(queue) == [songs[1], songs[2]])
        #expect(queue.goBack(elapsed: 0)?.trackID == songs[0], "the first song restarts")
    }

    // MARK: Shuffle

    @Test("Shuffle plays each song once per round and keeps the chosen song first", arguments: 0..<50)
    mutating func shuffleOncePerRound(seed: Int) {
        random = SeededRandom(UInt64(seed))
        let songs = ids(20)
        var queue = queue(songs, at: 5, shuffled: true)
        #expect(queue.current?.trackID == songs[5])
        queue.setRepeatMode(.all)
        var heard = [queue.current?.trackID]
        for _ in 1..<60 { heard.append(queue.advance(.songFinished, using: &random)?.trackID) }
        for round in 0..<3 {
            #expect(Set(heard[(round * 20)..<(round * 20 + 20)]) == Set(songs))
        }
        for pair in zip(heard, heard.dropFirst()) { #expect(pair.0 != pair.1) }
    }

    @Test("Every order is about equally likely")
    func shuffleIsFair() {
        var random = SeededRandom(99)
        var counts: [[Int]: Int] = [:]
        for _ in 0..<12_000 {
            var list = [1, 2, 3]
            list.fisherYatesShuffle(using: &random)
            counts[list, default: 0] += 1
        }
        #expect(counts.count == 6)
        for count in counts.values { #expect((1_800...2_200).contains(count)) }
    }

    @Test("Turning shuffle on keeps the current song and does not repeat played ones")
    mutating func shuffleOnMidway() {
        let songs = ids(10)
        var queue = queue(songs)
        queue.advance(.songFinished, using: &random)
        queue.advance(.songFinished, using: &random)
        queue.setShuffled(true, using: &random)
        #expect(queue.current?.trackID == songs[2])
        #expect(Set(upNext(queue)) == Set(songs[3...]))
    }

    @Test("Turning shuffle off continues from the current song in the original order")
    mutating func shuffleOff() throws {
        let songs = ids(10)
        var queue = queue(songs, at: 3, shuffled: true)
        queue.advance(.userSkipped, using: &random)
        let now = try #require(queue.current?.trackID)
        let index = try #require(songs.firstIndex(of: now))
        queue.setShuffled(false, using: &random)
        #expect(upNext(queue) == Array(songs[(index + 1)...]))
    }

    @Test("Shuffle off while an added song plays continues after the last song from the list")
    mutating func shuffleOffDuringAddedSong() {
        let songs = ids(4), extra = ids(1)
        var queue = queue(songs, at: 1, shuffled: true)
        queue.playNext(extra)
        queue.advance(.songFinished, using: &random)
        #expect(queue.current?.trackID == extra[0])
        queue.setShuffled(false, using: &random)
        #expect(upNext(queue) == [songs[2], songs[3]])
    }

    // MARK: Repeat

    @Test("Repeat One repeats at the end of a song, but Next moves on")
    mutating func repeatOne() {
        let songs = ids(3)
        var queue = queue(songs)
        queue.setRepeatMode(.one)
        let next = prepared(&queue)
        #expect(next?.trackID == songs[0])
        #expect(queue.advance(.songFinished, using: &random)?.trackID == songs[0])
        #expect(queue.advance(.userSkipped, using: &random)?.trackID == songs[1])
    }

    @Test("Next is there exactly when it goes somewhere", arguments: RepeatMode.allCases)
    mutating func canSkip(mode: RepeatMode) {
        var queue = PlayQueue()
        #expect(!queue.canSkip)
        queue.start([UUID(), UUID()], at: 0, shuffled: false, using: &random)
        queue.setRepeatMode(mode)
        #expect(queue.canSkip)
        queue.advance(.userSkipped, using: &random) // to the last song
        #expect(queue.canSkip == (mode != .off))
        let could = queue.canSkip
        #expect((queue.advance(.userSkipped, using: &random) != nil) == could)
    }

    @Test("Repeat All starts the list again, without songs the user added")
    mutating func repeatAll() {
        let songs = ids(2), extra = ids(1)
        var queue = queue(songs)
        queue.setRepeatMode(.all)
        queue.addToEnd(extra)
        var heard: [UUID?] = []
        for _ in 0..<5 { heard.append(queue.advance(.songFinished, using: &random)?.trackID) }
        #expect(heard == [songs[1], extra[0], songs[0], songs[1], songs[0]])
    }

    // MARK: Failures

    @Test("Every song failing stops cleanly", arguments: RepeatMode.allCases, [1, 2, 7])
    mutating func allFail(mode: RepeatMode, count: Int) {
        var queue = queue(ids(count))
        queue.setRepeatMode(mode)
        var steps = 0
        while queue.advance(.songFailed, using: &random) != nil {
            steps += 1
            if steps > 50 { break }
        }
        #expect(steps <= count * 2)
    }

    @Test("A failed song is skipped even on Repeat One")
    mutating func failureOnRepeatOne() {
        let songs = ids(3)
        var queue = queue(songs)
        queue.setRepeatMode(.one)
        #expect(queue.advance(.songFailed, using: &random)?.trackID == songs[1])
    }

    // MARK: Editing

    @Test("Play Next songs come first, in the order they were added")
    mutating func playNextOrder() {
        let songs = ids(3), a = ids(2), b = ids(1), c = ids(1)
        var queue = queue(songs)
        queue.addToEnd(c)
        queue.playNext(a)
        queue.playNext(b)
        #expect(upNext(queue) == a + b + [songs[1], songs[2]] + c)
    }

    @Test("Play Next on an idle player starts the song")
    mutating func playNextWhenIdle() {
        let songs = ids(2)
        var queue = PlayQueue()
        queue.playNext(songs)
        #expect(queue.current?.trackID == songs[0])
        #expect(upNext(queue) == [songs[1]])
    }

    @Test("The same song can be queued twice and removed once")
    mutating func duplicates() throws {
        let songs = ids(2)
        var queue = queue(songs)
        queue.playNext([songs[1]])
        let first = try #require(queue.upNext.first)
        queue.remove([first.id])
        #expect(upNext(queue) == [songs[1]])
    }

    @Test("Moving rows matches SwiftUI's rules", arguments: [
        (IndexSet([0]), 3, [1, 2, 0, 3]),
        (IndexSet([3]), 0, [3, 0, 1, 2]),
        (IndexSet([0, 2]), 4, [1, 3, 0, 2]),
        (IndexSet([1]), 1, [0, 1, 2, 3]),
        (IndexSet([9]), 0, [0, 1, 2, 3]),
    ])
    mutating func move(source: IndexSet, destination: Int, expected: [Int]) {
        let songs = ids(5)
        var queue = queue(songs)
        queue.move(fromOffsets: source, toOffset: destination)
        #expect(upNext(queue) == expected.map { songs[$0 + 1] })
    }

    @Test("A drag stays right when a song ends during it")
    mutating func moveByID() {
        let songs = ids(5)
        var queue = queue(songs)
        let rows = queue.upNext
        queue.advance(.songFinished, using: &random)
        queue.move([rows[3].id], before: rows[1].id)
        #expect(upNext(queue) == [songs[4], songs[2], songs[3]])
        queue.move([rows[3].id], before: nil)
        #expect(upNext(queue) == [songs[2], songs[3], songs[4]])
    }

    @Test("Songs prepared for the engine are the songs that play", arguments: [true, false], RepeatMode.allCases)
    mutating func preparedIsPlayed(shuffled: Bool, mode: RepeatMode) {
        var queue = queue(ids(5), at: 2, shuffled: shuffled)
        queue.setRepeatMode(mode)
        for _ in 0..<40 {
            let prepared = queue.upcoming(4, using: &random)
            var copy = queue, copyRandom = random
            for expected in prepared {
                let played = copy.advance(.songFinished, using: &copyRandom)
                #expect(played == expected)
            }
            if queue.advance(.songFinished, using: &random) == nil {
                #expect(prepared.isEmpty)
                break
            }
        }
    }

    @Test("Removing the prepared next song prepares the right one")
    mutating func removePrepared() throws {
        let songs = ids(3)
        var queue = queue(songs)
        let first = try #require(prepared(&queue))
        queue.remove([first.id])
        let second = prepared(&queue)
        #expect(second?.trackID == songs[2])
    }

    @Test("Deleting the current song from the library moves on")
    mutating func deleteCurrent() {
        let songs = ids(3)
        var queue = queue(songs)
        queue.setRepeatMode(.all)
        let changed = queue.removeTracks([songs[0]])
        #expect(changed)
        #expect(queue.current?.trackID == songs[1])
        #expect(queue.allTrackIDs == Set(songs[1...]))
        let changedAgain = queue.removeTracks(Set(songs))
        #expect(changedAgain)
        #expect(queue.isEmpty)
    }

    @Test("Jumping down the list keeps passed songs reachable with Previous")
    mutating func jump() {
        let songs = ids(4)
        var queue = queue(songs)
        let target = queue.upNext[1]
        #expect(queue.jump(to: target.id)?.trackID == songs[2])
        #expect(upNext(queue) == [songs[3]])
        #expect(queue.goBack(elapsed: 0)?.trackID == songs[1])
    }

    @Test("Clearing Up Next stops after this song")
    mutating func clear() {
        let songs = ids(3)
        var queue = queue(songs)
        queue.clearUpNext()
        #expect(queue.advance(.songFinished, using: &random) == nil)
        queue.setRepeatMode(.all)
        #expect(queue.advance(.songFinished, using: &random)?.trackID == songs[0])
    }

    @Test("The queue survives a restart of the app")
    mutating func codable() throws {
        var queue = queue(ids(6), at: 2, shuffled: true)
        queue.setRepeatMode(.all)
        let saved = try JSONEncoder().encode(queue)
        #expect(try JSONDecoder().decode(PlayQueue.self, from: saved) == queue)
    }

    @Test("Going back across two rounds never shows a row twice")
    mutating func backAcrossRounds() {
        let songs = ids(2)
        var queue = queue(songs)
        queue.setRepeatMode(.all)
        for _ in 0..<2 { queue.advance(.songFinished, using: &random) }
        queue.goBack(elapsed: 0)
        queue.goBack(elapsed: 0)
        #expect(upNext(queue) == [songs[1], songs[0], songs[1]])
        #expect(Set(queue.upNext.map(\.id)).count == 3)
    }

    // MARK: Anything goes

    @Test("Random use never breaks the queue", arguments: 0..<200)
    mutating func fuzz(seed: Int) {
        random = SeededRandom(UInt64(seed) &* 31)
        let songs = ids(8)
        var queue = queue(songs, at: seed % 8, shuffled: seed.isMultiple(of: 2))
        for _ in 0..<120 {
            let predicted = prepared(&queue)
            switch Int.random(in: 0..<12, using: &random) {
            case 0...2:
                let next = queue.advance(.songFinished, using: &random)
                if let next { #expect(next == predicted, "the prepared song must be the one that plays") }
            case 3: queue.advance(.userSkipped, using: &random)
            case 4: queue.advance(.songFailed, using: &random)
            case 5: queue.goBack(elapsed: Double.random(in: 0...6, using: &random))
            case 6: queue.playNext(ids(1))
            case 7: queue.addToEnd(ids(1))
            case 8: queue.setShuffled(.random(using: &random), using: &random)
            case 9: queue.setRepeatMode(RepeatMode.allCases.randomElement(using: &random) ?? .off)
            case 10:
                let from = Int.random(in: 0...10, using: &random)
                queue.move(fromOffsets: [from], toOffset: Int.random(in: 0...10, using: &random))
            default:
                if let item = queue.upNext.randomElement(using: &random) { queue.remove([item.id]) }
            }
            #expect(!queue.isEmpty)
            let waiting = queue.upNext.map(\.id)
            #expect(Set(waiting).count == waiting.count, "no place appears twice in Up Next")
            #expect(!waiting.contains { $0 == queue.current?.id }, "the current song is not also waiting")
        }
    }
}
