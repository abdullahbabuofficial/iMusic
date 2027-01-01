import Foundation

/// How loud a measured song is.
public struct SongLevel: Hashable, Sendable {
    /// LUFS. Nil when it was measured and is silent or very short.
    public var loudness: Double?
    /// dBTP. Nil for silence.
    public var truePeak: Double?

    public init(loudness: Double?, truePeak: Double?) {
        self.loudness = loudness
        self.truePeak = truePeak
    }
}

/// Match Song Volume: how much to raise or lower a song, in dB.
public enum VolumeMatch {
    /// LUFS, from AES TD1008.
    public static let songTarget = -16.0
    /// LUFS, for the loudest song of an album.
    public static let albumTarget = -14.0
    /// dBTP. No song may be raised above this.
    public static let ceiling = -1.0
    public static let maximumBoost = 6.0

    /// For a song on its own. A song that is not measured yet plays at its own level.
    public static func gain(for song: SongLevel?) -> Double {
        guard let song, let loudness = song.loudness else { return 0 }
        return limited(songTarget - loudness, truePeak: song.truePeak)
    }

    /// One gain for songs of one album played in order, so the level never jumps at a join.
    /// While a song is not measured the album plays at its own level. Leave out songs that cannot play.
    public static func albumGain(for songs: [SongLevel?]) -> Double {
        let measured = songs.compactMap(\.self)
        guard measured.count == songs.count, let loudest = measured.compactMap(\.loudness).max() else { return 0 }
        return limited(albumTarget - loudest, truePeak: measured.compactMap(\.truePeak).max())
    }

    /// What to multiply the samples by.
    public static func factor(decibels: Double) -> Float { Float(pow(10, decibels / 20)) }

    private static func limited(_ gain: Double, truePeak: Double?) -> Double {
        let result = min(gain, maximumBoost, ceiling - (truePeak ?? -.infinity))
        return result.isFinite ? result : 0
    }
}
