import iMusicCore
import SwiftUI

/// Shuffle, back, play, next and repeat, in white on the dark player. Stays left to right in every language.
struct PlayerControls: View {
    enum Size: Sendable { case large, compact }

    let isPlaying: Bool
    /// The song is opening. Play shows a ring and can still be pressed to cancel.
    var isLoading = false
    let isShuffled: Bool
    let repeatMode: RepeatMode
    var canGoBack = true
    var canGoNext = true
    var size = Size.large

    let onPlayPause: () -> Void
    let onBack: () -> Void
    let onNext: () -> Void
    let onShuffle: () -> Void
    let onRepeat: () -> Void

    @ScaledMetric(relativeTo: .title) private var scale = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            mode("shuffle", isOn: isShuffled, action: onShuffle)
                .accessibilityLabel("Shuffle")
                .accessibilityValue(isShuffled ? Text("On") : Text("Off"))
                .accessibilityAddTraits(.isToggle)
                .largeContent("Shuffle", "shuffle")
            Spacer(minLength: 0)
            skip("backward.fill", action: onBack)
                .disabled(!canGoBack)
                .accessibilityLabel("Previous song")
                .largeContent("Previous song", "backward.fill")
            Spacer(minLength: 0)
            playPause
            Spacer(minLength: 0)
            skip("forward.fill", action: onNext)
                .disabled(!canGoNext)
                .accessibilityLabel("Next song")
                .accessibilityIdentifier(AccessibilityID.playerNext)
                .largeContent("Next song", "forward.fill")
            Spacer(minLength: 0)
            mode(repeatMode == .one ? "repeat.1" : "repeat", isOn: repeatMode != .off, action: onRepeat)
                .accessibilityLabel("Repeat")
                .accessibilityValue(Text(repeatMode.spoken))
                .largeContent("Repeat", "repeat")
        }
        .foregroundStyle(Color.labelOnArt)
        .environment(\.layoutDirection, .leftToRight)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var playPause: some View {
        let side: CGFloat = size == .large ? 84 : 64
        return Button(action: onPlayPause) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: (size == .large ? 46 : 36) * min(scale, 1.25)))
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .opacity(isLoading ? 0 : 1)
                .overlay { if isLoading { ProgressView().controlSize(.large).tint(.labelOnArt) } }
                .frame(minWidth: 64, maxWidth: side, minHeight: side)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
        .accessibilityIdentifier(AccessibilityID.playerPlayPause)
        .accessibilityValue(isLoading ? Text("Loading") : Text(verbatim: ""))
        .accessibilityAddTraits(.startsMediaSession)
        .largeContent(isPlaying ? "Pause" : "Play", isPlaying ? "pause.fill" : "play.fill")
    }

    private func skip(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: (size == .large ? 32 : 26) * min(scale, 1.25)))
                .frame(minWidth: Spacing.touchTarget, maxWidth: 64, minHeight: size == .large ? 64 : 56)
        }
        .buttonStyle(.pressable)
    }

    /// On is a light circle behind the symbol, so it never depends on color alone.
    private func mode(_ symbol: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18 * min(scale, 1.25), weight: .medium))
                .opacity(isOn ? 1 : GlowColors.secondaryOpacity)
                .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
                .background { if isOn { Circle().fill(.white.opacity(0.2)).padding(Spacing.s4) } }
        }
        .buttonStyle(.pressable)
    }
}

extension RepeatMode {
    var spoken: LocalizedStringResource {
        switch self {
        case .off: "Off"
        case .all: "All songs"
        case .one: "One song"
        }
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.player]) }
#Preview("Dark") { ComponentGallery(boards: [.player]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.player]).dynamicTypeSize(.accessibility5) }
#endif
