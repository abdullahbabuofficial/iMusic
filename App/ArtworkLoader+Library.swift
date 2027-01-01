import UIKit

extension ArtworkLoader {
    /// Covers from files come from `ArtworkStore`. Covers of Music app songs come from iOS.
    static func library(_ artwork: ArtworkStore, musicApp: any MediaLibraryProviding) -> ArtworkLoader {
        ArtworkLoader { key, maxPixels in
            if let id = MusicAppKey.persistentID(in: key) {
                guard let data = await musicApp.artwork(for: id, side: maxPixels) else { return nil }
                return await UIImage(data: data)?.byPreparingForDisplay()
            }
            return await ArtworkLoader.downsample(artwork.url(for: key), maxPixels: maxPixels)
        }
    }
}
