import Foundation

// Arithmetic on samples. No audio API, so it can be tested anywhere.

/// Left and right samples of the same length.
public struct StereoBlock: Equatable, Sendable {
    public var left: [Float] = []
    public var right: [Float] = []

    public init(left: [Float] = [], right: [Float] = []) {
        self.left = left
        self.right = right
    }

    public var count: Int { left.count }
    public var isEmpty: Bool { left.isEmpty }

    public subscript(range: Range<Int>) -> StereoBlock {
        StereoBlock(left: Array(left[range]), right: Array(right[range]))
    }

    public mutating func append(_ other: StereoBlock) {
        left += other.left
        right += other.right
    }

    public mutating func multiply(by gain: Float) {
        guard gain != 1 else { return }
        for index in left.indices {
            left[index] *= gain
            right[index] *= gain
        }
    }
}

/// Where a song sits on its album.
public struct AlbumPlace: Equatable, Sendable {
    public var album: UUID
    public var disc: Int?
    public var track: Int?

    public init(album: UUID, disc: Int?, track: Int?) {
        self.album = album
        self.disc = disc
        self.track = track
    }

    /// True when the two songs belong together, so a crossfade would cut into a live album or a mix.
    /// Without track numbers, two songs of one album count as joined.
    public func isFollowed(by next: AlbumPlace) -> Bool {
        guard album == next.album else { return false }
        guard let track, let nextTrack = next.track else { return true }
        let disc = disc ?? 1, nextDisc = next.disc ?? 1
        return nextDisc == disc ? nextTrack == track + 1 : nextDisc == disc + 1 && nextTrack == 1
    }
}

public enum Crossfade {
    /// -1 dBFS.
    public static let ceiling: Float = 0.891

    /// Seconds of overlap. Never more than a third of the shorter song.
    public static func length(setting: Double, songs: Double, _ next: Double) -> Double {
        max(0, min(setting, songs / 3, next / 3))
    }

    /// Equal power: the loudness stays even in the middle. A short `incoming` is filled with silence.
    public static func mix(_ outgoing: StereoBlock, into incoming: StereoBlock) -> StereoBlock {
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
    /// - Parameter step: the longest part. All parts are equally long, so the last one has time to come back too.
    public static func limit(_ block: inout StereoBlock, step: Int = 441, slope: Float = 0.02) {
        let count = block.count, parts = (count + step - 1) / step
        guard parts > 1 else { return }
        func border(_ part: Int) -> Int { part * count / parts }
        var level = [Float](repeating: 1, count: parts + 1) // at the borders of the parts
        for part in 0..<parts {
            var peak: Float = 0
            for index in border(part)..<border(part + 1) { peak = max(peak, abs(block.left[index]), abs(block.right[index])) }
            guard peak > ceiling else { continue }
            level[part] = min(level[part], ceiling / peak)
            level[part + 1] = min(level[part + 1], ceiling / peak)
        }
        guard level.contains(where: { $0 < 1 }) else { return }
        for place in 1...parts { level[place] = min(level[place], level[place - 1] + slope) }
        for place in stride(from: parts - 1, through: 0, by: -1) { level[place] = min(level[place], level[place + 1] + slope) }
        level[0] = 1
        level[parts] = 1
        for part in 0..<parts {
            let start = border(part), length = Float(border(part + 1) - start)
            for index in start..<border(part + 1) {
                let gain = level[part] + (level[part + 1] - level[part]) * Float(index - start) / length
                block.left[index] *= gain
                block.right[index] *= gain
            }
        }
    }
}
