import AVFoundation
import Foundation
import iMusicCore

/// The silence an MP3 encoder added and iOS did not remove by itself.
///
/// Measured on iOS 26.5 with files of ffmpeg and LAME: iOS removes all of it, so this is zero. It is for
/// files where that is not so. It counts with `AVAudioFile`, as the player does. `AVAssetReader` is no help:
/// for the same file it returns 529 samples more on some runs, and that would cut into the music.
enum MP3Trim {
    static func read(_ url: URL) -> ExtraTrim {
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
