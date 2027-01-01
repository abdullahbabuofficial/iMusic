import Foundation

/// A color as plain numbers, so contrast can be calculated without a screen.
struct RGBA: Hashable, Sendable {
    /// 0 to 1, sRGB.
    var red, green, blue, alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// 0x6A35E6 is red 6A, green 35, blue E6.
    init(_ hex: UInt32, _ alpha: Double = 1) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, alpha: alpha)
    }

    func opacity(_ value: Double) -> RGBA { RGBA(red: red, green: green, blue: blue, alpha: alpha * value) }

    /// What the eye sees when this color lies on a solid one.
    func over(_ back: RGBA) -> RGBA {
        func mix(_ top: Double, _ bottom: Double) -> Double { top * alpha + bottom * (1 - alpha) }
        return RGBA(red: mix(red, back.red), green: mix(green, back.green), blue: mix(blue, back.blue))
    }

    /// Every part multiplied: 0 is black, 1 is unchanged.
    func scaled(_ factor: Double) -> RGBA {
        RGBA(red: red * factor, green: green * factor, blue: blue * factor, alpha: alpha)
    }

    /// WCAG 2 relative luminance.
    var luminance: Double {
        func linear(_ part: Double) -> Double { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG 2 contrast, 1 to 21. A see-through color is first laid on `back`, which must be solid.
    func contrast(on back: RGBA) -> Double {
        let (a, b) = (over(back).luminance, back.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}
