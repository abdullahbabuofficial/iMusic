import ImageIO
import SwiftUI
import UIKit

/// Gives covers to every `ArtworkView` below it. Decodes off the main thread, at the size shown.
///
///     .environment(\.artworkLoader, ArtworkLoader(fileURL: { store.url(for: $0) }))
final class ArtworkLoader: Sendable {
    typealias Read = @Sendable (_ key: String, _ maxPixels: Int) async -> UIImage?

    /// Shows placeholders only.
    static let empty = ArtworkLoader { _, _ in nil }

    private let read: Read
    private let running = RunningReads()
    // Safe: Apple documents that NSCache can be used from different threads without a lock,
    // and nothing else about it changes after init.
    nonisolated(unsafe) private let cache = NSCache<NSString, UIImage>()

    init(read: @escaping Read) {
        self.read = read
        cache.totalCostLimit = 96 * 1_024 * 1_024
    }

    /// For covers that are picture files.
    convenience init(fileURL: @escaping @Sendable (_ key: String) -> URL?) {
        self.init { key, maxPixels in
            guard let url = fileURL(key) else { return nil }
            return await Self.downsample(url, maxPixels: maxPixels)
        }
    }

    /// A few sizes only, so a grid and a list share their pictures.
    static func bucket(_ pixels: CGFloat) -> Int {
        [150, 300, 600, 1_200].first { CGFloat($0) >= pixels } ?? 1_200
    }

    /// The picture if it is ready now. Does no work.
    func cached(_ key: String, pixels: CGFloat) -> UIImage? {
        cache.object(forKey: Self.name(key, Self.bucket(pixels)) as NSString)
    }

    func image(_ key: String, pixels: CGFloat) async -> UIImage? {
        if let ready = cached(key, pixels: pixels) { return ready }
        // A row that was scrolled away needs no picture.
        guard !Task.isCancelled else { return nil }
        let size = Self.bucket(pixels), name = Self.name(key, size)
        let image = await running.image(name) { [read] in await read(key, size) }
        if let image {
            cache.setObject(image, forKey: name as NSString, cost: Int(image.size.width * image.scale * image.size.height * image.scale * 4))
        }
        return image
    }

    /// The color for `ArtworkGlow`.
    func mainColor(_ key: String) async -> RGBA? {
        guard let picture = await image(key, pixels: 150)?.cgImage else { return nil }
        return await Self.mainColor(of: picture)
    }

    private static func name(_ key: String, _ size: Int) -> String { "\(key)@\(size)" }

    @concurrent private static func downsample(_ url: URL, maxPixels: Int) async -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,      // decodes here, not when it is first drawn
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    @concurrent private static func mainColor(of picture: CGImage) async -> RGBA? {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { memory in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? CoverColor.main(pixels: pixels) : nil
    }
}

/// Twelve rows of one album ask for the same cover at once. It is read one time.
private actor RunningReads {
    private var tasks: [String: Task<UIImage?, Never>] = [:]

    func image(_ name: String, read: @escaping @Sendable () async -> UIImage?) async -> UIImage? {
        if let task = tasks[name] { return await task.value }
        let task = Task { await read() }
        tasks[name] = task
        defer { tasks[name] = nil }
        return await task.value
    }
}

extension EnvironmentValues {
    @Entry var artworkLoader = ArtworkLoader.empty
}
