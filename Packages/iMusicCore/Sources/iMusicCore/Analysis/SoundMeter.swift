import Foundation

/// Everything that is measured while a song is decoded once.
public struct SoundMeter: Sendable {
    private let channels: Int
    private var waveform: WaveformPeaks
    private var loudness: LoudnessMeter
    private var truePeak: TruePeakMeter
    /// Samples per channel so far.
    public private(set) var frames: Int64 = 0

    public init?(sampleRate: Double, channels: Int, peakCount: Int = WaveformPeaks.standardCount) {
        guard let loudness = LoudnessMeter(sampleRate: sampleRate, channels: channels),
              let truePeak = TruePeakMeter(sampleRate: sampleRate, channels: channels) else { return nil }
        self.channels = channels
        self.loudness = loudness
        self.truePeak = truePeak
        waveform = WaveformPeaks(count: peakCount)
    }

    /// - Parameter samples: interleaved, full scale is 1.
    public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        frames += Int64(samples.count / channels)
        waveform.add(samples, channels: channels)
        loudness.add(samples)
        truePeak.add(samples)
    }

    public mutating func add(_ samples: [Float]) { samples.withUnsafeBufferPointer { add($0) } }

    public var peaks: [Float] { waveform.finish() }
    public var level: SongLevel { SongLevel(loudness: loudness.integrated(), truePeak: truePeak.decibels()) }
}
