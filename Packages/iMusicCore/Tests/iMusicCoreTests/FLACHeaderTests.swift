import Foundation
import Testing
@testable import iMusicCore

@Suite("FLAC files")
struct FLACHeaderTests {
    /// The same songs the app tests use.
    private static let fixtures = URL(filePath: #filePath)
        .deletingLastPathComponent().appending(path: "../../../../Fixtures").standardizedFileURL

    private func header(_ data: Data) throws -> FLACHeader {
        try FLACHeader { offset, count in
            guard offset < UInt64(data.count) else { return Data() }
            return data.dropFirst(Int(offset)).prefix(count)
        }
    }
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Self.fixtures.appending(path: name))
    }

    @Test("Format, tags and cover")
    func reads() throws {
        let song = try header(fixture("a01.flac"))
        #expect(song.trackTags == TrackTags(title: "First Light", artist: "Test Artist", album: "Joined Album",
                                            genre: "Ambient", track: 1, year: 2026))
        #expect(song.sampleRate == 44_100 && song.bitDepth == 16 && song.channels == 2)
        #expect(song.duration == 12)
        #expect(song.picture?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
    }

    @Test("24-bit Hi-Res")
    func hiRes() throws {
        let song = try header(fixture("hires.flac"))
        #expect(song.sampleRate == 96_000 && song.bitDepth == 24)
        #expect(song.picture == nil)
    }

    @Test("An ID3 tag in front does not matter")
    func id3First() throws {
        let tag = Data("ID3".utf8) + [4, 0, 0, 0, 0, 1, 2] + Data(count: 130)
        #expect(try header(tag + fixture("a01.flac")).first("TITLE") == "First Light")
    }

    @Test("Other files are refused")
    func refuses() throws {
        let mp3 = try fixture("mp3.mp3")
        #expect(throws: FLACHeader.Problem.notFLAC) { try header(mp3) }
        #expect(throws: FLACHeader.Problem.notFLAC) { try header(Data()) }
        let cut = try fixture("a01.flac").prefix(20)
        #expect(throws: FLACHeader.Problem.damaged) { try header(Data(cut)) }
    }

    @Test("Damaged headers never crash", arguments: 0..<400)
    func fuzz(seed: Int) throws {
        var random = SeededRandom(UInt64(seed))
        var data = try Data(fixture("a01.flac").prefix(9_000))
        for _ in 0..<12 {
            data[Int.random(in: 4..<400, using: &random)] = UInt8.random(in: 0...255, using: &random)
        }
        _ = try? header(data)
    }

    @Test("Numbers as people write them", arguments: [
        ("3/12", 3), ("03", 3), (" 7", 7), ("0", nil), ("A1", nil), ("99999999999999999999", nil),
    ] as [(String, Int?)])
    func numbers(text: String, expected: Int?) { #expect(TagNumber.first(text) == expected) }

    @Test("Years", arguments: [("1999-05-01", 1999), ("May 2004", 2004), ("99", nil)] as [(String, Int?)])
    func years(text: String, expected: Int?) { #expect(TagNumber.year(text) == expected) }

    @Test("File kinds", arguments: [
        ("a.FLAC", AudioFileKind.playable), ("b.wma", .unsupported), ("._a.mp3", .ignored), ("cover.jpg", .ignored),
    ])
    func kinds(name: String, expected: AudioFileKind) { #expect(AudioFileKind(fileName: name) == expected) }
}
