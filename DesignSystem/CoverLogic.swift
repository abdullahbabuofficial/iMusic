/// The dark player background, mixed from one color of the album cover.
struct GlowColors: Hashable, Sendable {
    let top, middle, bottom: RGBA

    /// Second-line text on the player, such as the artist: white at this opacity.
    static let secondaryOpacity = 0.72
    /// No cover. Close to the Figma placeholder.
    static let neutral = GlowColors(RGBA(0x3C384A))

    /// The light behind the cover, white at this opacity.
    static let bloomOpacity = 0.07

    /// Darkens the color until text is clear on the lightest part: see `isClear`.
    init(_ cover: RGBA) {
        // A darker color looks grayer, so it starts a little stronger.
        var top = cover.vivid(1.5)
        while !Self.isClear(top), top.luminance > 0.001 { top = top.scaled(0.96) }
        self.top = top
        middle = top.scaled(0.54)
        bottom = top.scaled(0.28)
    }

    /// White at 72% on the background, and white on a glass button that lies on it, both 4.5:1.
    static func isClear(_ background: RGBA) -> Bool {
        let lit = RGBA(0xFFFFFF, bloomOpacity).over(background)
        let button = ColorToken.glassOnArt.values.dark.over(lit)
        return lit.contrast(with: secondaryOpacity) >= 4.5 && button.contrast(with: 1) >= 4.5
    }
}

private extension RGBA {
    /// Contrast of white at an opacity on this color.
    func contrast(with whiteOpacity: Double) -> Double { RGBA(0xFFFFFF, whiteOpacity).contrast(on: self) }

    /// More color, the same brightness. Gray stays gray.
    func vivid(_ amount: Double) -> RGBA {
        let gray = (red + green + blue) / 3
        func push(_ part: Double) -> Double { min(1, max(0, gray + (part - gray) * amount)) }
        return RGBA(red: push(red), green: push(green), blue: push(blue))
    }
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
