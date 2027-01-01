import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Covers as small files, named by their content, so an album with 12 songs keeps one picture.
actor ArtworkStore {
    /// Large enough for Now Playing on every iPhone.
    private static let side = 1_200
    private let folder: URL

    init(folder: URL) { self.folder = folder }

    /// Not in Caches: iOS may empty that folder, and a scan does not read unchanged files again.
    static func defaultFolder() -> URL {
        URL.applicationSupportDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
    }

    nonisolated func url(for key: String) -> URL { folder.appending(path: key + ".heic") }

    /// Returns the key of the picture, or nil when the data is not a picture.
    func save(_ data: Data) -> String? {
        let key = SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
        let target = url(for: key)
        if FileManager.default.fileExists(atPath: target.path) { return key }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.side,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let file = CGImageDestinationCreateWithURL(target as CFURL, UTType.heic.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(file) ? key : nil
    }
}
