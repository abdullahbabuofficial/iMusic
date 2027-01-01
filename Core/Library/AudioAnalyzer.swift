import AVFoundation
import Foundation
import iMusicCore

enum AnalysisProblem: Error, Equatable, Sendable {
    /// Low Power Mode, heat, or iOS stopped the decoder. Try again later.
    case paused
    case cancelled
    /// No sound could be decoded to the end.
    case unreadable
}

protocol AudioAnalyzing: Sendable {
    func analyze(_ url: URL) async throws(AnalysisProblem) -> TrackAnalysis
}

/// Decodes a song once and measures everything on the way. It reads the file and never changes it.
struct AudioAnalyzer: AudioAnalyzing {
    /// Only for measuring. The player reads with `AVAudioFile`, so the trim is counted with that.
    static var decoderSettings: [String: Any] {
        [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
         AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 2]
    }

    let conditions: any AnalysisConditions

    @concurrent
    func analyze(_ url: URL) async throws(AnalysisProblem) -> TrackAnalysis {
        let stamp = FileStamp(url)
        do {
            let (meter, sampleRate) = try await measure(url)
            guard FileStamp(url) == stamp else { throw AnalysisProblem.paused } // replaced while we read it
            return TrackAnalysis(source: stamp, peaks: meter.peaks, level: meter.level, sampleRate: sampleRate,
                                 decodedFrames: meter.frames, trim: trim(url))
        } catch let problem as AnalysisProblem {
            throw problem
        } catch is CancellationError {
            throw .cancelled
        } catch let error as AVError where error.code == .operationInterrupted {
            throw .paused // the app went to the background, or the audio system was reset
        } catch {
            throw Task.isCancelled ? AnalysisProblem.cancelled : AnalysisProblem.unreadable
        }
    }

    private func measure(_ url: URL) async throws -> (SoundMeter, sampleRate: Double) {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw AnalysisProblem.unreadable }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: Self.decoderSettings)
        output.alwaysCopiesSampleData = false
        let reader = try AVAssetReader(asset: asset)
        let provider = reader.outputProvider(for: output)
        try reader.start()
        defer { reader.cancelReading() }

        var meter: SoundMeter?, sampleRate = 0.0
        while let buffer = try await provider.next() {
            try Task.checkCancellation()
            guard conditions.allowsAnalysis else { throw AnalysisProblem.paused }
            try buffer.withUnsafeSampleBuffer { sample in
                guard let data = sample.dataBuffer else { return }
                if meter == nil {
                    // The decoder's own rate. For some AAC files it is twice the rate the track names.
                    guard let stream = sample.formatDescription?.audioStreamBasicDescription,
                          stream.mChannelsPerFrame == 2 else { throw AnalysisProblem.unreadable }
                    sampleRate = stream.mSampleRate
                    meter = SoundMeter(sampleRate: sampleRate, channels: 2)
                }
                guard meter != nil else { throw AnalysisProblem.unreadable }
                try data.withContiguousStorage { bytes in
                    bytes.withMemoryRebound(to: Float.self) { meter?.add($0) }
                }
            }
        }
        guard let meter, meter.frames > 0 else { throw AnalysisProblem.unreadable }
        return (meter, sampleRate)
    }

    /// Only MP3 needs this. iOS handles the padding of every other format.
    ///
    /// It counts what the player gets. `AVAssetReader` is no help here: for the same file it returns
    /// 529 samples more on some runs, and a trim from that number would cut into the music.
    private func trim(_ url: URL) -> ExtraTrim {
        guard url.isFileURL, url.pathExtension.lowercased() == "mp3",
              let played = try? AVAudioFile(forReading: url).length,
              let file = try? FileHandle(forReadingFrom: url) else { return .none }
        defer { try? file.close() }
        let header = try? MP3Header { offset, count in
            try file.seek(toOffset: offset)
            return try file.read(upToCount: count) ?? Data()
        }
        return header?.extraTrim(decoded: played) ?? .none
    }
}

extension FileStamp {
    /// Nil for a Music app song, which has no file to look at.
    init?(_ url: URL) {
        var url = url
        url.removeAllCachedResourceValues()
        guard url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize, let date = values.contentModificationDate else { return nil }
        self.init(size: Int64(size), modifiedAt: date)
    }
}
