import AVFAudio
import iMusicCore

/// Reads a file, or a Music app song, as stereo Float32. Songs at the wanted rate with two
/// channels are copied without any change.
final class AudioFileSource: PCMSource {
    let sampleRate: Double
    let frameCount: Int64

    /// Compressed formats need the sound before a point to decode that point correctly.
    private static let prerollSeconds = 0.1

    private let file: AVAudioFile
    private let firstFrame: Int64
    private let endFrame: Int64
    private let converter: AVAudioConverter?
    private let outputFormat: AVAudioFormat
    private var framesRead: Int64 = 0

    /// - Parameter rate: nil keeps the rate of the file.
    init(_ song: PlayableSong, rate: Double?) throws {
        do {
            file = try AVAudioFile(forReading: song.url)
        } catch {
            guard song.url.isFileURL, !FileManager.default.fileExists(atPath: song.url.path) else { throw TrackProblem.damaged }
            throw TrackProblem.sourceMissing
        }
        let input = file.processingFormat
        sampleRate = rate ?? input.sampleRate
        firstFrame = Int64(song.trimStart)
        endFrame = max(firstFrame, file.length - Int64(song.trimEnd))
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { throw TrackProblem.unsupported }
        outputFormat = stereo
        if input.sampleRate == sampleRate, input.channelCount == 2 {
            converter = nil
            frameCount = endFrame - firstFrame
        } else {
            guard let converter = AVAudioConverter(from: input, to: stereo) else { throw TrackProblem.unsupported }
            if input.channelCount == 1 {
                converter.channelMap = [0, 0]
            } else if input.channelCount > 2 {
                converter.downmix = true
            }
            self.converter = converter
            frameCount = Int64((Double(endFrame - firstFrame) * sampleRate / input.sampleRate).rounded())
        }
        file.framePosition = firstFrame
    }

    func seek(to frame: Int64) throws {
        let ratio = file.processingFormat.sampleRate / sampleRate
        let target = min(firstFrame + Int64((Double(frame) * ratio).rounded()), endFrame)
        let start = max(0, target - Int64(Self.prerollSeconds * file.processingFormat.sampleRate))
        file.framePosition = start
        while file.framePosition < target {
            guard let skipped = try readFile(AVAudioFrameCount(target - file.framePosition)), skipped.frameLength > 0 else { break }
        }
        converter?.reset()
        framesRead = frame
    }

    func read(_ frames: Int) throws -> StereoBlock {
        let wanted = Int(min(Int64(frames), frameCount - framesRead))
        guard wanted > 0 else { return StereoBlock() }
        let samples = try converter.map { try convert(wanted, with: $0) } ?? copy(wanted)
        framesRead += Int64(samples.count)
        return samples
    }

    // MARK: Private

    private func copy(_ wanted: Int) throws -> StereoBlock {
        var samples = StereoBlock()
        while samples.count < wanted {
            guard let part = try readFile(AVAudioFrameCount(wanted - samples.count)), part.frameLength > 0 else { break }
            samples.append(StereoBlock(part))
        }
        return samples
    }

    private func convert(_ wanted: Int, with converter: AVAudioConverter) throws -> StereoBlock {
        var samples = StereoBlock()
        // Safe: the converter calls the block only during `convert`, on this thread.
        nonisolated(unsafe) let source = self
        nonisolated(unsafe) var problem: (any Error)?
        while samples.count < wanted {
            guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: AVAudioFrameCount(wanted - samples.count)) else { break }
            var failure: NSError?
            let status = converter.convert(to: output, error: &failure) { count, inputStatus in
                do {
                    if let input = try source.readFile(count), input.frameLength > 0 {
                        inputStatus.pointee = .haveData
                        return input
                    }
                } catch { problem = error }
                inputStatus.pointee = .endOfStream
                return nil
            }
            if let error = problem ?? failure { throw error }
            samples.append(StereoBlock(output))
            if status != .haveData || output.frameLength == 0 { break }
        }
        return samples
    }

    /// The next frames of the file. Nil at the end.
    private func readFile(_ count: AVAudioFrameCount) throws -> AVAudioPCMBuffer? {
        let left = endFrame - file.framePosition
        let frames = AVAudioFrameCount(min(Int64(count), left, 65_536))
        guard left > 0, frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { return nil }
        do {
            try file.read(into: buffer, frameCount: frames)
        } catch {
            // Some MP3 files are a little shorter than iOS estimates. That is the end, not damage.
            let isNearEnd = Double(left) < file.processingFormat.sampleRate && file.framePosition > firstFrame
            guard isNearEnd else { throw TrackProblem.damaged }
            return nil
        }
        return buffer
    }
}

extension StereoBlock {
    /// - Parameter buffer: two channels of separate Float32 samples.
    init(_ buffer: AVAudioPCMBuffer) {
        self.init()
        guard let channels = buffer.floatChannelData, buffer.format.channelCount == 2 else { return }
        let count = Int(buffer.frameLength)
        left = Array(UnsafeBufferPointer(start: channels[0], count: count))
        right = Array(UnsafeBufferPointer(start: channels[1], count: count))
    }

    func makeBuffer(_ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        left.withUnsafeBufferPointer { if let base = $0.baseAddress { channels[0].update(from: base, count: count) } }
        right.withUnsafeBufferPointer { if let base = $0.baseAddress { channels[1].update(from: base, count: count) } }
        return buffer
    }
}
