import Foundation
import Testing

/// Sound made by a formula, so every machine measures the same samples.
struct TestSignal: Sendable, CustomTestStringConvertible {
    var name: String
    var sampleRate: Double
    var channels: Int
    var seconds: Double
    /// Time in seconds, channel, noise from -1 to 1.
    var value: @Sendable (Double, Int, Double) -> Double

    var testDescription: String { name }
    var frames: Int { Int(sampleRate * seconds) }

    /// Interleaved.
    func samples() -> [Float] {
        var random = SeededRandom(7), result: [Float] = []
        var smooth = Array(repeating: 0.0, count: channels)
        result.reserveCapacity(frames * channels)
        for frame in 0..<frames {
            for channel in 0..<channels {
                // Softer at the top, like music.
                let noise = Double(random.next() >> 11) / Double(1 << 52) - 1
                smooth[channel] += 0.3 * (noise - smooth[channel])
                result.append(Float(value(Double(frame) / sampleRate, channel, smooth[channel])))
            }
        }
        return result
    }

    static func tone(_ hertz: Double, _ decibels: Double, at time: Double) -> Double {
        pow(10, decibels / 20) * sin(2 * .pi * hertz * time)
    }

    static let measured: [TestSignal] = [
        TestSignal(name: "noise, mono, 44.1 kHz", sampleRate: 44_100, channels: 1, seconds: 3) { _, _, noise in noise * 0.8 },
        TestSignal(name: "quiet then loud, stereo, 48 kHz", sampleRate: 48_000, channels: 2, seconds: 4) { time, _, noise in
            noise * (time < 2 ? 0.03 : 0.9)
        },
        TestSignal(name: "two tones, stereo, 96 kHz", sampleRate: 96_000, channels: 2, seconds: 2) { time, channel, _ in
            channel == 0 ? tone(60, -3, at: time) : tone(9_000, -9, at: time)
        },
        TestSignal(name: "fading noise, mono, 22.05 kHz", sampleRate: 22_050, channels: 1, seconds: 5) { time, _, noise in
            noise * exp(-time)
        },
        TestSignal(name: "bass and noise, stereo, 11.025 kHz", sampleRate: 11_025, channels: 2, seconds: 5) { time, _, noise in
            tone(50, -6, at: time) + noise * 0.3
        },
        TestSignal(name: "noise, stereo, 192 kHz", sampleRate: 192_000, channels: 2, seconds: 1.5) { _, _, noise in noise * 0.5 },
    ]
}
