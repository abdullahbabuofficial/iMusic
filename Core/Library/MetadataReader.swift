import AVFoundation
import Foundation
import iMusicCore

/// Reads format and tags. It never changes a file.
enum MetadataReader {
    struct Result: Sendable {
        var tags: TrackTags
        var format: AudioFormat
        var duration: Double
        var lyrics: String?
        var artwork: Data?
    }

    @concurrent
    static func read(_ url: URL) async throws(TrackProblem) -> Result {
        // Our own reader for FLAC: exact, tested, and it keeps every tag.
        let flac = url.pathExtension.lowercased() == "flac" ? try? flacHeader(url) : nil

        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let duration: Double
        let description: CMFormatDescription
        let bitRate: Float
        do {
            guard try await asset.load(.isPlayable),
                  let track = try await asset.loadTracks(withMediaType: .audio).first,
                  let format = try await track.load(.formatDescriptions).first else { throw TrackProblem.damaged }
            if try await asset.load(.hasProtectedContent) { throw TrackProblem.copyProtected }
            duration = try await asset.load(.duration).seconds
            bitRate = try await track.load(.estimatedDataRate)
            description = format
        } catch TrackProblem.copyProtected {
            throw .copyProtected
        } catch {
            // Core Audio opens some plain WAV and AIFF files that an asset refuses.
            guard let plain = plainSound(url) else { throw .damaged }
            return plain
        }
        guard duration.isFinite, duration > 0, canDecode(url) else { throw .damaged }

        if let flac {
            return Result(
                tags: flac.trackTags,
                format: AudioFormat(codec: .flac, sampleRate: Double(flac.sampleRate), bitDepth: flac.bitDepth,
                                    bitRate: bitRate > 0 ? Int(bitRate) : nil),
                duration: flac.duration > 0 ? flac.duration : duration,
                lyrics: flac.lyrics, artwork: flac.picture
            )
        }
        var result = Result(tags: TrackTags(title: ""), format: format(description, url: url, bitRate: bitRate),
                            duration: duration)
        await readTags(of: asset, into: &result)
        return result
    }

    /// A good header says nothing about the sound. Decoding a little finds most broken files.
    private static func canDecode(_ url: URL) -> Bool {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4_096),
              (try? file.read(into: buffer)) != nil else { return false }
        return buffer.frameLength > 0
    }

    /// Format and length of an uncompressed file, without tags.
    private static func plainSound(_ url: URL) -> Result? {
        let isAIFF = ["aif", "aiff", "aifc"].contains(url.pathExtension.lowercased())
        guard let file = try? AVAudioFile(forReading: url), file.length > 0, canDecode(url) else { return nil }
        let stream = file.fileFormat.streamDescription.pointee
        guard stream.mFormatID == kAudioFormatLinearPCM, stream.mSampleRate > 0 else { return nil }
        return Result(
            tags: TrackTags(title: ""),
            format: AudioFormat(codec: isAIFF ? .aiff : .wav, sampleRate: stream.mSampleRate,
                                bitDepth: Int(stream.mBitsPerChannel)),
            duration: Double(file.length) / stream.mSampleRate
        )
    }

    private static func flacHeader(_ url: URL) throws -> FLACHeader {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try FLACHeader { offset, count in
            try file.seek(toOffset: offset)
            return try file.read(upToCount: count) ?? Data()
        }
    }

    private static func format(_ description: CMFormatDescription, url: URL, bitRate: Float) -> AudioFormat {
        let stream = description.audioStreamBasicDescription
        let codec: TrackCodec = switch stream?.mFormatID {
        case kAudioFormatFLAC: .flac
        case kAudioFormatAppleLossless: .alac
        case kAudioFormatMPEGLayer3: .mp3
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEG4AAC_LD: .aac
        case kAudioFormatLinearPCM: ["aif", "aiff", "aifc"].contains(url.pathExtension.lowercased()) ? .aiff : .wav
        default: .other
        }
        var depth: Int?
        if codec.isLossless, let stream {
            if stream.mBitsPerChannel > 0 {
                depth = Int(stream.mBitsPerChannel)
            } else {
                depth = switch stream.mFormatFlags {
                case kAppleLosslessFormatFlag_16BitSourceData: 16
                case kAppleLosslessFormatFlag_20BitSourceData: 20
                case kAppleLosslessFormatFlag_24BitSourceData: 24
                case kAppleLosslessFormatFlag_32BitSourceData: 32
                default: nil
                }
            }
        }
        return AudioFormat(codec: codec, sampleRate: stream?.mSampleRate ?? 0, bitDepth: depth,
                           bitRate: bitRate > 0 ? Int(bitRate) : nil)
    }

    private static func readTags(of asset: AVURLAsset, into result: inout Result) async {
        guard let items = try? await asset.load(.metadata) else { return }

        func text(_ identifiers: AVMetadataIdentifier...) async -> String {
            for identifier in identifiers {
                for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: identifier) {
                    if let value = try? await item.load(.stringValue), !value.isEmpty {
                        return value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
            }
            return ""
        }
        /// iTunes stores "3 of 9" as bytes, with the number in bytes 2 and 3.
        func pair(_ iTunes: AVMetadataIdentifier, _ id3: AVMetadataIdentifier) async -> Int? {
            if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: iTunes).first,
               let data = try? await item.load(.dataValue), data.count >= 4 {
                let bytes = [UInt8](data)
                let number = Int(bytes[2]) << 8 | Int(bytes[3])
                if number > 0 { return number }
            }
            return TagNumber.first(await text(id3))
        }

        result.tags.title = await text(.commonIdentifierTitle, .id3MetadataTitleDescription, .iTunesMetadataSongName)
        result.tags.artist = await text(.commonIdentifierArtist, .id3MetadataLeadPerformer, .iTunesMetadataArtist)
        result.tags.album = await text(.commonIdentifierAlbumName, .id3MetadataAlbumTitle, .iTunesMetadataAlbum)
        result.tags.albumArtist = await text(.iTunesMetadataAlbumArtist, .id3MetadataBand)
        result.tags.genre = await text(.iTunesMetadataUserGenre, .id3MetadataContentType, .commonIdentifierType)
        result.tags.year = TagNumber.year(await text(
            .id3MetadataRecordingTime, .id3MetadataYear, .iTunesMetadataReleaseDate, .commonIdentifierCreationDate))
        result.tags.track = await pair(.iTunesMetadataTrackNumber, .id3MetadataTrackNumber)
        result.tags.disc = await pair(.iTunesMetadataDiscNumber, .id3MetadataPartOfASet)
        if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .iTunesMetadataDiscCompilation).first {
            result.tags.isCompilation = (try? await item.load(.numberValue))?.boolValue ?? false
        }
        if let compilation = AVMetadataItem.identifier(forKey: "TCMP", keySpace: .id3), await text(compilation) == "1" {
            result.tags.isCompilation = true
        }
        let lyrics = await text(.id3MetadataUnsynchronizedLyric, .iTunesMetadataLyrics)
        result.lyrics = lyrics.isEmpty ? try? await asset.load(.lyrics) : lyrics
        if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first {
            result.artwork = try? await item.load(.dataValue)
        }
    }
}
