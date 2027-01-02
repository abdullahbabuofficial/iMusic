import SwiftUI

/// What is inside the bar above the tabs. It has no background: `tabViewBottomAccessory` draws the glass.
/// Anywhere else add `.glass(.bar)`.
///
/// Tap opens the player. Play and Next stay separate for VoiceOver.
struct MiniPlayerBar: View {
    let title: String
    let artist: String
    let artworkKey: String?
    let isPlaying: Bool
    var isLoading = false
    var canGoNext = true
    let onOpen: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void

    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The system keeps the height of this bar, so at accessibility sizes the title gets all the room.
    private var isLarge: Bool { typeSize.isAccessibilitySize }
    private var isShort: Bool { placement == .inline }

    var body: some View {
        HStack(spacing: Spacing.s12) {
            Button(action: onOpen) { song }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Now playing, \(SpokenText.label(title, artist))"))
                .accessibilityValue(isPlaying ? Text("Playing") : Text("Paused"))
                .accessibilityHint("Opens the player")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
                .accessibilityShowsLargeContentViewer { Label(SpokenText.label(title, artist), systemImage: "music.note") }
            HStack(spacing: 0) {
                Button(action: onPlayPause) {
                    symbol(isPlaying ? "pause.fill" : "play.fill")
                        .opacity(isLoading ? 0 : 1)
                        .overlay { if isLoading { ProgressView() } }
                }
                .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
                .accessibilityAddTraits(.startsMediaSession)
                .largeContent(isPlaying ? "Pause" : "Play", isPlaying ? "pause.fill" : "play.fill")
                if !isShort && !isLarge {
                    Button(action: onNext) { symbol("forward.fill") }
                        .disabled(!canGoNext)
                        .accessibilityLabel("Next song")
                        .largeContent("Next song", "forward.fill")
                }
            }
            .buttonStyle(.pressable)
        }
        .padding(.leading, 10)
        .padding(.trailing, Spacing.s8)
        .frame(minHeight: isShort ? 44 : 56)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var song: some View {
        HStack(spacing: Spacing.s12) {
            if !isLarge {
                ArtworkView(key: artworkKey, title: title, cornerRadius: isShort ? 7 : 9)
                    .frame(width: isShort ? 30 : 38, height: isShort ? 30 : 38)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .typeStyle(.subheadStrong)
                    .foregroundStyle(Color.labelPrimary)
                    .lineLimit(isLarge ? 2 : 1)
                if !isShort && !isLarge && !artist.isEmpty {
                    Text(artist).typeStyle(.footnote).foregroundStyle(Color.labelOnGlass).lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, isLarge ? Spacing.s12 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 20))
            .foregroundStyle(Color.labelPrimary)
            .frame(width: Spacing.touchTarget, height: Spacing.touchTarget)
    }
}

#if DEBUG
#Preview("Light") { ComponentGallery(boards: [.messages]) }
#Preview("Dark") { ComponentGallery(boards: [.messages]).preferredColorScheme(.dark) }
#Preview("Largest text") { ComponentGallery(boards: [.messages]).dynamicTypeSize(.accessibility5) }
#endif
