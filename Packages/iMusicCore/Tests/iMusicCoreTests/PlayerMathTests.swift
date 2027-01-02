import Foundation
import iMusicCore
import Testing

@Suite("Mixing")
struct PlayerMixingTests {
    @Test("Two different songs keep an even loudness in the overlap")
    func evenPower() {
        var random = SystemRandomNumberGenerator()
        func noise() -> StereoBlock {
            let samples = (0..<88_200).map { _ in Float.random(in: -0.3...0.3, using: &random) }
            return StereoBlock(left: samples, right: samples)
        }
        func level(_ samples: ArraySlice<Float>) -> Float { 10 * log10(samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)) }
        let first = noise(), mixed = Crossfade.mix(first, into: noise())
        let wanted = level(first.left[...])
        for start in stride(from: 0, to: 88_200, by: 8_820) {
            #expect(abs(level(mixed.left[start..<(start + 8_820)]) - wanted) < 0.5)
        }
    }

    /// 132,300 is a whole number of parts, 144,000 (3 seconds at 48 kHz) and 44,103 are not.
    @Test("Two loud songs are held under -1 dBFS without a jump, and both ends keep their level", arguments: [44_100, 132_300, 144_000, 44_103])
    func limiter(count: Int) {
        let loud = StereoBlock(left: Array(repeating: 0.99, count: count), right: Array(repeating: -0.99, count: count))
        let mixed = Crossfade.mix(loud, into: loud)
        #expect(mixed.left.allSatisfy { abs($0) <= 1 })
        #expect(mixed.left[2_205..<(count - 2_205)].allSatisfy { $0 <= Crossfade.ceiling + 0.0001 })
        #expect(abs(mixed.left[0] - 0.99) < 0.001 && abs(mixed.left[count - 1] - 0.99) < 0.001)
        let largest = zip(mixed.left, mixed.left.dropFirst()).map { abs($0 - $1) }.max() ?? 0
        #expect(largest < 0.001)
    }

    @Test("Songs of one album that follow each other belong together")
    func albumOrder() {
        let album = UUID()
        func place(_ disc: Int?, _ track: Int?, on other: UUID? = nil) -> AlbumPlace { AlbumPlace(album: other ?? album, disc: disc, track: track) }
        #expect(place(nil, 1).isFollowed(by: place(nil, 2)))
        #expect(place(1, 9).isFollowed(by: place(2, 1)))
        #expect(place(nil, 4).isFollowed(by: place(1, 5)))
        #expect(place(nil, nil).isFollowed(by: place(nil, nil)), "without numbers, rather no crossfade")
        #expect(!place(1, 1).isFollowed(by: place(1, 3)))
        #expect(!place(1, 2).isFollowed(by: place(1, 1)))
        #expect(!place(1, 1).isFollowed(by: place(1, 2, on: UUID())))
    }
}

@Suite("Seeking")
struct ScrubTests {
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
}
