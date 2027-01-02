import Foundation

/// Integrated loudness of a whole song, by ITU-R BS.1770-4, for mono and stereo at any sample rate.
public struct LoudnessMeter: Sendable {
    private let channels: Int
    private let framesPerStep: Int
    private var filters: [KWeighting]
    /// Energy of each step of 100 ms. A measured block is four steps, so blocks overlap by 75%.
    private var steps: [Double] = []
    private var energy = 0.0
    private var frames = 0

    /// Nil when the numbers make no sense.
    public init?(sampleRate: Double, channels: Int) {
        guard (4_000...1_000_000).contains(sampleRate), (1...2).contains(channels) else { return nil }
        self.channels = channels
        framesPerStep = Int((sampleRate / 10).rounded())
        filters = Array(repeating: KWeighting(sampleRate: sampleRate), count: channels)
    }

    /// - Parameter samples: interleaved. An incomplete frame at the end is ignored.
    public mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        let total = samples.count / channels
        var done = 0
        while done < total {
            let part = min(total - done, framesPerStep - frames)
            for channel in 0..<channels {
                energy += filters[channel].energy(of: samples, from: done * channels + channel, step: channels, count: part)
            }
            done += part
            frames += part
            if frames == framesPerStep {
                steps.append(energy / Double(framesPerStep))
                energy = 0
                frames = 0
            }
        }
    }

    /// LUFS. Nil for silence, and for sound shorter than one block of 400 ms.
    public func integrated() -> Double? {
        guard steps.count >= 4 else { return nil }
        let blocks = (0...(steps.count - 4)).map { steps[$0..<($0 + 4)].reduce(0, +) / 4 }
        guard let ungated = Self.mean(of: blocks, above: Self.power(-70)),
              let gated = Self.mean(of: blocks, above: max(ungated / 10, Self.power(-70))) else { return nil }
        return -0.691 + 10 * log10(gated)
    }

    private static func power(_ loudness: Double) -> Double { pow(10, (loudness + 0.691) / 10) }

    private static func mean(of blocks: [Double], above gate: Double) -> Double? {
        var sum = 0.0, count = 0
        for block in blocks where block > gate {
            sum += block
            count += 1
        }
        return count > 0 ? sum / Double(count) : nil
    }
}

/// The two filters of BS.1770: a shelf for the effect of the head, then a high-pass.
/// The standard lists numbers for 48 kHz only. These are the analog filters behind them,
/// converted for the real rate.
private struct KWeighting: Sendable {
    private var shelf, highPass: Biquad

    init(sampleRate: Double) {
        var k = tan(.pi * 1_681.974450955533 / sampleRate), q = 0.7071752369554196
        let high = pow(10, 3.999843853973347 / 20), band = pow(high, 0.4996667741545416)
        var a0 = 1 + k / q + k * k
        shelf = Biquad(b0: (high + band * k / q + k * k) / a0, b1: 2 * (k * k - high) / a0,
                       b2: (high - band * k / q + k * k) / a0,
                       a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
        k = tan(.pi * 38.13547087602444 / sampleRate)
        q = 0.5003270373238773
        a0 = 1 + k / q + k * k
        highPass = Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
    }

    mutating func energy(of samples: UnsafeBufferPointer<Float>, from start: Int, step: Int, count: Int) -> Double {
        var first = shelf, second = highPass, sum = 0.0, position = start
        for _ in 0..<count {
            let sample = Double(samples[position])
            // One bad sample would stay in the filter for the rest of the song.
            let filtered = second.next(first.next(sample.isFinite ? sample : 0))
            sum += filtered * filtered
            position += step
        }
        shelf = first
        highPass = second
        return sum
    }
}

private struct Biquad: Sendable {
    let b0, b1, b2, a1, a2: Double
    private var z1 = 0.0, z2 = 0.0

    init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    mutating func next(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}
