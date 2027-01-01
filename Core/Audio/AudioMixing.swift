import Foundation

// Arithmetic on samples. No audio API, so it can be tested anywhere.

/// Left and right samples of the same length.
struct StereoBlock: Equatable, Sendable {
    var left: [Float] = []
    var right: [Float] = []

    var count: Int { left.count }
    var isEmpty: Bool { left.isEmpty }

    subscript(range: Range<Int>) -> StereoBlock {
        StereoBlock(left: Array(left[range]), right: Array(right[range]))
    }

    mutating func append(_ other: StereoBlock) {
        left += other.left
        right += other.right
    }

    mutating func multiply(by gain: Float) {
        guard gain != 1 else { return }
        for index in left.indices {
            left[index] *= gain
            right[index] *= gain
        }
    }
}

/// Where a song sits on its album.
struct AlbumPlace: Equatable, Sendable {
    var album: UUID
    var disc: Int?
    var track: Int?

    /// True when the two songs belong together, so a crossfade would cut into a live album or a mix.
    /// Without track numbers, two songs of one album count as joined.
    func isFollowed(by next: AlbumPlace) -> Bool {
        guard album == next.album else { return false }
        guard let track, let nextTrack = next.track else { return true }
        let disc = disc ?? 1, nextDisc = next.disc ?? 1
        return nextDisc == disc ? nextTrack == track + 1 : nextDisc == disc + 1 && nextTrack == 1
    }
}

enum Crossfade {
    /// -1 dBFS.
    static let ceiling: Float = 0.891

    /// Seconds of overlap. Never more than a third of the shorter song.
    static func length(setting: Double, songs: Double, _ next: Double) -> Double {
        max(0, min(setting, songs / 3, next / 3))
    }

    /// Equal power: the loudness stays even in the middle. A short `incoming` is filled with silence.
    static func mix(_ outgoing: StereoBlock, into incoming: StereoBlock) -> StereoBlock {
        let count = outgoing.count
        var mixed = outgoing
        for index in 0..<count {
            let angle = (Float(index) + 0.5) / Float(count) * (.pi / 2)
            let down = cos(angle), up = sin(angle)
            let left = index < incoming.count ? incoming.left[index] : 0
            let right = index < incoming.count ? incoming.right[index] : 0
            mixed.left[index] = outgoing.left[index] * down + left * up
            mixed.right[index] = outgoing.right[index] * down + right * up
        }
        limit(&mixed)
        return mixed
    }

    /// Lowers only the loud places. It looks ahead and moves the level slowly, so nothing is clipped.
    /// Both ends keep their level, because the sound around them is not changed.
    static func limit(_ block: inout StereoBlock, step: Int = 441, slope: Float = 0.02) {
        let parts = (block.count + step - 1) / step
        guard parts > 1 else { return }
        var level = [Float](repeating: 1, count: parts + 1) // at the borders of the parts
        for part in 0..<parts {
            var peak: Float = 0
            for index in (part * step)..<min((part + 1) * step, block.count) {
                peak = max(peak, abs(block.left[index]), abs(block.right[index]))
            }
            guard peak > ceiling else { continue }
            level[part] = min(level[part], ceiling / peak)
            level[part + 1] = min(level[part + 1], ceiling / peak)
        }
        guard level.contains(where: { $0 < 1 }) else { return }
        for border in 1...parts { level[border] = min(level[border], level[border - 1] + slope) }
        for border in stride(from: parts - 1, through: 0, by: -1) { level[border] = min(level[border], level[border + 1] + slope) }
        level[0] = 1
        level[parts] = 1
        for index in 0..<block.count {
            let part = index / step
            let share = Float(index - part * step) / Float(step)
            let gain = level[part] + (level[part + 1] - level[part]) * share
            block.left[index] *= gain
            block.right[index] *= gain
        }
    }
}

/// Match Song Volume. Levels are in LUFS, peaks in dBTP.
enum VolumeMatch {
    static let songTarget = -16.0
    /// For the loudest song of an album. All its songs share one gain, so the album keeps its shape.
    static let albumTarget = -14.0
    static let mostBoost = 6.0

    struct Level: Equatable, Sendable {
        var loudness: Double
        var truePeak: Double?
    }

    /// 1 for a song that was not measured yet.
    static func gain(song: Level?, album: [Level]) -> Float {
        guard let song else { return 1 }
        if album.count > 1, let loudest = album.map(\.loudness).max() {
            let peaks = album.compactMap(\.truePeak)
            return gain(from: loudest, to: albumTarget, peak: peaks.count == album.count ? peaks.max() : nil)
        }
        return gain(from: song.loudness, to: songTarget, peak: song.truePeak)
    }

    /// A quiet song is raised only as far as its peak allows. Without a known peak it is never raised.
    private static func gain(from loudness: Double, to target: Double, peak: Double?) -> Float {
        let room = peak.map { min(-1 - $0, mostBoost) } ?? 0
        return Float(pow(10, min(target - loudness, room) / 20))
    }
}
