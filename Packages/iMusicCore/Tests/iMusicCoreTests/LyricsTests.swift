import Foundation
import Testing
@testable import iMusicCore

@Suite("Lyrics")
struct LyricsTests {
    @Test("Timed lines sort by time, and one line can be sung twice")
    func synced() throws {
        let lyrics = try #require(Lyrics("[ti:First Rain]\r\n[00:10.50][01:00.00]Old town\n[00:05]First rain\n[00:12.5]"))
        #expect(lyrics == .synced([
            LyricLine(time: 5, text: "First rain"), LyricLine(time: 10.5, text: "Old town"),
            LyricLine(time: 12.5, text: ""), LyricLine(time: 60, text: "Old town"),
        ]))
        #expect(lyrics.lineIndex(at: 4.9) == nil)
        #expect(lyrics.lineIndex(at: 5) == 0)
        #expect(lyrics.lineIndex(at: 59.9) == 2)
        #expect(lyrics.lineIndex(at: 999) == 3)
    }

    @Test("The offset header moves every line", arguments: [("+500", 9.5), ("-500", 10.5), ("99999", 0)])
    func offset(value: String, expected: Double) {
        #expect(Lyrics("[offset:\(value)]\n[00:10.00]Hi") == .synced([LyricLine(time: expected, text: "Hi")]))
    }

    @Test("Plain lyrics keep their verses, and section names stay")
    func plain() {
        #expect(Lyrics("\n[Chorus]\nRain\n\nTown\n\n") == .plain(["[Chorus]", "Rain", "", "Town"]))
        #expect(Lyrics("plain")?.lineIndex(at: 3) == nil)
    }

    @Test("Nothing to show", arguments: ["", "  \n ", "[ar:Nora Vale]\n[00:01.00]\n"])
    func nothing(text: String) { #expect(Lyrics(text) == nil) }

    @Test("Word times are removed but other signs stay")
    func wordTimes() {
        #expect(Lyrics("[00:01.00]<00:01.00>I <00:01.50>love <3") == .synced([LyricLine(time: 1, text: "I love <3")]))
    }

    @Test("Broken input never crashes", arguments: 0..<300)
    func fuzz(seed: Int) {
        var random = SeededRandom(UInt64(seed))
        let pieces = ["[", "]", "00:", "1:2", "<", ">", ":", ".", "\n", "\r", "offset", "9999999999", "গান", " ", "-"]
        let text = (0..<40).compactMap { _ in pieces.randomElement(using: &random) }.joined()
        _ = Lyrics(text)?.lineIndex(at: 1)
    }
}
