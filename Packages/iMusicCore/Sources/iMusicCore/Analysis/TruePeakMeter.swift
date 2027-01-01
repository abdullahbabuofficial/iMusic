import Foundation

/// The highest level between the samples, which is what a converter really plays (BS.1770-4, annex 2).
/// Sound is measured at four times its rate, or twice from 96 kHz, or as it is from 192 kHz.
public struct TruePeakMeter: Sendable {
    /// Within 0.1 dB of an ideal filter on music. The standard's own example has 12 and misses more.
    private static let taps = 24
    private let channels: Int
    /// One filter for each point between two samples. The samples themselves need none.
    private let phases: [[Float]]
    /// The most any filter can raise a level.
    private let gain: Float
    /// The last `taps` samples of each channel, then the ones being measured.
    private var line: [[Float]]
    private var peak: Float = 0

    public init?(sampleRate: Double, channels: Int) {
        guard sampleRate > 0, (1...2).contains(channels) else { return nil }
        self.channels = channels
        let factor = sampleRate < 96_000 ? 4 : sampleRate < 192_000 ? 2 : 1
        phases = (1..<factor).map { Self.filter(at: Double($0) / Double(factor)) }
        gain = phases.map { $0.reduce(0) { $0 + abs($1) } }.max() ?? 1
        line = Array(repeating: Array(repeating: 0, count: Self.taps), count: channels)
    }

    /// - Parameter samples: interleaved. An incomplete frame at the end is ignored.
    public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        let total = samples.count / channels
        for start in stride(from: 0, to: total, by: 64) {
            for channel in 0..<channels {
                measure(samples, channel: channel, frames: start..<min(start + 64, total))
            }
        }
    }

    /// dBTP. Nil for silence.
    public func decibels() -> Double? {
        var end = self
        // Half a filter of silence, so the last samples are measured too.
        let tail = [Float](repeating: 0, count: Self.taps / 2 * channels)
        tail.withUnsafeBufferPointer { end.add($0) }
        return end.peak > 0 ? 20 * log10(Double(end.peak)) : nil
    }

    private mutating func measure(_ samples: UnsafeBufferPointer<Float>, channel: Int, frames: Range<Int>) {
        var highest: Float = 0
        for sample in line[channel] { highest = max(highest, abs(sample)) }
        for frame in frames {
            let raw = samples[frame * channels + channel], sample = raw.isFinite ? raw : 0
            highest = max(highest, abs(sample))
            line[channel].append(sample)
        }
        peak = max(peak, highest)
        // Most parts of a song are too quiet to pass the peak so far. This check saves the filters.
        if !phases.isEmpty, highest * gain > peak {
            peak = max(peak, Self.highest(in: line[channel], phases: phases, count: frames.count))
        }
        line[channel].removeFirst(frames.count)
    }

    private static func highest(in line: [Float], phases: [[Float]], count: Int) -> Float {
        var result: Float = 0
        line.withUnsafeBufferPointer { line in
            for phase in phases {
                phase.withUnsafeBufferPointer { phase in
                    for start in 1...count {
                        var sum: Float = 0
                        for tap in 0..<taps { sum += line[start + tap] * phase[tap] }
                        result = max(result, abs(sum))
                    }
                }
            }
        }
        return result
    }

    /// A windowed sinc that gives the value at `offset` (0 to 1) after the middle sample.
    private static func filter(at offset: Double) -> [Float] {
        let middle = Double(taps) / 2
        let values = (0..<taps).map { tap -> Double in
            let x = Double(tap) - (middle - 1) - offset
            let window = 0.5 * (1 + cos(.pi * x / middle))
            return x == 0 ? 1 : sin(.pi * x) / (.pi * x) * window
        }
        let sum = values.reduce(0, +) // a steady level must stay the same
        return values.map { Float($0 / sum) }
    }
}
