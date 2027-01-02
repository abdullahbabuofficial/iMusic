import SwiftUI

/// Rows, cards and symbols: 70% while pressed, 38% when they can't be used.
struct PressableStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.38)
            .motion(.press, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

/// A capsule button. Use `.primary` once on a screen, for the main action.
struct ActionButton: View {
    enum Kind: CaseIterable, Sendable { case primary, neutral, gray, plain, destructive }

    let title: LocalizedStringResource
    var systemImage: String?
    var kind = Kind.primary
    /// A ring takes the symbol's place, the width stays, and the button can't be pressed.
    var isLoading = false
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button {
            if !isLoading { action() } // VoiceOver and a keyboard do not care about hit testing
        } label: {
            HStack(spacing: Spacing.s8) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .opacity(isLoading ? 0 : 1)
                        .overlay { if isLoading { ring } }
                }
                Text(title)
                    .multilineTextAlignment(.center)
                    .opacity(isLoading && systemImage == nil ? 0 : 1)
                    .overlay { if isLoading && systemImage == nil { ring } }
            }
            .typeStyle(.headline)
        }
        .buttonStyle(CapsuleStyle(kind: kind, fillsWidth: fillsWidth))
        .allowsHitTesting(!isLoading)
        .accessibilityLabel(Text(title))
        .accessibilityValue(isLoading ? Text("Loading") : Text(verbatim: ""))
    }

    private var ring: some View { ProgressView().tint(kind == .primary ? Color.labelOnAccent : Color.labelPrimary) }
}

private struct CapsuleStyle: ButtonStyle {
    let kind: ActionButton.Kind
    let fillsWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ink)
            .padding(.horizontal, Spacing.s24)
            .padding(.vertical, 14)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 50)
            .background { surface }
            .contentShape(.capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.38)
            .motion(.press, value: configuration.isPressed)
    }

    private var ink: Color {
        switch kind {
        case .primary: .labelOnAccent
        case .neutral, .gray: .labelPrimary
        case .plain: .accentDefault
        case .destructive: .statusError
        }
    }

    @ViewBuilder private var surface: some View {
        switch kind {
        case .primary:
            Capsule()
                .fill(LinearGradient(colors: [.accentTop, .accentBottom], startPoint: .top, endPoint: .bottom))
                .overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                .elevation(.control)
        case .neutral:
            Capsule()
                .fill(Color.bgElevated)
                .overlay { Capsule().strokeBorder(Color.separator, lineWidth: 0.5) }
                .elevation(.control)
        case .gray:
            Capsule().fill(Color.fillSecondary)
        case .plain, .destructive:
            Color.clear
        }
    }
}

extension View {
    /// Shown large in the middle of the screen while a control that can't grow is held.
    func largeContent(_ title: LocalizedStringResource, _ systemImage: String) -> some View {
        accessibilityShowsLargeContentViewer { Label { Text(title) } icon: { Image(systemName: systemImage) } }
    }
}

/// A round button with a symbol, 44 points wide.
struct IconButton: View {
    enum Surface: CaseIterable, Sendable { case glass, onArt, gray, clear }

    let systemImage: String
    let label: LocalizedStringResource
    var surface = Surface.glass
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var symbolSize: CGFloat = 17

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: min(symbolSize, 26), weight: .medium))
                .foregroundStyle(surface == .onArt ? Color.labelOnArt : Color.labelPrimary)
                .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
                .modifier(RoundSurface(surface: surface))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text(label))
        .largeContent(label, systemImage)
    }

    private struct RoundSurface: ViewModifier {
        let surface: Surface

        func body(content: Content) -> some View {
            switch surface {
            case .glass: content.glass(.control, in: Circle(), isInteractive: true)
            case .onArt: content.glass(.onArt, in: Circle(), isInteractive: true)
            case .gray: content.background(Color.fillSecondary, in: .circle)
            case .clear: content
            }
        }
    }
}

/// Play is the only violet button on a screen. Shuffle stays neutral.
struct PlayShuffleButtons: View {
    /// Play shows a ring until the first song is ready.
    var isLoading = false
    let onPlay: () -> Void
    let onShuffle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.s12)) : AnyLayout(HStackLayout(spacing: Spacing.s12))
        layout {
            ActionButton(title: "Play", systemImage: "play.fill", isLoading: isLoading, fillsWidth: true, action: onPlay)
                .accessibilityAddTraits(.startsMediaSession)
            ActionButton(title: "Shuffle", systemImage: "shuffle", kind: .neutral, fillsWidth: true, action: onShuffle)
                .accessibilityAddTraits(.startsMediaSession)
        }
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.buttons]) }
#Preview("Dark") { ComponentGallery(boards: [.buttons]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.buttons]).dynamicTypeSize(.accessibility5) }
#endif
