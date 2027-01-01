import SwiftUI

/// Liquid Glass, only for bars and controls that float over content. Never for rows or cards.
enum GlassKind: Sendable {
    /// Messages and bars.
    case bar
    /// Round buttons and button groups.
    case control
    /// Controls on the dark player.
    case onArt
}

private struct GlassModifier<S: InsettableShape>: ViewModifier {
    let kind: GlassKind
    let isInteractive: Bool
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        Group {
            if reduceTransparency {
                content.background(kind == .onArt ? Color.glassOnArt : Color.bgElevated, in: shape)
            } else {
                content.glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
            }
        }
        .overlay {
            // A clear edge in every setting. Apple's own edge disappears on a plain background.
            shape.strokeBorder(reduceTransparency ? Color.separator : Color.glassStroke, lineWidth: contrast == .increased ? 1 : 0.5)
                .allowsHitTesting(false)
        }
        .modifier(DarkOnArt(isOn: kind == .onArt))
    }

    private var tint: Color {
        switch kind {
        case .bar: .glassBar
        case .control: .glassSurface
        case .onArt: .glassOnArt
        }
    }
}

/// Controls on the player are white, so their glass must be the dark one in every appearance.
private struct DarkOnArt: ViewModifier {
    let isOn: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View { content.environment(\.colorScheme, isOn ? .dark : colorScheme) }
}

enum Elevation: Sendable { case card, control, artwork }

private struct ElevationModifier: ViewModifier {
    let elevation: Elevation

    // Figma gives the blur. SwiftUI's radius is half of it.
    func body(content: Content) -> some View {
        switch elevation {
        case .card:
            content.shadow(color: .shadowKey, radius: 1, y: 1).shadow(color: .shadowAmbient, radius: 10, y: 8)
        case .control:
            content.shadow(color: .shadowKey, radius: 1, y: 1).shadow(color: .shadowAmbient, radius: 6, y: 4)
        case .artwork:
            content.shadow(color: Self.ink.opacity(0.18), radius: 3, y: 2).shadow(color: Self.ink.opacity(0.42), radius: 22, y: 24)
        }
    }

    private static let ink = RGBA(0x0E0C14).color
}

extension View {
    /// Glass with a clear edge. A solid surface with Reduce Transparency.
    func glass(_ kind: GlassKind, in shape: some InsettableShape = Capsule(), isInteractive: Bool = false) -> some View {
        modifier(GlassModifier(kind: kind, isInteractive: isInteractive, shape: shape))
    }

    func elevation(_ elevation: Elevation) -> some View { modifier(ElevationModifier(elevation: elevation)) }
}

extension View {
    /// For rows in a plain `List`: the 20 point margin and 60 point height of Figma.
    /// The row is clear. Give the list itself `.scrollContentBackground(.hidden)` and `.background(Color.bgPrimary)`.
    func libraryListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Spacing.s20, bottom: 0, trailing: Spacing.s20))
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(.separator)
    }

    /// For a row of a grouped list that sets its own height. The system would add 30 points to it.
    func settingsListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Spacing.s16, bottom: 0, trailing: Spacing.s16))
    }
}

extension DynamicTypeSize {
    /// From here on the artwork leaves the rows and text gets the full width. Set in Figma: AX2.
    var stacksRows: Bool { self >= .accessibility2 }
}
