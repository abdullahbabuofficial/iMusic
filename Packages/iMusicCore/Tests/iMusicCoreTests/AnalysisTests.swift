import Foundation
import Testing
@testable import iMusicCore

@Suite("Waveform, loudness and peaks")
struct AnalysisTests {
    private func meter(_ samples: [Float], rate: Double, channels: Int = 1, block: Int = .max) throws -> SoundMeter {
        var meter = try #require(SoundMeter(sampleRate: rate, channels: channels))
        var rest = samples[...]
        while !rest.isEmpty {
            meter.add(Array(rest.prefix(block)))
            rest = rest.dropFirst(block)
        }
        return meter
    }
    private func loudness(_ signal: TestSignal) throws -> Double {
        try #require(meter(signal.samples(), rate: signal.sampleRate, channels: signal.channels).level.loudness)
    }

    // MARK: Loudness

    /// From: ffmpeg -f f32le -ar RATE -ac CHANNELS -i samples.raw
    ///       -af ebur128=metadata=1:peak=true,ametadata=print:key=lavfi.r128.I -f null -
    @Test("Loudness and true peak agree with ffmpeg 6.1", arguments: zip(TestSignal.measured, [
        (-12.108, -3.5), (-8.301, -2.3), (-6.122, -3.0), (-18.877, -3.3), (-9.953, -2.7), (-12.297, -7.6),
    ]))
    func ffmpeg(signal: TestSignal, expected: (loudness: Double, truePeak: Double)) throws {
        let level = try meter(signal.samples(), rate: signal.sampleRate, channels: signal.channels).level
        #expect(abs(try #require(level.loudness) - expected.loudness) < 0.05)
        #expect(abs(try #require(level.truePeak) - expected.truePeak) < 0.15)
    }

    @Test("The test signals of EBU Tech 3341", arguments: [
        ([(-23.0, 5.0)], -23.0), ([(-33, 5)], -33),
        ([(-36, 2), (-23, 12), (-36, 2)], -23),                       // the relative gate
        ([(-72, 2), (-36, 2), (-23, 12), (-36, 2), (-72, 2)], -23),   // and the absolute gate
        ([(-26, 4), (-20, 4.02), (-26, 4)], -23),
    ] as [([(level: Double, seconds: Double)], Double)])
    func ebu(parts: [(level: Double, seconds: Double)], expected: Double) throws {
        var samples: [Float] = []
        for part in parts {
            for frame in 0..<Int(part.seconds * 8_000) {
                let value = Float(TestSignal.tone(1_000, part.level, at: Double(frame) / 8_000))
                samples += [value, value]
            }
        }
        let level = try meter(samples, rate: 8_000, channels: 2).level
        #expect(abs(try #require(level.loudness) - expected) <= 0.1)
    }

    @Test("The sample rate does not change the result", arguments: [8_000.0, 11_025, 32_000, 44_100, 88_200, 192_000])
    func rates(rate: Double) throws {
        let signal = TestSignal(name: "", sampleRate: rate, channels: 1, seconds: 1) { time, _, _ in
            TestSignal.tone(997, -20, at: time)
        }
        #expect(abs(try loudness(signal) + 23.01) < 0.05)
    }

    @Test("Silence and very short sounds have no loudness")
    func nothing() throws {
        let silence = try meter(Array(repeating: 0, count: 88_200), rate: 44_100)
        #expect(silence.level == SongLevel(loudness: nil, truePeak: nil))
        #expect(silence.peaks == Array(repeating: 0, count: WaveformPeaks.standardCount))
        let click = try meter(Array(repeating: 0.5, count: 4_000), rate: 44_100)
        #expect(click.level.loudness == nil && click.level.truePeak != nil)
        let empty = try meter([], rate: 44_100)
        #expect(empty.level == SongLevel(loudness: nil, truePeak: nil) && empty.peaks.isEmpty && empty.frames == 0)
    }

    @Test("Impossible formats are refused", arguments: [
        (0.0, 2), (-44_100, 2), (.nan, 2), (.infinity, 2), (44_100, 0), (44_100, 3), (44_100, -1),
    ] as [(Double, Int)])
    func formats(rate: Double, channels: Int) { #expect(SoundMeter(sampleRate: rate, channels: channels) == nil) }

    @Test("Bad samples do not spoil the rest of the song")
    func badSamples() throws {
        var samples = TestSignal.measured[0].samples()
        let clean = try meter(samples, rate: 44_100).level
        for (index, bad) in [Float.nan, .infinity, -.infinity].enumerated() { samples[30_000 + index] = bad }
        let result = try meter(samples, rate: 44_100)
        #expect(abs(try #require(result.level.loudness) - (try #require(clean.loudness))) < 0.05)
        #expect(result.level.truePeak?.isFinite == true)
        #expect(result.peaks.allSatisfy { (0...1).contains($0) })
    }

    @Test("The size of the blocks does not matter", arguments: [2, 14, 1_000, 8_192])
    func blocks(size: Int) throws {
        let signal = TestSignal(name: "", sampleRate: 22_050, channels: 2, seconds: 1) { _, _, noise in noise }
        let whole = try meter(signal.samples(), rate: 22_050, channels: 2)
        let parts = try meter(signal.samples(), rate: 22_050, channels: 2, block: size)
        #expect(whole.frames == 22_050 && parts.frames == 22_050)
        #expect(whole.peaks == parts.peaks)
        #expect(whole.level.truePeak == parts.level.truePeak)
        #expect(abs(try #require(whole.level.loudness) - (try #require(parts.level.loudness))) < 1e-9)
    }

    // MARK: True peak

    @Test("A peak between two samples is found", arguments: [44_100.0, 48_000, 96_000])
    func between(rate: Double) throws {
        // Every sample is at 0.354, and the wave reaches 0.5 between them (EBU Tech 3341, case 16).
        let samples = (0..<20_000).map { frame -> Float in
            let time = Double(frame), fade = min(time / 5_000, 1)
            return Float(0.5 * fade * sin(Double.pi * (time / 2 + 0.25)))
        }
        let peak = try #require(try meter(samples, rate: rate).level.truePeak)
        #expect(peak > -6.4 && peak < -5.8)
    }

    @Test("The last sample counts")
    func lastSample() throws {
        let peak = try #require(try meter(Array(repeating: 0, count: 999) + [1], rate: 44_100).level.truePeak)
        #expect(peak >= 0 && peak < 0.1)
    }

    // MARK: Waveform

    @Test("Any length gives the same number of peaks, with the loudest at 1",
          arguments: [1, 15, 16, 17, 399, 6_400, 51_199, 51_200, 51_201, 300_000])
    func lengths(frames: Int) throws {
        let peaks = try meter((0..<frames).map { Float($0 + 1) / Float(frames) * -0.5 }, rate: 44_100).peaks
        #expect(peaks.count == WaveformPeaks.standardCount)
        #expect(peaks.max() == 1)
        #expect(peaks == peaks.sorted())
    }

    @Test("A loud part shows at its own place", arguments: [0.1, 0.5, 0.93])
    func place(part: Double) throws {
        let frames = 200_000, start = Int(Double(frames) * part)
        var samples = Array(repeating: Float(0.1), count: frames)
        for frame in start..<(start + 500) { samples[frame] = -0.8 }
        let peaks = try meter(samples, rate: 44_100).peaks
        let loud = peaks.indices.filter { peaks[$0] == 1 }
        #expect(loud.allSatisfy { abs(Double($0) / 400 - part) < 0.01 } && !loud.isEmpty)
        #expect(peaks.filter { $0 != 1 }.allSatisfy { abs($0 - 0.125) < 0.001 })
    }

    // MARK: Gain

    @Test("A song on its own", arguments: [
        (SongLevel(loudness: -8, truePeak: 0), -8.0),
        (SongLevel(loudness: -20, truePeak: -12), 4),
        (SongLevel(loudness: -20, truePeak: -3), 2),     // raised only up to the ceiling
        (SongLevel(loudness: -30, truePeak: -20), 6),    // never by more than 6 dB
        (SongLevel(loudness: -16, truePeak: 1.5), -2.5), // peaks above full scale come down
        (SongLevel(loudness: nil, truePeak: nil), 0), (nil, 0),
    ] as [(SongLevel?, Double)])
    func song(level: SongLevel?, expected: Double) { #expect(abs(VolumeMatch.gain(for: level) - expected) < 1e-9) }

    @Test("An album has one level, set by its loudest song and its highest peak")
    func album() {
        let loud = SongLevel(loudness: -9, truePeak: -0.5), quiet = SongLevel(loudness: -22, truePeak: -8)
        let silent = SongLevel(loudness: nil, truePeak: nil)
        #expect(VolumeMatch.albumGain(for: [quiet, loud, silent]) == -5)
        #expect(VolumeMatch.albumGain(for: [quiet, SongLevel(loudness: -25, truePeak: -2)]) == 1)
        #expect(VolumeMatch.albumGain(for: [loud, nil]) == 0) // or the level would jump once it is measured
        #expect(VolumeMatch.albumGain(for: []) == 0 && VolumeMatch.albumGain(for: [silent]) == 0)
        #expect(abs(VolumeMatch.factor(decibels: -6.0206) - 0.5) < 0.0001)
    }

    // MARK: The saved file

    @Test("An analysis survives saving, and stays small")
    func saving() throws {
        let stamp = FileStamp(size: 4_000, modifiedAt: .base)
        let analysis = TrackAnalysis(source: stamp, peaks: [0, 0.5, 1, 7, -3], level: SongLevel(loudness: -9.5, truePeak: 0.2),
                                     sampleRate: 44_100, decodedFrames: 1_000, trim: ExtraTrim(start: 576, end: 100))
        #expect(analysis.peaks == [0, Float(128) / 255, 1, 1, 0])
        #expect(try TrackAnalysis(data: analysis.encoded()) == analysis)
        let full = TrackAnalysis(source: stamp, peaks: Array(repeating: 1, count: 400), level: analysis.level,
                                 sampleRate: 44_100, decodedFrames: 1_000, trim: .none)
        #expect(try full.encoded().count < 1_000)
    }

    @Test("Damaged, impossible and newer files count as not measured")
    func damaged() throws {
        let good = TrackAnalysis(source: nil, peaks: [1], level: SongLevel(loudness: nil, truePeak: nil),
                                 sampleRate: 44_100, decodedFrames: 1_000, trim: ExtraTrim(start: 500, end: 500))
        let text = String(decoding: try good.encoded(), as: UTF8.self)
        #expect(TrackAnalysis(data: Data(text.utf8)) == good)
        for (old, new) in [("\"version\":1", "\"version\":2"), ("\"end\":500", "\"end\":501"),
                           ("\"start\":500", "\"start\":-5"), ("44100", "0")] {
            #expect(text.contains(old))
            #expect(TrackAnalysis(data: Data(text.replacing(old, with: new).utf8)) == nil)
        }
        #expect(TrackAnalysis(data: Data()) == nil && TrackAnalysis(data: Data(text.utf8.dropLast(9))) == nil)
    }
}
