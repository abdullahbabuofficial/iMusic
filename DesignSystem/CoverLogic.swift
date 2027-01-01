/// The dark player background, mixed from one color of the album cover.
struct GlowColors: Hashable, Sendable {
    let top, middle, bottom: RGBA

    /// Second-line text on the player, such as the artist: white at this opacity.
    static let secondaryOpacity = 0.72
    /// No cover, or a cover without color. From the Figma placeholder.
    static let neutral = GlowColors(RGBA(0x3C384A))

    /// Darkens the color until white text, and white at 72%, reach 4.5:1 on the lightest part.
    init(_ cover: RGBA) {
        var top = RGBA(red: cover.red, green: cover.green, blue: cover.blue)
        // Light controls sit on glass that makes the background a little lighter, so leave room for it.
        while Self.lightestBackground(top).contrast(with: Self.secondaryOpacity) < 4.5, top.luminance > 0.001 {
            top = top.scaled(0.94)
        }
        self.top = top
        middle = top.scaled(0.58)
        bottom = top.scaled(0.28)
    }

    private static func lightestBackground(_ top: RGBA) -> RGBA { ColorToken.glassOnArt.values.dark.over(top) }
}

private extension RGBA {
    /// Contrast of white at an opacity on this color.
    func contrast(with whiteOpacity: Double) -> Double { RGBA(0xFFFFFF, whiteOpacity).contrast(on: self) }
}

enum CoverColor {
    /// The color a cover is remembered by: colorful pixels count more than gray, black and white ones.
    /// - Parameter pixels: a small picture, red, green, blue and alpha for each pixel.
    static func main(pixels: [UInt8]) -> RGBA? {
        var (red, green, blue, total) = (0.0, 0.0, 0.0, 0.0)
        for start in stride(from: 0, to: pixels.count - 3, by: 4) {
            let (r, g, b) = (Double(pixels[start]) / 255, Double(pixels[start + 1]) / 255, Double(pixels[start + 2]) / 255)
            let high = max(r, g, b), low = min(r, g, b)
            let weight = 0.02 + (high - low) * high
            red += r * weight
            green += g * weight
            blue += b * weight
            total += weight
        }
        return total > 0 ? RGBA(red: red / total, green: green / total, blue: blue / total) : nil
    }
}

enum PlaylistTiles {
    /// Four different covers, or the first one, or none.
    static func keys(_ all: [String]) -> [String] {
        var seen: [String] = []
        for key in all where !seen.contains(key) {
            seen.append(key)
            if seen.count == 4 { return seen }
        }
        return Array(seen.prefix(1))
    }
}
