import Foundation
import iMusicCore
import SwiftData
import Testing
@testable import iMusic

/// Limits are for a debug build in a simulator on a shared Mac. They catch work that grows with the
/// square of the library, not small changes. The measured times are attached to the test.
@Suite("10,000 songs", .serialized)
struct LibraryDataSpeedTests {
    private static func song(_ n: Int, in lab: DataLab) -> TrackPatch {
        let length = 200 + Double(n % 50), year = 1980 + n % 40
        return lab.patch("Folder \(n % 50)/\(n).flac", "Song \(n)", artist: "Artist \(n % 300)", album: "Album \(n % 800)",
                         genre: "Genre \(n % 20)", track: n / 800, year: year, duration: length,
                         size: Int64(n), art: "cover\(n % 800)")
    }

    // On the main actor on purpose: LibraryDatabase stops the test if its work ever lands there.
    @Test("Adding 10,000 songs takes under 10 seconds, and every list is quick", .timeLimit(.minutes(2)))
    @MainActor
    func large() async throws {
        let lab = try await DataLab(onDisk: true), store = lab.store
        let patches = (0..<10_000).map { Self.song($0, in: lab) }
        var times: [String] = []
        defer { Attachment.record(times.joined(separator: "\n"), named: "speed-10000-songs.txt") }
        func check(_ name: String, under limit: Duration, _ work: () async throws -> Bool) async throws {
            var isRight = false
            let time = try await ContinuousClock().measure { isRight = try await work() }
            times.append("\(name): \(time)")
            #expect(isRight, "\(name)")
            #expect(time < limit, "\(name)")
        }
        // The scanner sends 40 at a time.
        try await check("add", under: .seconds(10)) {
            for batch in patches.batches(of: 40) { try await store.apply(batch, to: lab.source.id) }
            return true
        }
        try await check("duplicates", under: .seconds(4)) {
            try await store.refreshDuplicates()
            return true
        }
        try await check("first page", under: .seconds(1)) {
            try await store.songs(SongQuery(limit: 200)).first?.title == "Song 0"
        }
        try await check("page by artist", under: .seconds(1)) {
            try await store.songs(SongQuery(order: .artist, limit: 200, offset: 5_000)).count == 200
        }
        try await check("all IDs", under: .seconds(3)) { try await store.songIDs().count == 10_000 }

        let cold = LibraryStore(container: lab.container)
        try await check("first look after launch", under: .seconds(6)) { try await cold.albums().count == 2_400 }
        try await check("albums", under: .seconds(1)) { try await cold.albums(sort: .year).count == 2_400 }
        try await check("artists", under: .seconds(1)) { try await cold.artists().count == 300 }
        try await check("genres", under: .seconds(1)) { try await cold.genres().count == 20 }
        try await check("smart collections", under: .seconds(3)) { try await cold.smartCollections().count == 6 }
        try await check("stations", under: .seconds(2)) { try await !cold.stations().isEmpty }
        try await check("folder", under: .seconds(1)) { try await cold.folder(in: lab.source.id).folders.count == 50 }
        try await check("first search", under: .seconds(3)) {
            try await cold.search("song 99").songs.first?.title == "Song 99"
        }
        try await check("next search", under: .milliseconds(500)) { try await !cold.search("artist 12").artists.isEmpty }

        let id = try #require(try await store.songs(SongQuery(limit: 1)).first).id
        try await check("favorite", under: .milliseconds(500)) {
            try await store.setFavorite(true, for: id)
            return true
        }
        try await check("edit", under: .seconds(4)) {
            try await store.setEdits(TagEdits(title: "New"), for: id)
            return true
        }
        try await check("scan again", under: .seconds(20)) {
            for batch in patches.batches(of: 200) { try await store.apply(batch, to: lab.source.id) }
            return true
        }
        #expect(try await store.songCount() == 10_000)
        #expect(try await store.facts([id]).first?.isFavorite == true)
    }

    @Test("A playlist with 2,000 songs is quick", .timeLimit(.minutes(1)))
    func longPlaylist() async throws {
        let lab = try await DataLab(onDisk: true), store = lab.store
        try await store.apply((0..<2_000).map { lab.patch("\($0).flac", "Song \($0)") }, to: lab.source.id)
        let ids = try await store.songIDs()
        let clock = ContinuousClock()
        var mix = UUID()
        let add = try await clock.measure { mix = try await store.createPlaylist("Long", songs: ids) }
        let items = try #require(try await store.playlist(mix)).items
        let move = try await clock.measure { try await store.moveItems([items[1_999].id], before: items[0].id, inPlaylist: mix) }
        Attachment.record("add: \(add)\nmove the last one to the top: \(move)", named: "speed-playlist.txt")
        #expect(add < .seconds(4) && move < .seconds(3))
        #expect(try await store.playlist(mix)?.items.first?.song.id == ids[1_999])
    }
}
