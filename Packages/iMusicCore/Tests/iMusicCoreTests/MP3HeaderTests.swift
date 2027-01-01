import Foundation
import Testing
@testable import iMusicCore

@Suite("MP3 files")
struct MP3HeaderTests {
    private func header(_ data: Data) throws -> MP3Header {
        let data = Data(data)
        return try MP3Header { offset, count in
            guard offset < UInt64(data.count) else { return Data() }
            return data.dropFirst(Int(offset)).prefix(count)
        }
    }

    /// A frame of MPEG 1 stereo at 128 kbit/s and 44.1 kHz: 417 bytes.
    private func frame(_ info: [UInt8] = [], checksum: Bool = false) -> Data {
        var bytes: [UInt8] = [0xFF, checksum ? 0xFA : 0xFB, 0x90, 0x00] + Array(repeating: 0, count: 413)
        let start = 36 + (checksum ? 2 : 0)
        bytes.replaceSubrange(start..<(start + info.count), with: info)
        return Data(bytes)
    }

    private func info(name: String = "Xing", frames: UInt32? = 100, encoder: String = "LAME3.100",
                      delay: Int = 576, padding: Int = 1_000, allFields: Bool = true) -> [UInt8] {
        var bytes = Array(name.utf8) + [0, 0, 0, (frames == nil ? 0 : 1) | (allFields ? 14 : 0)]
        if let frames { bytes += (0..<4).map { UInt8(truncatingIfNeeded: frames >> (24 - 8 * $0)) } }
        if allFields { bytes += Array(repeating: 7, count: 108) }
        bytes += Array(encoder.utf8.prefix(9)) + Array(repeating: 0, count: max(0, 9 - encoder.utf8.count))
        bytes += Array(repeating: 0, count: 12)
        let both = delay << 12 | padding
        return bytes + [UInt8(both >> 16 & 255), UInt8(both >> 8 & 255), UInt8(both & 255)]
    }

    @Test("Real files give back the exact length that went in", arguments: MP3Sample.all)
    func real(sample: MP3Sample) throws {
        let song = try header(sample.data)
        #expect(song.version == sample.version)
        #expect(song.sampleRate == sample.sampleRate && song.channels == sample.channels)
        #expect(song.encoder?.hasPrefix("Lavc") == true)
        #expect(song.encoderDelay == 576)
        #expect(song.validFrames == sample.length)
        #expect(song.firstFrameOffset == 45)
    }

    @Test("The test songs of the app are 12 seconds to the sample", arguments: ["mp3.mp3", "bangla.mp3", "long.mp3"])
    func fixtures(name: String) throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../Fixtures")
        #expect(try header(Data(contentsOf: folder.appending(path: name))).validFrames == 529_200)
    }

    @Test("Encoder, delay and padding, with and without the other fields and a checksum",
          arguments: [true, false], [true, false])
    func lame(allFields: Bool, checksum: Bool) throws {
        let song = try header(frame(info(allFields: allFields), checksum: checksum) + frame())
        #expect(song.encoder == "LAME3.100" && song.frameCount == 100)
        #expect(song.encoderDelay == 576 && song.encoderPadding == 1_000)
        #expect(song.validFrames == 113_624) // 100 * 1,152 - 1,576
    }

    @Test("Without the data nothing is trimmed")
    func unknown() throws {
        let plain = try header(frame() + frame())
        #expect(plain.frameCount == nil && plain.encoder == nil && plain.validFrames == nil)
        #expect(plain.extraTrim(decoded: 200_000) == .none)
        // An encoder we do not know leaves other bytes in these fields.
        let other = try header(frame(info(encoder: "GOGO")) + frame())
        #expect(other.encoder == "GOGO" && other.frameCount == 100 && other.encoderDelay == nil)
        #expect(try header(frame(info(frames: nil)) + frame()).validFrames == nil)
        #expect(try header(frame(info(frames: 0)) + frame()).validFrames == nil)
        #expect(try header(frame(info(frames: 1)) + frame()).validFrames == nil) // shorter than its padding
    }

    @Test("Tags, zeros and false frame starts in front are skipped")
    func search() throws {
        let tag = Data("ID3".utf8) + [3, 0, 0, 0, 0, 1, 2] + Data(repeating: 0xFF, count: 130)
        let junk = Data(count: 1_000) + [0xFF, 0xFB, 0x90, 0x00] + Data(count: 50)
        let song = try header(tag + tag + junk + frame(info()) + frame())
        #expect(song.firstFrameOffset == 280 + 1_054)
        #expect(song.encoder == "LAME3.100")
    }

    @Test("Other files are refused")
    func refuses() throws {
        for data in [Data(), Data([0xFF]), Data("ID3".utf8), Data(count: 5_000), Data(repeating: 0xFF, count: 5_000),
                     Data("fLaC".utf8) + Data(count: 900), frame().prefix(100)] {
            #expect(throws: MP3Header.Problem.notMP3) { try header(data) }
        }
        #expect(try header(frame()).sampleRate == 44_100) // one whole frame is a song
    }

    @Test("A hostile file is never read far", arguments: [UInt8(0), 0xFF, 0x49])
    func budget(filler: UInt8) {
        var total = 0, calls = 0
        _ = try? MP3Header { offset, count in
            total += count
            calls += 1
            // Endless tags, each claiming to be 256 MB.
            if count == 10 { return Data("ID3".utf8) + [4, 0, 0x10, 0x7F, 0x7F, 0x7F, 0x7F] }
            return Data(repeating: filler, count: count)
        }
        #expect(total <= MP3Header.maximumRead && calls <= 9)
    }

    @Test("A reader that fails or returns too much is safe")
    func oddReader() {
        struct Broken: Error {}
        #expect(throws: Broken.self) { try MP3Header { _, _ in throw Broken() } }
        #expect(throws: MP3Header.Problem.notMP3) { try MP3Header { _, count in Data(count: count * 3) } }
    }

    @Test("Damaged files never crash", arguments: 0..<400)
    func fuzz(seed: Int) {
        var random = SeededRandom(UInt64(seed))
        var data = MP3Sample.all[seed % MP3Sample.all.count].data
        for _ in 0..<(1 + seed % 12) {
            data[Int.random(in: 0..<data.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
        }
        if seed % 3 == 0 { data = Data(data.prefix(Int.random(in: 0...data.count, using: &random))) }
        guard let song = try? header(data) else { return }
        let trim = song.extraTrim(decoded: Int64.random(in: 0...100_000, using: &random))
        #expect(trim.start >= 0 && trim.end >= 0)
    }

    @Test("Only what the system left is trimmed", arguments: [
        (113_624, 0, 0),           // trimmed by the system already
        (115_200, 576, 1_000),     // nothing trimmed
        (114_200, 576, 0),         // only the end was trimmed
        (113_624 + 4_608, 576, 4_032), // the most that is believed
        (113_624 + 4_609, 0, 0),   // too much: an odd file
        (113_624 + 575, 0, 0),     // less than the delay: an odd file
        (113_000, 0, 0), (0, 0, 0), (Int64.max, 0, 0), (Int64.min, 0, 0),
    ] as [(Int64, Int, Int)])
    func trim(decoded: Int64, start: Int, end: Int) throws {
        let song = try header(frame(info()) + frame())
        #expect(song.validFrames == 113_624)
        #expect(song.extraTrim(decoded: decoded) == ExtraTrim(start: start, end: end))
    }
}
