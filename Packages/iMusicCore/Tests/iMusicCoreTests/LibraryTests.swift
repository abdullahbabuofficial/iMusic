import Foundation
import Testing
@testable import iMusicCore

@Suite("Duplicates")
struct DuplicateMatcherTests {
    @Test("The same file is skipped only when size and content match")
    func sameFile() {
        #expect(DuplicateMatcher.isSameFile(size: 5, hash: "a", otherSize: 5, otherHash: "a"))
        #expect(!DuplicateMatcher.isSameFile(size: 5, hash: "a", otherSize: 6, otherHash: "a"))
        #expect(!DuplicateMatcher.isSameFile(size: 5, hash: "", otherSize: 5, otherHash: ""))
    }

    @Test("FLAC and MP3 copies merge and the better one shows")
    func merges() {
        let mp3 = song("Undertow", codec: .mp3), flac = song("undertow ", duration: 240.6)
        let hiRes = song("Undertow", duration: 240.3, rate: 96_000)
        let groups = DuplicateMatcher.groups(in: [mp3, flac, hiRes])
        #expect(groups.count == 1)
        #expect(groups.first?.best == hiRes.id)
        #expect(groups.first?.others == [flac.id, mp3.id])
    }

    @Test("A better copy on an unplugged drive does not hide one that plays")
    func availableWins() {
        let here = song("Undertow", codec: .mp3)
        let away = song("Undertow", rate: 192_000, availability: .sourceMissing)
        #expect(DuplicateMatcher.groups(in: [away, here]).first?.best == here.id)
    }

    @Test("Different songs with the same tags stay apart")
    func staysApart() {
        let pairs = [
            (song("Untitled", number: 1), song("Untitled", number: 2)),
            (song("Undertow", duration: 240), song("Undertow", duration: 250)),
            (song("Undertow"), song("Undertow", album: "Live at Halden")),
            (song("Track 1", artist: ""), song("Track 1", artist: "")),
            (song("কুল"), song("কল")),
        ]
        for (a, b) in pairs { #expect(DuplicateMatcher.groups(in: [a, b]).isEmpty) }
    }

    @Test("Small differences do not chain into one big group")
    func noChains() {
        let songs = (0..<6).map { song("Undertow", duration: 240 + Double($0) * 0.8) }
        for group in DuplicateMatcher.groups(in: songs) { #expect(group.others.count == 1) }
    }
}

@Suite("Text, formats and search")
struct TextTests {
    @Test("Sorting ignores accents and a leading article", arguments: [
        ("The Halden Trio", "halden trio"), ("  Beyoncé ", "beyonce"), ("A", "a"), ("Theory", "theory"),
        ("Ánimo", "animo"), ("রবীন্দ্রনাথ", "রবীন্দ্রনাথ"),
    ])
    func sortKey(text: String, expected: String) { #expect(TextKey.sort(text) == expected) }

    @Test("Format badges", arguments: [
        (AudioFormat(codec: .flac, sampleRate: 44_100, bitDepth: 24), FormatBadge.lossless),
        (AudioFormat(codec: .alac, sampleRate: 48_000), .lossless),
        (AudioFormat(codec: .wav, sampleRate: 88_200), .hiRes),
        (AudioFormat(codec: .aac, sampleRate: 96_000), .compressed(.aac)),
    ])
    func badge(format: AudioFormat, expected: FormatBadge) { #expect(format.badge == expected) }

    @Test("The best title match comes first")
    func ranking() {
        let exact = song("Rain"), start = song("Rainy Commute"), word = song("First Rain")
        let artist = song("Waterline", artist: "Rain Parade"), inside = song("Brainstorm")
        let search = LibrarySearch([inside, artist, word, start, exact])
        #expect(search.songs(matching: "rain") == [exact, start, word, artist, inside].map(\.id))
    }

    @Test("Words can be split between title and artist, and every word counts")
    func words() {
        let hit = song("Undertow", artist: "Nora Vale"), miss = song("Undertow", artist: "Kit Amari")
        let search = LibrarySearch([miss, hit])
        #expect(search.songs(matching: "nora under") == [hit.id])
        #expect(search.songs(matching: "   ").isEmpty)
        #expect(search.songs(matching: "zzz").isEmpty)
    }

    @Test("Search works in Bangla")
    func bangla() {
        let rain = song("মেঘের গান"), other = song("নদীর কথা")
        #expect(LibrarySearch([other, rain]).songs(matching: "গান") == [rain.id])
    }

    @Test("10,000 songs search quickly")
    func speed() {
        let search = LibrarySearch((0..<10_000).map { song("Song \($0)", artist: "Artist \($0 % 400)") })
        let time = ContinuousClock().measure { #expect(search.songs(matching: "artist 12").count == 50) }
        #expect(time < .seconds(2))
    }

    @Test("Numbers sort by value, in Latin and Bangla digits")
    func numbers() {
        #expect(TextKey.sort("Track 2") < TextKey.sort("Track 10"))
        #expect(TextKey.sort("গান ২") < TextKey.sort("গান ১০"))
    }

    @Test("Both ways to store a Bangla letter give one artist")
    func banglaForms() {
        #expect(TextKey.match("\u{9AE}\u{9DF}") == TextKey.match("\u{9AE}\u{9AF}\u{9BC}"))
    }

    @Test("Albums group by album artist, and compilations stay together")
    func albumKeys() {
        func key(_ title: String, owner: String = "", artist: String, compilation: Bool = false) -> String? {
            TextKey.album(title: title, albumArtist: owner, artist: artist, isCompilation: compilation)
        }
        #expect(key("Hits", artist: "A", compilation: true) == key("hits", artist: "B", compilation: true))
        #expect(key("Hits", artist: "A") != key("Hits", artist: "B"))
        #expect(key("Hits", owner: "X", artist: "A") == key("Hits", owner: "x", artist: "B"))
        #expect(key(" ", artist: "A") == nil)
    }

    @Test("Edited tags win, and can clear a value")
    func edits() {
        let tags = TrackTags(title: "A", genre: "Rock", year: 1999)
        let shown = tags.applying(TagEdits(title: "B", genre: "", year: .clear))
        #expect(shown == TrackTags(title: "B"))
        #expect(tags.applying(nil) == tags)
        #expect(tags.applying(TagEdits()) == tags)
    }
}
