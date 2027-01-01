import Foundation
import Testing
@testable import iMusicCore

@Suite("Library scan")
struct ScanDiffTests {
    private func file(_ path: String, size: Int64 = 100, at seconds: Double = 0) -> FoundFile {
        FoundFile(path: path, size: size, modifiedAt: .base + seconds)
    }
    private func known(_ file: FoundFile, missing: Bool = false) -> KnownFile {
        KnownFile(trackID: UUID(), file: file, isMarkedMissing: missing)
    }

    @Test("A first scan adds everything")
    func firstScan() {
        let diff = ScanDiff(known: [], found: [file("a.flac"), file("b.mp3")], isComplete: true)
        #expect(diff.added.map(\.path) == ["a.flac", "b.mp3"])
        #expect(diff.missing.isEmpty)
    }

    @Test("A second scan of the same files does nothing")
    func nothingNew() {
        let files = [file("a.flac"), file("b.mp3")]
        let diff = ScanDiff(known: files.map { known($0) }, found: files, isComplete: true)
        #expect(diff.isEmpty)
        #expect(diff.unchangedCount == 2)
    }

    @Test("A new date or size means read it again", arguments: [(101, 0.0, true), (100, 60, true), (100, 1.5, false)])
    func changed(size: Int, seconds: Double, expected: Bool) {
        let old = known(file("a.flac"))
        let diff = ScanDiff(known: [old], found: [file("a.flac", size: Int64(size), at: seconds)], isComplete: true)
        #expect(diff.changed.map(\.trackID) == (expected ? [old.trackID] : []))
    }

    @Test("A renamed file keeps its song")
    func renamed() {
        let old = known(file("Old/song.flac", size: 4_242, at: 9))
        let diff = ScanDiff(known: [old], found: [file("New/01 Song.flac", size: 4_242, at: 9)], isComplete: true)
        #expect(diff.moved.map(\.trackID) == [old.trackID])
        #expect(diff.added.isEmpty && diff.missing.isEmpty)
    }

    @Test("When two files could be the renamed one, none is guessed")
    func ambiguousRename() {
        let old = [known(file("1.flac")), known(file("2.flac"))]
        let diff = ScanDiff(known: old, found: [file("3.flac"), file("4.flac")], isComplete: true)
        #expect(diff.moved.isEmpty)
        #expect(diff.added.count == 2)
        #expect(Set(diff.missing) == Set(old.map(\.trackID)))
    }

    @Test("A listing that stopped early never marks songs missing")
    func incomplete() {
        let diff = ScanDiff(known: [known(file("a.flac"))], found: [file("b.flac")], isComplete: false)
        #expect(diff.missing.isEmpty && diff.moved.isEmpty)
        #expect(diff.added.count == 1)
    }

    @Test("A removed song does not come back")
    func ignored() {
        let diff = ScanDiff(known: [], found: [file("a.flac")], ignoredPaths: ["a.flac"], isComplete: true)
        #expect(diff.isEmpty)
    }

    @Test("A missing song returns, and is reported missing only once")
    func returns() {
        let old = known(file("a.flac"), missing: true)
        #expect(ScanDiff(known: [old], found: [file("a.flac")], isComplete: true).returned == [old.trackID])
        #expect(ScanDiff(known: [old], found: [], isComplete: true).isEmpty)
    }

    @Test("The same name in two encodings is one file")
    func unicode() {
        let old = known(file("Beyonc\u{E9}.flac"))
        let diff = ScanDiff(known: [old], found: [file("Beyonce\u{301}.flac")], isComplete: true)
        #expect(diff.isEmpty)
    }

    @Test("20,000 files compare quickly")
    func large() {
        let files = (0..<20_000).map { file("Artist \($0 % 300)/\($0).flac", size: Int64($0)) }
        let old = files.map { known($0) }
        let clock = ContinuousClock()
        let time = clock.measure { #expect(ScanDiff(known: old, found: files, isComplete: true).isEmpty) }
        #expect(time < .seconds(5))
    }

    @Test("A renamed file with a new date is found by its fingerprint")
    func fingerprint() {
        let old = known(file("a.flac"))
        var diff = ScanDiff(known: [old], found: [file("b.flac", at: 90)], isComplete: true)
        #expect(diff.moved.isEmpty)
        diff.resolveMoves(known: [old.trackID: "100:aa"], found: ["b.flac": "100:aa"])
        #expect(diff.moved.map(\.trackID) == [old.trackID])
        #expect(diff.added.isEmpty && diff.missing.isEmpty)
    }

    private func media(_ id: UInt64, _ title: String) -> MediaSong {
        MediaSong(persistentID: id, title: title, artist: "A", album: "B", duration: 100.2)
    }

    @Test("A Music app song that gets a new ID keeps its history")
    func renumbered() {
        let id = UUID()
        #expect(MediaLibraryDiff(known: [id: media(1, "x")], found: [media(2, "X")]).renumbered.map(\.trackID) == [id])
        let other = MediaLibraryDiff(known: [id: media(1, "x")], found: [media(2, "y")])
        #expect(other.added.count == 1)
        #expect(other.missing == [id])
    }
}
