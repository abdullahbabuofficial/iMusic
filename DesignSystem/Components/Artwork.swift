import SwiftUI

/// A square cover. Loads by key through the `artworkLoader` of the environment.
struct ArtworkView: View {
    let key: String?
    /// The song, album or playlist. Shapes the placeholder when there is no cover.
    let title: String
    var cornerRadius: CGFloat = Radius.md
    /// Read by VoiceOver. Leave it out in lists, where the text beside it says the same.
    var label: LocalizedStringResource?

    private struct Loaded: Equatable { var key: String; var image: UIImage? }
    private struct Request: Hashable { var key: String?; var bucket: Int }

    @Environment(\.artworkLoader) private var loader
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var side: CGFloat = 0
    @State private var loaded: Loaded?

    private var pixels: CGFloat { side * displayScale }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { picture.allowsHitTesting(false) }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.artEdge, lineWidth: 0.5).allowsHitTesting(false) }
            .contentShape(shape)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { side = $0 }
            .task(id: Request(key: key, bucket: side > 0 ? ArtworkLoader.bucket(pixels) : 0)) { await load() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label.map { Text($0) } ?? Text(verbatim: ""))
            .accessibilityAddTraits(.isImage)
            .accessibilityHidden(label == nil)
    }

    @ViewBuilder private var picture: some View {
        if let image = ready {
            Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
        } else if let key, loaded?.key != key {
            Color.fillSecondary                      // on its way
        } else {
            ArtworkPlaceholder(title: title, side: side)
        }
    }

    private var ready: UIImage? {
        guard let key else { return nil }
        if let loaded, loaded.key == key, let image = loaded.image { return image }
        return side > 0 ? loader.cached(key, pixels: pixels) : nil
    }

    private func load() async {
        guard let key, side > 0 else { return }
        if let image = loader.cached(key, pixels: pixels) {
            loaded = Loaded(key: key, image: image)
            return
        }
        let image = await loader.image(key, pixels: pixels)
        guard !Task.isCancelled else { return }
        withAnimation(Motion.quick.animation(reduceMotion: reduceMotion)) { loaded = Loaded(key: key, image: image) }
    }
}

/// Bars of sound on dark gray. The same title always gives the same bars.
struct ArtworkPlaceholder: View {
    let title: String
    let side: CGFloat

    var body: some View {
        LinearGradient(colors: [RGBA(0x3C384A).color, RGBA(0x1A1721).color], startPoint: .top, endPoint: .bottom)
            .overlay {
                Canvas { context, size in
                    let isSmall = size.width < 100
                    let count = isSmall ? 9 : 41
                    let step = size.width * 0.75 / CGFloat(count), width = step * 0.62
                    for (index, height) in Waveform.bars(title: title, count: count).enumerated() {
                        let tall = max(width, height * size.height * 0.5)
                        let bar = CGRect(x: size.width * 0.125 + CGFloat(index) * step + (step - width) / 2,
                                         y: (size.height - tall) / 2, width: width, height: tall)
                        context.fill(Path(roundedRect: bar, cornerRadius: width / 2), with: .color(.white.opacity(isSmall ? 0.55 : 0.34)))
                    }
                }
            }
    }
}

/// The cover of a playlist: four covers from inside it, or one when it has fewer.
struct PlaylistCover: View {
    /// In playlist order. Repeats are fine.
    let artworkKeys: [String]
    let title: String
    var cornerRadius: CGFloat = Radius.md

    var body: some View {
        let keys = PlaylistTiles.keys(artworkKeys)
        if keys.count == 4 {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { tile(keys[0]); tile(keys[1]) }
                GridRow { tile(keys[2]); tile(keys[3]) }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.artEdge, lineWidth: 0.5) }
            .accessibilityHidden(true)
        } else {
            ArtworkView(key: keys.first, title: title, cornerRadius: cornerRadius)
        }
    }

    private func tile(_ key: String) -> some View { ArtworkView(key: key, title: title, cornerRadius: 0) }
}

/// The dark background of the player, in the light of the cover. Put `.environment(\.colorScheme, .dark)` on the screen.
struct ArtworkGlow: View {
    /// From `ArtworkLoader.mainColor(_:)`. Nil gives a neutral gray.
    let color: RGBA?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let glow = color.map(GlowColors.init) ?? .neutral
        Group {
            if reduceTransparency {
                glow.bottom.color
            } else {
                LinearGradient(stops: [
                    .init(color: glow.top.color, location: 0),
                    .init(color: glow.middle.color, location: 0.5),
                    .init(color: glow.bottom.color, location: 1),
                ], startPoint: .top, endPoint: .bottom)
                .overlay {
                    // The light behind the cover. Faint enough to keep every contrast rule.
                    RadialGradient(colors: [.white.opacity(GlowColors.bloomOpacity), .clear], center: UnitPoint(x: 0.45, y: 0.3),
                                   startRadius: 0, endRadius: 320)
                }
            }
        }
        .motion(.slow, value: color)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.library]) }
#Preview("Dark") { ComponentGallery(boards: [.library]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.library]).dynamicTypeSize(.accessibility5) }
#endif
