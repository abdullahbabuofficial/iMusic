import Foundation

/// Reads the first MPEG audio frame of an MP3 file, and the Xing or LAME data inside it.
/// It decodes no sound, reads at most `maximumRead` bytes, and no file can make it crash.
public struct MP3Header: Equatable, Sendable {
    public enum Problem: Error, Equatable { case notMP3 }
    public enum Version: Sendable { case mpeg1, mpeg2, mpeg25 }

    public var version: Version
    /// Hz.
    public var sampleRate: Int
    /// 1 or 2.
    public var channels: Int
    /// Where the first frame starts in the file.
    public var firstFrameOffset: UInt64
    /// Frames with sound, from the Xing or Info data. The frame that holds this data is not counted.
    public var frameCount: Int?
    /// As written in the file: "LAME3.100", "Lavc60.31".
    public var encoder: String?
    /// Silence the encoder added, in samples. Nil when the encoder did not say.
    public var encoderDelay: Int?
    public var encoderPadding: Int?

    public var samplesPerFrame: Int { version == .mpeg1 ? 1_152 : 576 }

    /// The length of the song as it was before encoding. Nil when the file does not say enough to know it.
    public var validFrames: Int64? {
        guard let frameCount, let encoderDelay, let encoderPadding else { return nil }
        let valid = Int64(frameCount) * Int64(samplesPerFrame) - Int64(encoderDelay) - Int64(encoderPadding)
        return valid > 0 ? valid : nil
    }

    /// What is still to be cut after the system decoded the file. Apple's decoders already trim some
    /// files, so a second cut would remove music. When anything looks odd, nothing is cut.
    /// - Parameter decoded: samples per channel that the decoder really returned, at the file's own rate.
    public func extraTrim(decoded: Int64) -> ExtraTrim {
        guard let validFrames, let encoderDelay, decoded > validFrames else { return .none }
        let surplus = decoded - validFrames
        guard surplus <= Int64(4 * samplesPerFrame), Int64(encoderDelay) <= surplus else { return .none }
        return ExtraTrim(start: encoderDelay, end: Int(surplus) - encoderDelay)
    }

    /// Junk allowed between the tags and the first frame.
    private static let searchLength = 64 * 1_024
    private static let maximumTags = 8
    static let maximumRead = searchLength + maximumTags * 10

    /// - Parameter read: returns up to `count` bytes from `offset`, fewer at the end of the file.
    public init(read: (_ offset: UInt64, _ count: Int) throws -> Data) throws {
        let start = try Self.endOfTags(read)
        let bytes = [UInt8](try read(start, Self.searchLength).prefix(Self.searchLength))
        guard let (position, frame) = Self.firstFrame(in: bytes) else { throw Problem.notMP3 }
        version = frame.version
        sampleRate = frame.sampleRate
        channels = frame.channels
        firstFrameOffset = start + UInt64(position)
        readInfo(bytes[position..<min(position + frame.length, bytes.count)], frame: frame)
    }

    /// Skips ID3v2 tags. A few files have more than one.
    private static func endOfTags(_ read: (UInt64, Int) throws -> Data) throws -> UInt64 {
        var offset: UInt64 = 0
        for _ in 0..<maximumTags {
            let tag = [UInt8](try read(offset, 10))
            guard tag.count == 10, tag.starts(with: Array("ID3".utf8)) else { break }
            let size = tag[6...9].reduce(0) { $0 << 7 | UInt64($1 & 0x7F) }
            let hasFooter = tag[5] & 0x10 != 0
            offset += 10 + size + (hasFooter ? 10 : 0)
        }
        return offset
    }

    /// The sync pattern also appears in pictures and padding, so the next frame must fit too.
    private static func firstFrame(in bytes: [UInt8]) -> (position: Int, frame: Frame)? {
        guard bytes.count >= 4 else { return nil }
        for position in 0...(bytes.count - 4) where bytes[position] == 0xFF {
            guard let frame = Frame(bytes, at: position) else { continue }
            let next = position + frame.length
            guard next + 4 <= bytes.count else {
                // The file ends with this frame. Trust it only when nothing was skipped to find it.
                if position == 0, next == bytes.count { return (position, frame) }
                continue
            }
            if let following = Frame(bytes, at: next), following.isSameStream(as: frame) { return (position, frame) }
        }
        return nil
    }

    private mutating func readInfo(_ bytes: ArraySlice<UInt8>, frame: Frame) {
        // The data comes after the empty side information. A checksum, when present, moves it by two bytes.
        let usual = bytes.startIndex + 4 + frame.sideInfoLength
        for start in frame.hasChecksum ? [usual, usual + 2] : [usual] {
            var reader = Reader(bytes: bytes, position: start)
            guard let name = reader.take(4),
                  name.elementsEqual("Xing".utf8) || name.elementsEqual("Info".utf8),
                  let flags = reader.big(4) else { continue }
            if flags & 1 != 0 { frameCount = reader.big(4).flatMap { $0 > 0 ? $0 : nil } }
            let skipped = (flags & 2 != 0 ? 4 : 0) + (flags & 4 != 0 ? 100 : 0) + (flags & 8 != 0 ? 4 : 0)
            guard reader.take(skipped) != nil else { return }
            readEncoder(&reader)
            return
        }
    }

    private mutating func readEncoder(_ reader: inout Reader) {
        guard let name = reader.take(9) else { return }
        let text = String(decoding: name.prefix { (0x20..<0x7F).contains($0) }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        encoder = text
        // Only these are known to fill in the next fields. Others leave random bytes there.
        guard ["LAME", "Lavc", "Lavf", "L3.9"].contains(where: text.hasPrefix),
              reader.take(12) != nil, let both = reader.big(3) else { return }
        encoderDelay = both >> 12
        encoderPadding = both & 0xFFF
    }

    /// The four bytes at the start of each frame.
    private struct Frame {
        let version: Version
        let sampleRate, channels, length: Int
        let hasChecksum: Bool

        var sideInfoLength: Int {
            switch (version, channels) {
            case (.mpeg1, 1): 17
            case (.mpeg1, _): 32
            case (_, 1): 9
            default: 17
            }
        }

        init?(_ bytes: [UInt8], at position: Int) {
            guard bytes[position] == 0xFF, bytes[position + 1] & 0xE0 == 0xE0 else { return nil }
            let second = bytes[position + 1], third = bytes[position + 2]
            guard second >> 1 & 3 == 1 else { return nil } // layer III
            let version: Version
            switch second >> 3 & 3 {
            case 0: version = .mpeg25
            case 2: version = .mpeg2
            case 3: version = .mpeg1
            default: return nil
            }
            // Index 0 means "free format", which Apple does not play either.
            let rateIndex = Int(third >> 4), frequencyIndex = Int(third >> 2 & 3)
            guard (1...14).contains(rateIndex), frequencyIndex < 3 else { return nil }
            let kilobits = version == .mpeg1
                ? [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
                : [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
            let divisor = version == .mpeg1 ? 1 : version == .mpeg2 ? 2 : 4
            self.version = version
            sampleRate = [44_100, 48_000, 32_000][frequencyIndex] / divisor
            let bitRate = kilobits[rateIndex - 1] * 1_000
            channels = bytes[position + 3] >> 6 == 3 ? 1 : 2
            length = (version == .mpeg1 ? 144 : 72) * bitRate / sampleRate + Int(third >> 1 & 1)
            hasChecksum = second & 1 == 0
        }

        func isSameStream(as other: Frame) -> Bool { version == other.version && sampleRate == other.sampleRate }
    }

    /// Reads forward and never past the end.
    private struct Reader {
        let bytes: ArraySlice<UInt8>
        var position: Int

        mutating func take(_ length: Int) -> ArraySlice<UInt8>? {
            guard length >= 0, position >= bytes.startIndex, length <= bytes.endIndex - position else { return nil }
            defer { position += length }
            return bytes[position..<(position + length)]
        }
        mutating func big(_ length: Int) -> Int? { take(length)?.reduce(0) { $0 << 8 | Int($1) } }
    }
}

/// Samples per channel to drop at each end, after the system's own trim.
public struct ExtraTrim: Hashable, Codable, Sendable {
    public var start, end: Int
    public static let none = ExtraTrim(start: 0, end: 0)

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}
