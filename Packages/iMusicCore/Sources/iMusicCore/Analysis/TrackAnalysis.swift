import Foundation

/// What one decode of a song found. Saved as one small file for each song, outside the database.
/// It can always be made again, so a file that cannot be read counts as "not measured".
public struct TrackAnalysis: Hashable, Codable, Sendable {
    /// Raise this when a measurement changes. Older files are then made again.
    public static let currentVersion = 1

    public private(set) var version = Self.currentVersion
    /// The file that was measured. Nil for a Music app song.
    public var source: FileStamp?
    /// Loudest = 255.
    public private(set) var peakBytes: Data
    /// LUFS. Nil when the song is silent or very short.
    public var loudness: Double?
    /// dBTP. Nil when the song is silent.
    public var truePeak: Double?
    /// Hz.
    public var sampleRate: Double
    /// Samples per channel that the system decoder returned, before `trim`.
    public var decodedFrames: Int64
    public var trim: ExtraTrim

    public init(source: FileStamp?, peaks: [Float], level: SongLevel, sampleRate: Double,
                decodedFrames: Int64, trim: ExtraTrim) {
        self.source = source
        peakBytes = Data(peaks.map { UInt8((min(max($0, 0), 1) * 255).rounded()) })
        loudness = level.loudness
        truePeak = level.truePeak
        self.sampleRate = sampleRate
        self.decodedFrames = decodedFrames
        self.trim = trim
    }

    /// 0 to 1, always `WaveformPeaks.standardCount` of them.
    public var peaks: [Float] { peakBytes.map { Float($0) / 255 } }
    public var level: SongLevel { SongLevel(loudness: loudness, truePeak: truePeak) }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes // the peaks are base64
        return try encoder.encode(self)
    }

    /// Nil for a damaged file, and for one written by another version of the app.
    public init?(data: Data) {
        guard let stored = try? JSONDecoder().decode(Self.self, from: data),
              stored.version == Self.currentVersion,
              stored.sampleRate > 0, stored.decodedFrames >= 0, stored.trim.start >= 0, stored.trim.end >= 0,
              Int64(stored.trim.start) + Int64(stored.trim.end) <= stored.decodedFrames else { return nil }
        self = stored
    }
}

/// Tells whether a file changed since it was measured.
public struct FileStamp: Hashable, Codable, Sendable {
    public var size: Int64
    /// Whole seconds, because some file systems keep no more.
    public var modified: Int64

    public init(size: Int64, modifiedAt: Date) {
        self.size = size
        modified = Int64(modifiedAt.timeIntervalSince1970.rounded(.down))
    }
}
