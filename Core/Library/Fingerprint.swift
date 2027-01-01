import CryptoKit
import Foundation

enum Fingerprint {
    private static let sample = 64 * 1024

    /// "size:hash" of the first and last 64 KB. Fast enough for every file, and good enough to
    /// recognise a renamed one. Not proof that two files are equal: use `fullHash` for that.
    static func quick(of url: URL, size: Int64) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        hash.update(data: try file.read(upToCount: sample) ?? Data())
        if size > Int64(sample) {
            try file.seek(toOffset: UInt64(max(size - Int64(sample), Int64(sample))))
            hash.update(data: try file.read(upToCount: sample) ?? Data())
        }
        return "\(size):\(hex(hash.finalize()))"
    }

    static func fullHash(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let part = try file.read(upToCount: 1 << 20), !part.isEmpty {
            try Task.checkCancellation()
            hash.update(data: part)
        }
        return hex(hash.finalize())
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
