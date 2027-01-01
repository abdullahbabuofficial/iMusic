import Foundation

/// Makes a fixed number of peaks from a stream of any length, without knowing the length first.
/// Memory stays the same for a ringtone and for a ten-hour mix.
public struct WaveformPeaks: Sendable {
    /// More bars than any screen draws.
    public static let standardCount = 400

    private let count: Int
    private let capacity: Int
    /// One value for every `framesPerBin` frames. When full, neighbours are merged.
    private var bins: [Float] = []
    private var framesPerBin = 16
    private var open: Float = 0
    private var openFrames = 0

    public init(count: Int = Self.standardCount) {
        self.count = max(count, 1)
        capacity = self.count * 8 // at least four bins for each peak, so merging is not visible
        bins.reserveCapacity(capacity)
    }

    /// - Parameter samples: interleaved. An incomplete frame at the end is ignored.
    public mutating func add(_ samples: UnsafeBufferPointer<Float>, channels: Int) {
        guard channels > 0 else { return }
        let end = samples.count / channels * channels
        var position = 0
        while position < end {
            let frames = min((end - position) / channels, framesPerBin - openFrames)
            let next = position + frames * channels
            while position < next {
                // `max` also keeps a NaN from a damaged file out.
                open = max(open, abs(samples[position]))
                position += 1
            }
            openFrames += frames
            if openFrames == framesPerBin { closeBin() }
        }
    }

    /// 0 to 1, with the loudest at 1. All 0 for silence. Empty when there was no sound at all.
    public func finish() -> [Float] {
        let all = openFrames > 0 ? bins + [open.isFinite ? open : 0] : bins
        guard let top = all.max() else { return [] }
        guard top > 0 else { return Array(repeating: 0, count: count) }
        return (0..<count).map { index in
            let first = index * all.count / count
            let last = max((index + 1) * all.count / count, first + 1)
            return (all[first..<last].max() ?? 0) / top
        }
    }

    private mutating func closeBin() {
        bins.append(open.isFinite ? open : 0)
        open = 0
        openFrames = 0
        guard bins.count == capacity else { return }
        bins = stride(from: 0, to: capacity, by: 2).map { max(bins[$0], bins[$0 + 1]) }
        framesPerBin *= 2
    }
}
