import Foundation

/// Decides by file name which files a scan looks at.
public enum AudioFileKind: Equatable, Sendable {
    case playable
    /// Music that iOS cannot decode. Shown as unsupported, never silently dropped.
    case unsupported
    case ignored

    private static let playableTypes: Set = ["flac", "m4a", "mp3", "wav", "wave", "aif", "aiff", "aifc", "aac", "alac", "caf"]
    private static let unsupportedTypes: Set = ["wma", "ogg", "opus", "ape", "wv", "dsf", "dff", "mpc", "tta", "m4p"]

    public init(fileName: String) {
        let name = fileName as NSString
        let type = name.pathExtension.lowercased()
        // "._song.mp3" files are macOS side files, not music.
        if fileName.hasPrefix(".") {
            self = .ignored
        } else if Self.playableTypes.contains(type) {
            self = .playable
        } else {
            self = Self.unsupportedTypes.contains(type) ? .unsupported : .ignored
        }
    }
}
