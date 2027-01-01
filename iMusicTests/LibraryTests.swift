import AVFoundation
import Foundation
import iMusicCore
import SwiftData
import Testing
@testable import iMusic

/// A library in memory and a music folder of its own for each test.
private struct Lab {
    let store: LibraryStore
    let scanner: LibraryScanner
    let importer: ImportService
    let folder: URL
    let source: SourceInfo

    init(songs: [String] = []) async throws {
        folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for song in songs { try FileManager.default.copyItem(at: Self.fixture(song), to: folder.appending(path: song)) }
        store = LibraryStore(container: try LibraryStore.makeContainer(inMemory: true))
        source = try await store.addSource(kind: .imported, name: "Test")
        scanner = LibraryScanner(store: store, access: FolderAccess(store: store, importedFolder: folder),
                                 artwork: ArtworkStore(folder: folder.appending(path: ".art")))
        importer = ImportService(store: store, scanner: scanner, folder: folder)
    }

    static func fixture(_ name: String) throws -> URL {
        try #require(Bundle.main.url(forResource: "Fixtures", withExtension: nil)).appending(path: name)
    }
    func scan() async throws -> ScanSummary {
        guard case .finished(let summary)? = await scanner.scanToEnd(source) else {
            throw SourceProblem.interrupted
        }
        return summary
    }
    func song(_ fileName: String) async throws -> TrackRow {
        try #require(try await store.songs(SongQuery(mergesDuplicates: false)).first { $0.fileName == fileName })
    }
    func move(_ old: String, to new: String) throws {
        try FileManager.default.moveItem(at: folder.appending(path: old), to: folder.appending(path: new))
    }
}

@Suite("Library and scanner")
struct LibraryTests {
    @Test("A scan reads every format", arguments: [
        ("a01.flac", "First Light", FormatBadge.lossless), ("hires.flac", "Wide Open", .hiRes),
        ("alac.m4a", "Apple Tree", .lossless), ("aac.m4a", "Compressed", .compressed(.aac)),
        ("mp3.mp3", "Old Friend", .compressed(.mp3)), ("bangla.mp3", "আমার সোনার গান", .compressed(.mp3)),
    ])
    func formats(file: String, title: String, badge: FormatBadge) async throws {
        let lab = try await Lab(songs: [file])
        #expect(try await lab.scan().added == 1)
        let song = try #require(try await lab.store.songs().first)
        #expect(song.title == title)
        #expect(song.badge == badge)
        #expect(abs(song.duration - 12) < 0.1)
        #expect(song.availability == .ready)
    }

    @Test("WAV and AIFF play even when their tags cannot be read", arguments: ["wav.wav", "aiff.aiff"])
    func plainFormats(file: String) async throws {
        let lab = try await Lab(songs: [file])
        _ = try await lab.scan()
        let song = try #require(try await lab.store.songs().first)
        #expect(song.badge == .lossless, "\(song)")
        #expect(song.availability == .ready)
        #expect(abs(song.duration - 12) < 0.1)
        #expect(!song.title.isEmpty)
        #expect(try await assetProblem(file) == nil)
    }

    /// What AVFoundation says about a file, in words, for the log.
    private func assetProblem(_ file: String) async throws -> String? {
        let url = try #require(Bundle.main.url(forResource: "Fixtures", withExtension: nil)).appending(path: file)
        let asset = AVURLAsset(url: url, options: nil)
        do {
            let isPlayable = try await asset.load(.isPlayable)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            guard let track = tracks.first else { return "playable \(isPlayable), no sound track" }
            let formats = try await track.load(.formatDescriptions)
            _ = try await asset.load(.hasProtectedContent)
            let seconds = try await asset.load(.duration).seconds
            _ = try await track.load(.estimatedDataRate)
            return isPlayable && !formats.isEmpty && seconds > 0 ? nil : "playable \(isPlayable), \(formats.count) formats, \(seconds) s"
        } catch {
            return "\(error)"
        }
    }

    @Test("A damaged and an unsupported file are shown with their reason, and the scan goes on")
    func problems() async throws {
        let lab = try await Lab(songs: ["damaged.flac", "old.wma", "a01.flac"])
        let summary = try await lab.scan()
        #expect(summary.added == 3)
        #expect(try await lab.song("old").availability == .unsupported)
        #expect(try await lab.song("damaged").availability == .damaged)
        #expect(try await lab.song("a01").availability == .ready)
    }

    @Test("A second scan changes nothing, and favorites, plays and IDs stay")
    func rescan() async throws {
        let lab = try await Lab(songs: ["a01.flac", "a02.flac"])
        _ = try await lab.scan()
        let before = try await lab.song("a01")
        try await lab.store.setFavorite(true, for: before.id)
        try await lab.store.countPlay(of: before.id)
        #expect(try await lab.scan() == ScanSummary())

        // A newer date makes the scanner read the file again.
        try FileManager.default.setAttributes([.modificationDate: Date.now + 60],
                                              ofItemAtPath: lab.folder.appending(path: "a01.flac").path)
        #expect(try await lab.scan().changed == 1)
        let facts = try #require(try await lab.store.facts([before.id]).first)
        #expect(facts.isFavorite && facts.playCount == 1)
    }

    @Test("A renamed file keeps its song")
    func rename() async throws {
        let lab = try await Lab(songs: ["a01.flac"])
        _ = try await lab.scan()
        let before = try await lab.song("a01")
        try lab.move("a01.flac", to: "renamed.flac")
        let summary = try await lab.scan()
        #expect(summary.added == 0 && summary.missing == 0)
        #expect(try await lab.song("renamed").id == before.id)
    }

    @Test("A missing file is marked, keeps its history, and comes back")
    func missing() async throws {
        let lab = try await Lab(songs: ["a01.flac", "a02.flac"])
        _ = try await lab.scan()
        let song = try await lab.song("a01")
        try lab.move("a01.flac", to: ".hidden.flac")
        #expect(try await lab.scan().missing == 1)
        #expect(try await lab.song("a01").availability == .sourceMissing)
        try lab.move(".hidden.flac", to: "a01.flac")
        _ = try await lab.scan()
        #expect(try await lab.song("a01") == song)
    }

    @Test("Undo brings a song back. Without Undo it stays away after a scan, and the file is untouched")
    func removal() async throws {
        let lab = try await Lab(songs: ["a01.flac", "a02.flac"])
        _ = try await lab.scan()
        let song = try await lab.song("a01")
        try await lab.store.requestRemoval(of: song.id)
        #expect(try await lab.store.songs().count == 1)
        try await lab.store.undoRemoval(of: song.id)
        #expect(try await lab.song("a01").id == song.id)

        try await lab.store.requestRemoval(of: song.id)
        try await lab.store.finishRemovals(olderThan: 0)
        _ = try await lab.scan()
        #expect(try await lab.store.songs(SongQuery(mergesDuplicates: false)).map(\.fileName) == ["a02"])
        #expect(FileManager.default.contentsEqual(atPath: lab.folder.appending(path: "a01.flac").path,
                                                  andPath: try Lab.fixture("a01.flac").path))
    }

    @Test("Edited tags win over the file, also after the file is read again")
    func edits() async throws {
        let lab = try await Lab(songs: ["mp3.mp3"])
        _ = try await lab.scan()
        let song = try await lab.song("mp3")
        try await lab.store.setEdits(TagEdits(title: "New Name"), for: song.id)
        try FileManager.default.setAttributes([.modificationDate: Date.now + 60],
                                              ofItemAtPath: lab.folder.appending(path: "mp3.mp3").path)
        _ = try await lab.scan()
        #expect(try await lab.song("mp3").title == "New Name")
        try await lab.store.setEdits(nil, for: song.id)
        #expect(try await lab.song("mp3").title == "Old Friend")
    }

    @Test("Importing the same file again makes no second copy")
    func importing() async throws {
        let lab = try await Lab()
        let files = try ["a01.flac", "a01-copy.flac", "old.wma", "mp3.mp3"].map(Lab.fixture)
        let report = try await lab.importer.importFiles(files)
        #expect(report == ImportService.Report(copied: 2, alreadyHere: 1, unsupported: 1, failed: 0))
        #expect(try await lab.importer.importFiles(files).copied == 0)
        #expect(try await lab.store.songs().count == 2)
    }

    @Test("Two copies of a song show once, unless merging is off")
    func duplicates() async throws {
        let lab = try await Lab(songs: ["a01.flac", "a01-copy.flac"])
        _ = try await lab.scan()
        #expect(try await lab.store.songs().count == 1)
        #expect(try await lab.store.songs(SongQuery(mergesDuplicates: false)).count == 2)
    }

    @Test("Removing the shown copy of a song shows the other copy")
    func removingOneCopy() async throws {
        let lab = try await Lab(songs: ["a01.flac", "a01-copy.flac"])
        _ = try await lab.scan()
        let shown = try #require(try await lab.store.songs().first)
        try await lab.store.requestRemoval(of: shown.id)
        try await lab.store.finishRemovals(olderThan: 0)
        #expect(try await lab.store.songs().count == 1)
    }

    @Test("A file that cannot be opened now is read by the next scan")
    func unreadable() async throws {
        let lab = try await Lab(songs: ["a01.flac"])
        let path = lab.folder.appending(path: "a01.flac").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        _ = try await lab.scan()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        _ = try await lab.scan()
        #expect(try await lab.song("a01").availability == .ready)
    }

    @Test("Removing a song from the library also takes it out of playlists")
    func playlists() throws {
        let context = ModelContext(try LibraryStore.makeContainer(inMemory: true))
        let track = Track(locationKey: "x/a.flac", addedAt: .now), playlist = Playlist(name: "Mix", createdAt: .now)
        context.insert(track)
        context.insert(playlist)
        for position in 0..<2 {
            let entry = PlaylistEntry(position: position)
            context.insert(entry)
            entry.track = track
            entry.playlist = playlist
        }
        try context.save()
        context.delete(track)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<PlaylistEntry>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Playlist>()) == 1)
    }

    @Test("10,000 songs load quickly")
    func large() async throws {
        let lab = try await Lab()
        let patches = (0..<10_000).map { number in
            TrackPatch(locationKey: LocationKey.file(source: lab.source.id, path: "\(number).flac"), existingID: nil,
                       fileSize: Int64(number), modifiedAt: .now, fingerprint: nil,
                       tags: TrackTags(title: "Song \(number)", artist: "Artist \(number % 300)", album: "Album \(number % 800)"),
                       format: AudioFormat(codec: .flac, sampleRate: 44_100), duration: 200, lyrics: nil, availability: .ready)
        }
        try await lab.store.apply(patches, to: lab.source.id)
        var first: TrackRow?
        let time = try await ContinuousClock().measure {
            first = try await lab.store.songs(SongQuery(limit: 200)).first
        }
        #expect(first?.title == "Song 0")
        // Only catches a very slow fetch. It does not prove that the index is used.
        #expect(time < .seconds(2))
    }

    @Test("A folder inside a linked folder is recognised")
    func overlap() {
        let music = URL(filePath: "/a/Music"), jazz = URL(filePath: "/a/Music/Jazz"), other = URL(filePath: "/a/Music 2")
        #expect(FolderAccess.relation(of: music, to: music) == .same)
        #expect(FolderAccess.relation(of: jazz, to: music) == .overlapping)
        #expect(FolderAccess.relation(of: music, to: jazz) == .overlapping)
        #expect(FolderAccess.relation(of: other, to: music) == .separate)
    }

    @Test("Album columns follow the width, and stay even over a fold", arguments: [
        (320.0, false, 2), (382, false, 2), (867, true, 4), (900, true, 4), (1_000, false, 5),
    ])
    func grid(width: Double, hasFold: Bool, expected: Int) {
        #expect(LibraryGrid.columns(width: width, hasFold: hasFold) == expected)
        #expect(LibraryGrid.columns(width: width, hasFold: hasFold, isLargeText: true) == 1)
    }
}
