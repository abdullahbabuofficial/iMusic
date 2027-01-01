import Foundation

/// Reads format, tags and the cover from a FLAC file without decoding any sound.
/// Every size in the file is checked, so a damaged or hostile file cannot crash the app or fill its memory.
public struct FLACHeader: Equatable, Sendable {
    public enum Problem: Error, Equatable { case notFLAC, damaged }

    public var sampleRate = 0
    public var channels = 0
    public var bitDepth = 0
    public var totalSamples: Int64 = 0
    /// Names in capitals. A name can have several values.
    public var tags: [String: [String]] = [:]
    /// The front cover when there is one, or else the first picture.
    public var picture: Data?

    public var duration: Double { sampleRate > 0 ? Double(totalSamples) / Double(sampleRate) : 0 }

    private static let maximumTags = 1 << 20
    private static let maximumPicture = 32 << 20

    /// - Parameter read: returns up to `count` bytes from `offset`, fewer at the end of the file.
    public init(read: (_ offset: UInt64, _ count: Int) throws -> Data) throws {
        var offset: UInt64 = 0
        // Some tools put an ID3 tag in front of the FLAC data.
        let start = Bytes(try read(0, 10))
        if start.count == 10, start.data.starts(with: Array("ID3".utf8)) {
            let size = (6...9).reduce(0) { $0 << 7 | Int(start.data[$1] & 0x7F) }
            offset = UInt64(10 + size + (start.data[5] & 0x10 != 0 ? 10 : 0))
        }
        guard try read(offset, 4).elementsEqual(Array("fLaC".utf8)) else { throw Problem.notFLAC }
        offset += 4

        var hasInfo = false, hasCover = false, isLast = false, blocks = 0
        while !isLast {
            blocks += 1
            let header = Bytes(try read(offset, 4))
            guard header.count == 4, blocks <= 1_024 else { throw Problem.damaged }
            isLast = header.data[0] & 0x80 != 0
            let kind = header.data[0] & 0x7F
            let length = Int(header.data[1]) << 16 | Int(header.data[2]) << 8 | Int(header.data[3])
            offset += 4

            func body() throws -> Bytes {
                let bytes = Bytes(try read(offset, length))
                guard bytes.count == length else { throw Problem.damaged }
                return bytes
            }
            switch kind {
            case 0:
                try readInfo(body())
                hasInfo = true
            case 4 where length <= Self.maximumTags:
                readTags(try body())
            case 6 where length <= Self.maximumPicture && !hasCover:
                var bytes = try body()
                guard let type = bytes.big32(), let found = Self.picture(&bytes) else { break }
                hasCover = type == 3
                if hasCover || picture == nil { picture = found }
            default: break
            }
            offset += UInt64(length)
        }
        guard hasInfo else { throw Problem.damaged }
    }

    public func first(_ names: String...) -> String? {
        for name in names {
            if let value = tags[name]?.first(where: { !$0.isEmpty }) { return value }
        }
        return nil
    }

    public var trackTags: TrackTags {
        TrackTags(
            title: first("TITLE") ?? "",
            artist: (tags["ARTIST"] ?? []).filter { !$0.isEmpty }.joined(separator: ", "),
            album: first("ALBUM") ?? "",
            albumArtist: first("ALBUMARTIST", "ALBUM ARTIST") ?? "",
            genre: first("GENRE") ?? "",
            track: TagNumber.first(first("TRACKNUMBER")),
            disc: TagNumber.first(first("DISCNUMBER")),
            year: TagNumber.year(first("DATE", "YEAR", "ORIGINALDATE")),
            isCompilation: first("COMPILATION") == "1"
        )
    }

    public var lyrics: String? { first("SYNCEDLYRICS", "LYRICS", "UNSYNCEDLYRICS") }

    private mutating func readInfo(_ bytes: Bytes) throws {
        guard bytes.count >= 18 else { throw Problem.damaged }
        let d = bytes.data
        sampleRate = Int(d[10]) << 12 | Int(d[11]) << 4 | Int(d[12]) >> 4
        channels = Int(d[12] >> 1 & 7) + 1
        bitDepth = (Int(d[12] & 1) << 4 | Int(d[13]) >> 4) + 1
        totalSamples = (14...17).reduce(Int64(d[13] & 0x0F)) { $0 << 8 | Int64(d[$1]) }
        guard sampleRate > 0 else { throw Problem.damaged }
    }

    private mutating func readTags(_ source: Bytes) {
        var bytes = source
        guard let vendor = bytes.little32(), bytes.take(vendor) != nil, let count = bytes.little32() else { return }
        for _ in 0..<min(count, 10_000) {
            guard let length = bytes.little32(), let raw = bytes.take(length) else { return }
            let text = String(decoding: raw, as: UTF8.self)
            guard let equals = text.firstIndex(of: "=") else { continue }
            let value = text[text.index(after: equals)...].trimmingCharacters(in: .whitespacesAndNewlines)
            tags[text[..<equals].uppercased(), default: []].append(value)
        }
    }

    private static func picture(_ bytes: inout Bytes) -> Data? {
        guard let mime = bytes.big32(), bytes.take(mime) != nil,
              let text = bytes.big32(), bytes.take(text) != nil,
              bytes.take(16) != nil,
              let length = bytes.big32(), length > 0, let image = bytes.take(length) else { return nil }
        return Data(image)
    }

    /// Reads forward and never past the end.
    private struct Bytes {
        let data: [UInt8]
        private var position = 0
        var count: Int { data.count }

        init(_ data: Data) { self.data = Array(data) }

        mutating func take(_ length: Int) -> ArraySlice<UInt8>? {
            guard length >= 0, length <= data.count - position else { return nil }
            defer { position += length }
            return data[position..<(position + length)]
        }
        mutating func big32() -> Int? { take(4)?.reduce(0) { $0 << 8 | Int($1) } }
        mutating func little32() -> Int? { take(4)?.reversed().reduce(0) { $0 << 8 | Int($1) } }
    }
}

/// Numbers written by people: "3", "03", "3/12", "1999-05-01".
public enum TagNumber {
    public static func first(_ text: String?) -> Int? {
        guard let text else { return nil }
        let digits = text.drop(while: \.isWhitespace).prefix { $0.isASCII && $0.isNumber }
        return Int(digits).flatMap { (1...9_999).contains($0) ? $0 : nil }
    }

    public static func year(_ text: String?) -> Int? {
        guard let text else { return nil }
        return text.split { !($0.isASCII && $0.isNumber) }
            .lazy.filter { $0.count == 4 }.compactMap { Int($0) }
            .first { (1_000...2_999).contains($0) }
    }
}
