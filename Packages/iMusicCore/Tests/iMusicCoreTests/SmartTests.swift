import Foundation
import Testing
@testable import iMusicCore

@Suite("Smart collections and stations")
struct SmartTests {
    private let day = 86_400.0

    @Test("The collection drawn in the design: lossless, over 6 minutes, never played")
    func designExample() {
        let old = song("A", duration: 400, added: .base - 10 * day)
        let new = song("B", duration: 361, rate: 96_000, added: .base)
        let wrong = [song("C", duration: 360), song("D", duration: 500, codec: .mp3), song("E", duration: 500, plays: 1)]
        let rules = SmartRules(conditions: [.losslessOrBetter, .longerThan(seconds: 360), .neverPlayed], limit: 100)
        #expect(rules.songs(from: wrong + [old, new], now: .base).map(\.id) == [new.id, old.id])
    }

    @Test("Any, limits, and no rules")
    func combinations() {
        let a = song("A", favorite: true), b = song("B", genre: "Jazz"), c = song("C")
        let any = SmartRules(match: .any, conditions: [.favorite, .genre(" jazz")], order: .title)
        #expect(any.songs(from: [c, b, a], now: .base).map(\.id) == [a.id, b.id])
        #expect(SmartRules(conditions: [], order: .title, limit: 1).songs(from: [c, b, a], now: .base).map(\.id) == [a.id])
        #expect(SmartRules(conditions: [], limit: -3).songs(from: [a], now: .base).isEmpty)
    }

    @Test("Dates: never played counts as not played for a long time")
    func dates() {
        let never = song("A"), recent = song("B", plays: 1, lastPlayed: .base - 2 * day)
        let old = song("C", plays: 9, lastPlayed: .base - 200 * day, added: .base - 300 * day)
        let forgotten = SmartRules(conditions: [.notPlayedFor(days: 90)], order: .title)
        #expect(forgotten.songs(from: [never, recent, old], now: .base).map(\.id) == [never.id, old.id])
        let added = SmartRules(conditions: [.addedWithin(days: 30)], order: .title)
        #expect(added.songs(from: [never, recent, old], now: .base).map(\.id) == [never.id, recent.id])
    }

    @Test("Rules are saved and read back")
    func codable() throws {
        let rules = SmartRules(match: .any, conditions: [.codec(.flac), .releasedBetween(first: 1990, last: 1999)], limit: 50)
        #expect(try JSONDecoder().decode(SmartRules.self, from: JSONEncoder().encode(rules)) == rules)
    }

    @Test("A station needs 25 songs that can play")
    func notEnough() {
        var random = SeededRandom(1)
        let songs = (0..<24).map { song("\($0)") } + (0..<9).map { song("x\($0)", availability: .sourceMissing) }
        #expect(StationBuilder.build(.artist("nora vale"), from: songs, using: &random) == .notEnough(have: 24, need: 25))
    }

    @Test("Artists are spread out and every song plays once", arguments: 0..<40)
    func spread(seed: Int) throws {
        var random = SeededRandom(UInt64(seed))
        let songs = (0..<15).map { song("n\($0)") } + (0..<9).map { song("k\($0)", artist: "Kit Amari") }
            + (0..<6).map { song("o\($0)", artist: "Orla Finch") } + (0..<20).map { song("j\($0)", artist: "Jay", genre: "Jazz") }
        guard case .ready(let list) = StationBuilder.build(.artist("Nora Vale"), from: songs, using: &random) else {
            Issue.record("expected a station"); return
        }
        #expect(list.count == 30)
        #expect(Set(list).count == 30)
        let artists = list.compactMap { id in songs.first { $0.id == id }?.artist }
        #expect(artists.first == "Nora Vale")
        #expect(!artists.contains("Jay"))
        for pair in zip(artists, artists.dropFirst()) { #expect(pair.0 != pair.1) }
    }

    @Test("A station with one artist still plays")
    func oneArtist() {
        var random = SeededRandom(3)
        let songs = (0..<30).map { song("\($0)", genre: "") }
        guard case .ready(let list) = StationBuilder.build(.artist("Nora Vale"), from: songs, using: &random) else {
            Issue.record("expected a station"); return
        }
        #expect(Set(list).count == 30)
    }
}
