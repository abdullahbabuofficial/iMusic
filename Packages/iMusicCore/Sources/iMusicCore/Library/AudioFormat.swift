import Foundation

public enum TrackCodec: String, Codable, Sendable, CaseIterable {
    case flac, alac, wav, aiff, aac, mp3, other

    public var isLossless: Bool {
        switch self {
        case .flac, .alac, .wav, .aiff: true
        case .aac, .mp3, .other: false
        }
    }
}

public enum FormatBadge: Equatable, Hashable, Sendable {
    /// Lossless above 48 kHz.
    case hiRes
    case lossless
    /// A compressed format, shown by name.
    case compressed(TrackCodec)
}

public struct AudioFormat: Hashable, Codable, Sendable {
    public var codec: TrackCodec
    /// Hz.
    public var sampleRate: Double
    /// Known for lossless files only.
    public var bitDepth: Int?
    /// Bits per second.
    public var bitRate: Int?

    public init(codec: TrackCodec, sampleRate: Double, bitDepth: Int? = nil, bitRate: Int? = nil) {
        self.codec = codec
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.bitRate = bitRate
    }

    public var badge: FormatBadge {
        guard codec.isLossless else { return .compressed(codec) }
        return sampleRate > 48_000 ? .hiRes : .lossless
    }

    /// Orders two copies of a song from worse to better.
    public static func isWorse(_ a: AudioFormat, than b: AudioFormat) -> Bool {
        a.quality.lexicographicallyPrecedes(b.quality)
    }

    private var quality: [Double] {
        [codec.isLossless ? 1 : 0, sampleRate, Double(bitDepth ?? 0), Double(bitRate ?? 0)]
    }
}
