import AVFoundation
import Foundation
import iMusicCore
import Testing
@testable import iMusic

/// The real decoder on real files. The expected numbers come from ffmpeg 6.1.
@Suite("Measuring real files")
struct AnalysisDecodingTests {
    private let analyzer = AudioAnalyzer(conditions: FakeConditions())

    private func fixture(_ name: String) throws -> URL {
        try #require(Bundle.main.url(forResource: "Fixtures", withExtension: nil)).appending(path: name)
    }

    @Test("Lossless files: every sample, and the loudness that ffmpeg finds", arguments: [
        ("a01.flac", 529_200, 44_100, -21.76), ("alac.m4a", 529_200, 44_100, -21.79),
        ("hires.flac", 1_152_000, 96_000, -21.85), ("wav.wav", 576_000, 48_000, -21.91), ("aiff.aiff", 529_200, 44_100, -21.93),
    ] as [(String, Int64, Double, Double)])
    func lossless(file: String, frames: Int64, rate: Double, loudness: Double) async throws {
        let song = try fixture(file), before = try Data(contentsOf: song)
        let result = try await analyzer.analyze(song)
        #expect(result.decodedFrames == frames && result.sampleRate == rate)
        #expect(result.trim == .none)
        #expect(abs(try #require(result.loudness) - loudness) < 0.1)
        #expect(abs(try #require(result.truePeak) + 21.1) < 0.15)
        #expect(result.peaks.count == WaveformPeaks.standardCount && result.peaks.max() == 1)
        #expect(result.source == FileStamp(song))
        #expect(try Data(contentsOf: song) == before)
    }

    @Test("AAC is measured, and never trimmed by us")
    func aac() async throws {
        let result = try await analyzer.analyze(fixture("aac.m4a"))
        #expect(abs(try #require(result.loudness) + 21.82) < 0.1)
        #expect(abs(result.decodedFrames - 529_200) <= 2_112, "decoded \(result.decodedFrames)")
        #expect(result.trim == .none)
    }

    /// Both are a sine of 294 Hz that starts at zero and lasts 529,200 samples.
    /// The player reads with AVAudioFile and the analyzer with AVAssetReader, so both are measured.
    @Test("MP3: the trim never cuts into the music", arguments: ["mp3.mp3", "lame.mp3"])
    func mp3(file: String) async throws {
        let song = try fixture(file)
        let result = try await analyzer.analyze(song)
        let read = try await decode(song), played = try decodeForPlaying(song)
        let readOffset = try #require(startOffset(of: read)), playedOffset = try #require(startOffset(of: played))
        // Nobody had published these numbers for iOS, so they are kept with the test result.
        let note = "\(file): reader \(read.count) from \(readOffset), player \(played.count) from \(playedOffset), trim \(result.trim)"
        Attachment.record(note, named: "mp3-trim-\(file).txt")
        #expect(Int64(read.count) == result.decodedFrames)
        #expect(result.trim.start <= playedOffset, "\(note)")
        #expect(played.count - result.trim.start - result.trim.end == 529_200, "\(note)")
        #expect(abs(try #require(result.loudness) + 21.86) < 0.1)
    }

    private func decodeForPlaying(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        var sound: [Float] = []
        while file.framePosition < file.length {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 65_536))
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let left = buffer.floatChannelData?[0] else { break }
            sound += UnsafeBufferPointer(start: left, count: Int(buffer.frameLength))
        }
        return sound
    }

    @Test("Files without sound are refused", arguments: ["damaged.flac", "old.wma", "cover.png", "not here.mp3"])
    func unreadable(file: String) async throws {
        let song = try fixture(file)
        await #expect(throws: AnalysisProblem.unreadable) { try await analyzer.analyze(song) }
    }

    @Test("Low Power Mode or heat stops it")
    func paused() async throws {
        let song = try fixture("a01.flac"), hot = AudioAnalyzer(conditions: FakeConditions(allows: false))
        await #expect(throws: AnalysisProblem.paused) { try await hot.analyze(song) }
    }

    @Test("Cancelling stops it")
    func cancelled() async throws {
        let song = try fixture("hires.flac"), analyzer = analyzer
        let work = Task { try await analyzer.analyze(song) }
        work.cancel()
        await #expect(throws: AnalysisProblem.cancelled) { try await work.value }
    }

    @Test("The real phone state can be read")
    @MainActor
    func device() {
        let conditions = DeviceConditions()
        #expect(conditions.allowsAnalysis || !conditions.allowsBackfill)
    }

    // MARK: Helpers

    /// Writes another encoder name, and the checksum that belongs to it.
    private func rename(_ name: String, in data: Data) throws -> Data {
        var bytes = [UInt8](data)
        let header = try MP3Header { offset, count in data.dropFirst(Int(offset)).prefix(count) }
        let frame = Int(header.firstFrameOffset)
        let old = Array(try #require(header.encoder).utf8)
        let position = try #require((frame..<(frame + 300)).first { bytes[$0..<($0 + old.count)].elementsEqual(old) })
        bytes.replaceSubrange(position..<(position + 9), with: Array(name.utf8.prefix(9)))
        // The LAME checksum covers the first 190 bytes of the frame.
        var checksum: UInt16 = 0
        for byte in bytes[frame..<(position + 34)] {
            checksum ^= UInt16(byte)
            for _ in 0..<8 { checksum = checksum & 1 == 1 ? checksum >> 1 ^ 0xA001 : checksum >> 1 }
        }
        bytes[position + 34] = UInt8(checksum >> 8)
        bytes[position + 35] = UInt8(checksum & 255)
        return Data(bytes)
    }

    /// The left channel, exactly as the player will get it.
    private func decode(_ url: URL) async throws -> [Float] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: AudioAnalyzer.decoderSettings)
        let reader = try AVAssetReader(asset: asset)
        let provider = reader.outputProvider(for: output)
        try reader.start()
        var result: [Float] = []
        while let buffer = try await provider.next() {
            try buffer.withUnsafeSampleBuffer { sample in
                try sample.dataBuffer?.withContiguousStorage { bytes in
                    bytes.withMemoryRebound(to: Float.self) { samples in
                        for index in stride(from: 0, to: samples.count, by: 2) { result.append(samples[index]) }
                    }
                }
            }
        }
        return result
    }

    /// Where the sine starts: the first sound, made exact with the phase in the middle of the song.
    private func startOffset(of sound: [Float]) -> Int? {
        guard let top = sound.map(abs).max(), top > 0,
              let first = sound.firstIndex(where: { abs($0) > top / 4 }) else { return nil }
        let step = 2 * Double.pi * 294 / 44_100
        var sine = 0.0, cosine = 0.0
        for index in 200_000..<244_100 {
            sine += Double(sound[index]) * sin(step * Double(index))
            cosine += Double(sound[index]) * cos(step * Double(index))
        }
        // sound[i] = sin(step * (i - offset)), so the phase gives the offset within one wave of 150 samples.
        let phase = atan2(-cosine, sine) / step, wave = 150.0
        let nearest = Double(first) - 6 // a quarter of the top is reached after 6 samples
        return Int((phase + ((nearest - phase) / wave).rounded() * wave).rounded())
    }
}
