import Foundation
import iMusicCore
import Testing
@testable import iMusic

@Suite("Design tokens")
struct DesignTokenTests {
    @Test("Every text and symbol color is clear on every surface it may lie on", arguments: ColorToken.Look.allCases)
    func contrast(look: ColorToken.Look) {
        for rule in ContrastRule.all {
            let contrast = rule.contrast(look)
            #expect(contrast >= rule.need.rawValue, "\(rule.front) on \(rule.back), \(look): \(contrast)")
        }
    }

    @Test("Increase Contrast gives labels and lines more contrast, never less")
    func moreContrast() {
        for token in [ColorToken.labelPrimary, .labelSecondary, .labelTertiary, .accentDefault, .statusError, .statusSuccess, .statusWarning, .separator] {
            #expect(ContrastRule(token, on: .bgPrimary).contrast(.lightHigh) >= ContrastRule(token, on: .bgPrimary).contrast(.light), "\(token)")
            #expect(ContrastRule(token, on: .bgPrimary).contrast(.darkHigh) >= ContrastRule(token, on: .bgPrimary).contrast(.dark), "\(token)")
        }
        #expect(ContrastRule(.separator, on: .bgPrimary).contrast(.lightHigh) >= 3)
        #expect(ContrastRule(.separator, on: .bgPrimary).contrast(.darkHigh) >= 3)
    }

    @Test("Text on a glass bar is clear over a white and over a black cover", arguments: ColorToken.Look.allCases)
    func glass(look: ColorToken.Look) {
        for cover in [RGBA(0x000000), RGBA(0xFFFFFF)] {
            let bar = ColorToken.glassBar.rgba(look).over(cover)
            for text in [ColorToken.labelPrimary, .labelSecondary, .accentDefault] {
                #expect(text.rgba(look).contrast(on: bar) >= 4.5, "\(text) \(look)")
            }
            // The system's own glass may be clearer than ours.
            let clear = ColorToken.glassSurface.rgba(look).over(cover)
            #expect(ColorToken.labelOnGlass.rgba(look).contrast(on: clear) >= 4.5, "\(look)")
        }
    }

    @Test("White text stays clear on the player for every cover color, also on a button")
    func glow() {
        for red in stride(from: 0.0, through: 1, by: 0.2) {
            for green in stride(from: 0.0, through: 1, by: 0.2) {
                for blue in stride(from: 0.0, through: 1, by: 0.2) {
                    let glow = GlowColors(RGBA(red: red, green: green, blue: blue))
                    for back in [glow.top, glow.middle, glow.bottom].map({ RGBA(0xFFFFFF, GlowColors.bloomOpacity).over($0) }) {
                        #expect(RGBA(0xFFFFFF, GlowColors.secondaryOpacity).contrast(on: back) >= 4.5)
                        #expect(RGBA(0xFFFFFF).contrast(on: ColorToken.glassOnArt.rgba(.dark).over(back)) >= 4.5)
                    }
                    // The part of the waveform that has not played is at 40%.
                    #expect(RGBA(0xFFFFFF, 0.4).contrast(on: glow.middle) >= 3)
                }
            }
        }
    }

    @Test("The playing bars are clear on a white cover")
    func playingBars() {
        #expect(RGBA(0xFFFFFF).contrast(on: RGBA(0x07060A, 0.6).over(RGBA(0xFFFFFF))) >= 3)
    }

    @Test("Contrast follows WCAG")
    func formula() {
        #expect(abs(RGBA(0x000000).contrast(on: RGBA(0xFFFFFF)) - 21) < 0.001)
        #expect(abs(RGBA(0x777777).contrast(on: RGBA(0xFFFFFF)) - 4.48) < 0.01)
        #expect(RGBA(0xFFFFFF, 0).contrast(on: RGBA(0x123456)) == 1)
    }
}

@Suite("Scrubber")
struct ScrubberTests {
    @Test("A finger moves the song by the part of the width it crossed, and less when pulled down", arguments: [
        (0.0, 100.0), (60, 75), (120, 62.5), (400, 55),
    ])
    func drag(down: Double, expected: Double) {
        var scrub = Scrub(from: 50)
        scrub.move(x: 100, y: down, width: 400, duration: 200)
        #expect(abs(scrub.seconds - expected) < 0.001)
    }

    @Test("Pulling down in the middle of a drag does not jump")
    func noJump() {
        var scrub = Scrub(from: 0)
        scrub.move(x: 100, y: 0, width: 400, duration: 200)
        scrub.move(x: 100, y: 300, width: 400, duration: 200)
        #expect(scrub.seconds == 50)
    }

    @Test("Seeking stays inside the song")
    func limits() {
        var scrub = Scrub(from: 190)
        scrub.move(x: 300, y: 0, width: 400, duration: 200)
        #expect(scrub.seconds == 200)
        #expect(Scrub.stepped(5, forward: false, duration: 200) == 0)
        #expect(Scrub.stepped(195, forward: true, duration: 200) == 200)
        #expect(Scrub.clamp(.nan, 200) == 0)
    }

    @Test("VoiceOver steps are 15 seconds, and shorter in a short song")
    func steps() {
        #expect(Scrub.stepped(30, forward: true, duration: 240) == 45)
        #expect(Scrub.stepped(30, forward: false, duration: 240) == 15)
        #expect(Scrub.step(duration: 40) == 4)
        #expect(Scrub.step(duration: 3) == 1)
    }

    @Test("Times are shown short and spoken in words")
    func times() {
        #expect(SongTime.shown(98.9) == "1:38")
        #expect(SongTime.shown(0) == "0:00")
        #expect(SongTime.shown(3_725) == "1:02:05")
        #expect(SongTime.shown(nil) == "--:--")
        #expect(SongTime.left(elapsed: 98.4, duration: 259.9) == "\u{2212}2:41")
        #expect(SongTime.left(elapsed: 0, duration: nil) == "--:--")
        #expect(SongTime.spoken(98) == "1 minute, 38 seconds")
    }

    @Test("Bars keep the loudest peak of their part")
    func bars() {
        #expect(Waveform.barCount(width: 354) == 71)       // as in Figma
        #expect(Waveform.bars([0, 0.5, 0.25, 0.1], count: 2) == [1, 0.5])
        #expect(Waveform.bars([0.2], count: 3) == [1, 1, 1])
        #expect(Waveform.bars([0, .nan], count: 2) == [0, 0])
        #expect(Waveform.bars([], count: 5).isEmpty)
        #expect(Waveform.bars([1], count: 0).isEmpty)
    }

    @Test("A title always gives the same placeholder, and another title another one")
    func placeholder() {
        let bars = Waveform.bars(title: "Undertow", count: 41)
        #expect(bars == Waveform.bars(title: "Undertow", count: 41))
        #expect(bars != Waveform.bars(title: "Equator", count: 41))
        #expect(bars.allSatisfy { (0...1).contains($0) })
        #expect(Waveform.bars(title: "", count: 9).count == 9)
    }
}

@Suite("What VoiceOver says and what rows show")
struct ComponentTextTests {
    @Test("A row says the song, the format and its state")
    func row() {
        var song = SongRowContent(title: "Undertow", artist: "Nora Vale", badge: .hiRes)
        #expect(SpokenText.song(song) == "Undertow, Nora Vale, Hi-Res")
        #expect(SpokenText.state(song) == "")
        song.playback = .paused
        song.isFavorite = true
        #expect(SpokenText.state(song) == "Paused, Favorite")
        song.artist = ""
        song.badge = .compressed(.other)
        #expect(SpokenText.song(song) == "Undertow")
    }

    @Test("Every reason why a song can't play is explained", arguments: Availability.allCases)
    func problems(availability: Availability) {
        #expect((availability.problem == nil) == (availability == .ready))
    }

    @Test("A playlist cover uses four different covers, or one")
    func mosaic() {
        #expect(PlaylistTiles.keys(["a", "a", "b", "c", "a", "d", "e"]) == ["a", "b", "c", "d"])
        #expect(PlaylistTiles.keys(["a", "b", "c", "a"]) == ["a"])
        #expect(PlaylistTiles.keys([]).isEmpty)
    }

    @Test("A cover is remembered by its color, not by its gray")
    func coverColor() throws {
        let gray: [UInt8] = [200, 200, 200, 255], red: [UInt8] = [220, 20, 20, 255]
        let color = try #require(CoverColor.main(pixels: gray + gray + gray + red))
        #expect(color.red > color.green * 3)
        #expect(CoverColor.main(pixels: []) == nil)
    }
}
