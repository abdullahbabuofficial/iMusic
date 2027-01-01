#if DEBUG
import SwiftUI
import UIKit

/// Covers drawn in code for previews and the gallery. Keys are names such as "tidal".
enum SampleCovers {
    static let keys = ["tidal", "rain", "sun", "arcade"]
    static let loader = ArtworkLoader { key, pixels in await draw(key, CGFloat(pixels)) }

    @concurrent private static func draw(_ key: String, _ side: CGFloat) async -> UIImage? {
        guard keys.contains(key) else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { page in
            let context = page.cgContext
            func fill(_ hex: UInt32, _ rect: CGRect) {
                RGBA(hex).uiColor.setFill()
                context.fill(rect)
            }
            func circle(_ hex: UInt32, x: CGFloat, y: CGFloat, radius: CGFloat) {
                RGBA(hex).uiColor.setFill()
                context.fillEllipse(in: CGRect(x: (x - radius) * side, y: (y - radius) * side, width: radius * 2 * side, height: radius * 2 * side))
            }
            let all = CGRect(x: 0, y: 0, width: side, height: side)
            switch key {
            case "tidal":
                fill(0x0B3B46, all)
                for (hex, radius) in [(0x0F5664, 0.7), (0x16798A, 0.55), (0x3BA7AE, 0.4), (0x9ADBD0, 0.25), (0xF2F4E6, 0.115)] as [(UInt32, CGFloat)] {
                    circle(hex, x: 0.5, y: 0.83, radius: radius)
                }
            case "rain":
                fill(0x3B5090, all)
                for index in 0..<16 {
                    fill(index.isMultiple(of: 3) ? 0xCFE0FF : 0x7F95C8,
                         CGRect(x: (0.04 + CGFloat(index) * 0.06) * side, y: CGFloat(index * 7 % 5) * 0.11 * side, width: 0.012 * side, height: 0.34 * side))
                }
                circle(0x131A3D, x: 0.5, y: 1.25, radius: 0.55)
                fill(0xF5EBD3, CGRect(x: 0.38, y: 0.64, width: 0.26, height: 0.18).applying(CGAffineTransform(scaleX: side, y: side)))
            case "sun":
                fill(0xF7A65A, all)
                circle(0xFFE3A8, x: 0.5, y: 0.55, radius: 0.24)
                fill(0x8E2130, CGRect(x: 0, y: 0.58 * side, width: side, height: 0.42 * side))
            default:
                fill(0x1A1440, all)
                for (index, hex) in ([0x8E7BFF, 0x5340C8, 0xFF5D73, 0xFFB36B] as [UInt32]).enumerated() {
                    fill(hex, CGRect(x: 0, y: (0.5 + CGFloat(index) * 0.09) * side, width: side, height: 0.03 * side))
                }
                circle(0xF6EFD8, x: 0.77, y: 0.2, radius: 0.08)
            }
        }
    }

    /// Looks like a song: quiet start, two loud parts.
    static let peaks: [Float] = (0..<400).map { index in
        let place = Double(index) / 400
        let loud = 0.35 + 0.35 * abs(sin(place * 7)) + 0.2 * abs(sin(place * 31))
        return Float(loud * (0.6 + 0.4 * abs(sin(Double(index) * 1.7))))
    }

    static let songs = [
        SongRowContent(title: "Undertow", artist: "Nora Vale", badge: .lossless, artworkKey: "tidal"),
        SongRowContent(title: "First Rain, Old Town", artist: "Rafi Anwar", badge: .hiRes, artworkKey: "rain", isFavorite: true, playback: .playing),
        SongRowContent(title: "Long Shadows", artist: "The Halden Trio", badge: .compressed(.aac), artworkKey: "sun", playback: .paused),
        SongRowContent(title: "Hymn for Stairwells", artist: "Brutal Choir", artworkKey: "tidal", problem: "Folder not connected"),
        SongRowContent(title: "আমার সোনার গান, a very long name that needs a second line", artist: "An artist with a long name too", badge: .hiRes),
    ]
}

extension View {
    /// Sample covers and the page color, for `#Preview`.
    func previewBoard() -> some View {
        padding(Spacing.s20)
            .frame(maxWidth: .infinity)
            .background(Color.bgPrimary)
            .environment(\.artworkLoader, SampleCovers.loader)
    }
}
#endif
