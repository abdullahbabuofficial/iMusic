import Foundation

/// Turns the saved peaks of a song into the bars of the scrubber.
enum Waveform {
    static let barWidth = 3.0
    static let step = 5.0

    static func barCount(width: Double) -> Int { max(0, Int((width + step - barWidth) / step)) }

    /// - Returns: `count` heights from 0 to 1. Each bar is the loudest peak in its part of the song,
    ///   and the loudest bar is always 1, so a quiet song still shows its shape.
    static func bars(_ peaks: [Float], count: Int) -> [Double] {
        guard count > 0, !peaks.isEmpty else { return [] }
        let clean = peaks.map { $0.isFinite ? Double(abs($0)) : 0 }
        let bars = (0..<count).map { bar in
            let start = min(bar * clean.count / count, clean.count - 1)
            let end = max(start + 1, min((bar + 1) * clean.count / count, clean.count))
            return clean[start..<end].max() ?? 0
        }
        guard let loudest = bars.max(), loudest > 0 else { return bars }
        return bars.map { $0 / loudest }
    }

    /// Bars for a cover that does not exist, always the same for the same title.
    static func bars(title: String, count: Int) -> [Double] {
        var state = title.utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        return (0..<count).map { bar in
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            let random = Double(state % 1_000) / 1_000
            // Lower at both ends, as in Figma.
            let middle = sin(Double.pi * (Double(bar) + 0.5) / Double(count))
            return 0.12 + 0.88 * random * (0.35 + 0.65 * middle)
        }
    }
}
